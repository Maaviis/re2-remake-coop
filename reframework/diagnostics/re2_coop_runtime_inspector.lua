-- Developer opt-in. The consumer package does not load this script.
-- Rotation fields are normalized (x,y,z,w) observations, not aim corrections.
-- The native camera looks along -Z; body/head joints have authored neutral
-- offsets. Equal quaternions or a zero difference are NOT required for a
-- correct gaze. The renderer hook runs before this update applies its target;
-- a fresh received head may therefore lead the actual/interpolated joint.
-- A 1 Hz difference alone cannot prove a native-motion overwrite or an IK bug.
if reframework:get_game_name() ~= "re2" or sdk.get_tdb_version() ~= 70 then return end

local function unit_rotation(q)
    if type(q) ~= 'table' or #q ~= 4 then return nil end
    local length = 0
    for i=1,4 do
        local value=q[i]
        if type(value)~='number' or value~=value or math.abs(value)>1000000 then return nil end
        length=length+value*value
    end
    if length < 1e-12 then return nil end
    length=math.sqrt(length)
    return {q[1]/length,q[2]/length,q[3]/length,q[4]/length}
end

local function native_rotation(q)
    return q and {q.x,q.y,q.z,q.w}
end

local function optional_rotation(result, key, reader)
    local ok, raw = pcall(reader)
    local value = ok and unit_rotation(raw) or nil
    result[key..'_available'] = value ~= nil
    if value then result[key]=value end
    if not ok then result[key..'_read_error']=true end
end

local function actor(object)
    if not object then return {present=false} end
    local result = {present=true, draw_self=object:call("get_DrawSelf")}
    local mesh = object:call("getComponent(System.Type)", sdk.typeof("via.render.Mesh"))
    if mesh then
        result.mesh_ready = mesh:call("get_MeshReady")
        if result.mesh_ready then
            local resource = mesh:call("getMesh")
            local path = resource and resource:call("ToString()")
            result.mesh_id = type(path) == "string" and path:lower():match("/(pl%d%d%d%d)%.mesh") or nil
        end
    end
    local motion = object:call("getComponent(System.Type)", sdk.typeof("via.motion.Motion"))
    if motion then
        result.joints_constructed = motion:call("get_JointsConstructed")
        local layer = motion:call("getLayerCount") > 0 and motion:call("getLayer(System.UInt32)", 0)
        local node = layer and layer:call("get_HighestWeightMotionNode")
        if node then
            result.bank = node:call("get_MotionBankID")
            result.clip = node:call("get_MotionID")
            result.frame = node:call("get_Frame")
        end
    end
    optional_rotation(result, 'root_rotation', function()
        local transform=object:call('get_Transform')
        return transform and native_rotation(transform:get_rotation())
    end)
    optional_rotation(result, 'head_rotation', function()
        local transform=object:call('get_Transform')
        local joint=transform and transform:call('getJointByName','head')
        return joint and native_rotation(joint:call('get_Rotation'))
    end)
    return result
end


-- The owning renderer calls this only from its normal campaign or preview update.
-- Never search the live scene or retain a managed object across frames.
local renderer = require("re2_coop.campaign_avatar")
local samples = {}
local function read(object)
    local ok, value = pcall(actor, object)
    return ok and value or {read_error=true}
end

local function fresh(at, now)
    return type(at)=='number' and at%1==0 and now-at>=0 and now-at<=3
end

-- Only compare a received quaternion after the existing release/observer/peer
-- checks bind it to this local player, scene and campaign attempt. No IDs or
-- managed references are written to the diagnostic result.
local function received_head(player, now)
    local campaign=require('re2_coop.campaign_pose_scope')
    local scope=campaign.read_release()
    local context=scope and campaign.observed_context(scope)
    if not context or not player or context.player_address~=player:get_address()
        or context.scene_address~=campaign.scene_address() or not campaign.peer_matches(scope)
        or not campaign.same_area(context.area,campaign.read_area()) then return nil end
    local value=json.load_file('re2_coop_guest_pose.json')
    local pose=type(value)=='table' and value.pose
    if type(value)~='table' or value.schema~=1 or value.connected~=true or not fresh(value.written_at,now)
        or not fresh(value.observed_at,now) or type(pose)~='table'
        or value.session_id~=scope.session_id or pose.campaign_attempt_id~=scope.attempt_id
        or not campaign.same_area(context.area,pose.campaign_area) then return nil end
    return pose.head_rotation
end

