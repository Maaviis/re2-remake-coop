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

local common_at, common
local function sample(preview, player, object)
    local now = os.time()
    local key = preview and "preview" or "partner"
    if samples[key] and samples[key].at == now then return end
    samples[key] = {at=now, value=read(object)}
    if common_at ~= now then
        common_at, common=now,{player=read(player)}
        optional_rotation(common,'camera_rotation',function()
            local camera=sdk.get_primary_camera()
            local object=camera and camera:call('get_GameObject')
            local transform=object and object:call('get_Transform')
            return transform and native_rotation(transform:get_rotation())
        end)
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