-- Resolve each optional getter against its declaring type. A missing overload
-- disables only its measurement for this VM. Cached values are TDB metadata.
local rope='app.ropeway.'
local condition_type=rope..'survivor.SurvivorCondition'
local player_condition=rope..'survivor.player.PlayerCondition'
local prefab_type=rope..'SurvivorPrefabInfo'
local prefab_list='System.Collections.Generic.List`1<'..prefab_type..'>'
local methods={}
local function read_native(row,key,object,owner,method,returns,param,arg)
    if not object then return nil end
    local cache_key=owner..':'..method
    if methods[cache_key]==nil then
        local ok,member=pcall(function()
            local def=assert(sdk.find_type_definition(owner))
            local m=assert(def:get_method(method))
            local args=m:get_param_types()
            assert(not m:is_static() and m:get_return_type():get_full_name()==returns)
            assert(#args==(param and 1 or 0) and (not param or args[1]:get_full_name()==param))
            return {declaring=def,method=m}
        end)
        methods[cache_key]=ok and member or false
    end
    local binding=methods[cache_key]
    if binding then
        local ok,value=pcall(function()
            if not object:get_type_definition():is_a(binding.declaring) then
                row.receiver_type_unverified=true
                error('incompatible_inspector_receiver')
            end
            if param then return binding.method:call(object,arg) end
            return binding.method:call(object)
        end)
        if ok then return value end
    end
    row[key..'_read_error']=true
end

local function same_object(a,b)
    if not a or not b then return false end
    if a==b then return true end
    local ok,same=pcall(function() return a:get_address()==b:get_address() end)
    if ok then return same end
end

local function owned_component(row,key,component,object)
    if not component then return false end
    local owner=read_native(row,key,component,'via.Component','get_GameObject','via.GameObject')
    if same_object(owner,object) then return true end
    row[key..'_owner_unverified']=true
    return false
end

local function condition_sample(row,object,condition,budget)
    row.condition_present=condition~=nil
    if not owned_component(row,'condition',condition,object) then return end
    row.vital=read_native(row,'vital',condition,condition_type,'get_HitPointVital',rope..'SurvivorDefine.Vital')
    local controller=read_native(row,'controller',condition,condition_type,'get_Controller',rope..'survivor.SurvivorController')
    row.controller_owned=owned_component(row,'controller',controller,object)
    local ok,timeline=pcall(function()
        local def=condition:get_type_definition()
        if def:get_full_name()~=rope..'survivor.actor.ActorCondition' then return end
        local field=assert(def:get_field('ActorController'))
        assert(not field:is_static() and field:get_type():get_full_name()==rope..'timeline.SurvivorActorController')
        return field:get_data(condition)
    end)
    if not ok then row.timeline_controller_read_error=true
    elseif timeline then row.timeline_controller_owned=owned_component(row,'timeline_controller',timeline,object) end
    local motion=read_native(row,'motion',condition,condition_type,'get_Motion','via.motion.Motion')
    if owned_component(row,'motion',motion,object) then
        row.active_banks=read_native(row,'active_banks',motion,'via.motion.Motion','getActiveMotionBankCount','System.UInt32')
        row.joints_ready=read_native(row,'joints_ready',motion,'via.motion.Motion','get_JointsConstructed','System.Boolean')
    end
    local fsm_type='via.motion.MotionFsm2'
    local fsm=read_native(row,'fsm',condition,condition_type,'get_MotionFsm2',fsm_type)
    row.fsm_owned=owned_component(row,'fsm',fsm,object)
    if not row.fsm_owned then return end
    local tree_type='via.behaviortree.BehaviorTree'
    row.fsm_tree_count=read_native(row,'fsm_tree_count',fsm,tree_type,'getTreeCount','System.UInt32')
    if row.fsm_tree_count and row.fsm_tree_count>0 then
        row.fsm_tree0_node_hash=read_native(row,'fsm_tree0_node_hash',fsm,tree_type,
            'getCurrentNodeNameHash(System.UInt32)','System.UInt32','System.UInt32',0)
    end
    row.fsm_layer_count=read_native(row,'fsm_layer_count',fsm,fsm_type,'getLayerCount','System.UInt32')
    if not row.fsm_layer_count then return end
    local layer_type='via.motion.MotionFsm2Layer'
    local limit=math.min(row.fsm_layer_count,8,budget.left)
    budget.left=budget.left-limit
    row.fsm_layers_truncated=limit<row.fsm_layer_count
    row.fsm_layers={}
    for index=0,limit-1 do
        local item={index=index}
        local layer=read_native(item,'layer',fsm,fsm_type,'getLayer(System.UInt32)',layer_type,'System.UInt32',index)
        if layer then
            item.bank_type=read_native(item,'bank_type',layer,layer_type,'get_LocalBankType','System.UInt32')
            item.target=read_native(item,'target',layer,layer_type,'get_TargetMotionLayerNo','System.Int32')
            item.bank_override=read_native(item,'bank_override',layer,layer_type,'get_OverwriteLocalBankType','System.Boolean')
        end
        row.fsm_layers[#row.fsm_layers+1]=item
    end
end

local function survivor_inventory(renderer_player,camera_object)
    local result={instances={},player={}}
    local budget={left=32}
    local area_ok,area=pcall(function() return require('re2_coop.campaign_pose_scope').read_area() end)
    if area_ok then result.area=area else result.area_read_error=true end
    local players=sdk.get_managed_singleton(rope..'PlayerManager')
    local current=read_native(result,'current_player',players,rope..'PlayerManager','get_CurrentPlayer','via.GameObject')
    if current then
        result.player_matches_renderer=same_object(current,renderer_player)
        if camera_object then result.camera_on_player_object=same_object(camera_object,current) end
        local condition=read_native(result.player,'condition',players,rope..'PlayerManager','get_CurrentPlayerCondition',player_condition)
        condition_sample(result.player,current,condition,budget)
        if condition and not result.player.condition_owner_unverified then
            result.player.pad_kind=read_native(result.player,'pad_kind',condition,player_condition,'get_PadKind',rope..'InputDefine.PadKind')
        end
    end
    local manager=sdk.get_managed_singleton(rope..'SurvivorManager')
    local npc=read_native(result,'npc',manager,rope..'SurvivorManager','get_Npc',rope..'survivor.npc.NpcCondition')
    local npc_object=read_native(result,'npc',npc,'via.Component','get_GameObject','via.GameObject')
    local list=read_native(result,'registry',manager,rope..'SurvivorManager','get_PrefabInfoList',prefab_list)
    result.registry_available=list~=nil
    local count=read_native(result,'registry_count',list,prefab_list,'get_Count','System.Int32')
    if not count or count<0 then return result end
    result.registry_count=count
    result.truncated=count>64
    local type_ok,component_type=pcall(sdk.typeof,condition_type)
    for index=0,math.min(count,64)-1 do
        local info=read_native(result,'entry',list,prefab_list,'get_Item(System.Int32)',prefab_type,'System.Int32',index)
        if info and read_native(result,'instantiated',info,prefab_type,'get_Instantiated','System.Boolean') then
            local row={}
            row.role=read_native(row,'role',info,prefab_type,'get_RoleType',rope..'SurvivorDefine.RoleType')
            row.survivor_type=read_native(row,'survivor_type',info,prefab_type,'get_SurvivorType',rope..'SurvivorDefine.SurvivorType')
            local obj=read_native(row,'object',info,prefab_type,'get_GameObject','via.GameObject')
            row.object_present=obj~=nil
            if obj then
                if current then row.current_player=same_object(obj,current) end
                if npc_object then row.current_npc=same_object(obj,npc_object) end
                -- The current player's owner-verified details are already above.
                if row.current_player~=true then
                    if type_ok and component_type then
                        local condition=read_native(row,'condition',obj,'via.GameObject','getComponent(System.Type)','via.Component',
                            'System.Type',component_type)
                        condition_sample(row,obj,condition,budget)
                    else
                        row.condition_read_error=true
                    end
                end
            end
            result.instances[#result.instances+1]=row
        end
    end
    result.instance_count=#result.instances
    return result
end

local common_at, common
local function sample(preview, player, object)
    local now = os.time()
    local key = preview and "preview" or "partner"
    if samples[key] and samples[key].at == now then return end
    samples[key] = {at=now, value=read(object)}
    if common_at ~= now then
        common_at, common=now,{player=read(player)}
        local camera_object
        optional_rotation(common,'camera_rotation',function()
            local camera=sdk.get_primary_camera()
            camera_object=camera and camera:call('get_GameObject')
            local transform=camera_object and camera_object:call('get_Transform')
            return transform and native_rotation(transform:get_rotation())
        end)
        local ok,inventory=pcall(survivor_inventory,player,camera_object)
        common.survivors=ok and inventory or {read_error=true}
        optional_rotation(common,'received_head_rotation',function() return received_head(player,now) end)
        common.received_head_bound=common.received_head_rotation_available
    end
    local result = {schema=1, at=now, status="sampled"}
    for name,value in pairs(common) do result[name]=value end
    for name, entry in pairs(samples) do
        if entry.at == now then result[name] = entry.value end
    end
    pcall(json.dump_file, "re2_coop_dev_inspector.json", result)
end

renderer.on_inspector_sample = sample
re.on_script_reset(function()
    if renderer.on_inspector_sample == sample then renderer.on_inspector_sample = nil end
end)
