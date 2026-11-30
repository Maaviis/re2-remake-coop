local script = "reframework/diagnostics/re2_coop_runtime_inspector.lua"
local output, reset, writes, now = nil, nil, 0, 21
local function getter(values)
    return {call=function(_, method, arg)
        assert(values[method] ~= nil, "unexpected engine call: "..method)
        local value = values[method]
        if type(value) == "function" then return value(arg) end
        return value
    end}
end
local node = getter({get_MotionBankID=3, get_MotionID=12, get_Frame=2.5})
local layer = getter({get_HighestWeightMotionNode=node})
local motion = getter({get_JointsConstructed=true, getLayerCount=1, ["getLayer(System.UInt32)"]=layer})
local mesh = getter({get_MeshReady=true, getMesh=getter({["ToString()"]="sectionroot/pl0000/pl0001/pl0001.mesh.2109"})})
local head_error, root_error, camera_error, head_invalid, unbound = false, false, false, false, false
local camera_reads, receipt_reads, receipt_age, receipt_attempt, receipt_error = 0, 0, 0, 'private-attempt', false
local joint = getter({get_Rotation=function()
    if head_error then error('optional head unavailable') end
    return head_invalid and {x=0,y=0,z=0,w=0} or {x=0,y=1.2,z=0,w=1.6}
end})
local transform = getter({getJointByName=function(name) assert(name=='head'); return joint end})
transform.get_rotation=function()
    if root_error then error('optional root unavailable') end
    return {x=0,y=0,z=0,w=2}
end
local camera_transform = {get_rotation=function() return {x=2,y=0,z=0,w=2} end}
local camera = getter({get_GameObject=getter({get_Transform=camera_transform})})
camera:call('get_GameObject').get_address=function() return 107 end
local player = getter({get_DrawSelf=true, get_Transform=transform, ["getComponent(System.Type)"]=function(t)
    if t == "via.motion.Motion" then return motion end
    assert(t == "via.render.Mesh"); return mesh
end})
player.get_address=function() return 101 end
local campaign = {
    read_release=function() return {session_id='private-session',attempt_id='private-attempt'} end,
    observed_context=function() return {player_address=101,scene_address=102,area={}} end,
    scene_address=function() return 102 end,
    read_area=function() return {scenario=0,map=12,area=4} end,
    same_area=function() return true end,
    peer_matches=function() return not unbound end,
}

-- A normally cast story actor has its own condition. Sampling global player
-- health for every row would silently hide the injury divergence under test.
local rope='app.ropeway.'
local manager_type=rope..'SurvivorManager'
local player_type=rope..'PlayerManager'
local condition_type=rope..'survivor.SurvivorCondition'
local player_condition=rope..'survivor.player.PlayerCondition'
local prefab_type=rope..'SurvivorPrefabInfo'
local list_type='System.Collections.Generic.List`1<'..prefab_type..'>'
local fsm_type='via.motion.MotionFsm2'
local signatures={}
local function methods(owner, rows) signatures[owner]=rows end
methods(player_type,{get_CurrentPlayer='via.GameObject',get_CurrentPlayerCondition=player_condition})
methods(manager_type,{get_PrefabInfoList=list_type,get_Npc=rope..'survivor.npc.NpcCondition'})
methods(list_type,{get_Count='System.Int32',['get_Item(System.Int32)']=prefab_type})
methods(prefab_type,{get_Instantiated='System.Boolean',get_GameObject='via.GameObject',
    get_RoleType=rope..'SurvivorDefine.RoleType',get_SurvivorType=rope..'SurvivorDefine.SurvivorType'})
methods('via.Component',{get_GameObject='via.GameObject'})
methods('via.GameObject',{['getComponent(System.Type)']='via.Component'})
methods(condition_type,{get_HitPointVital=rope..'SurvivorDefine.Vital',get_Controller=rope..'survivor.SurvivorController',
    get_MotionFsm2=fsm_type})
methods(player_condition,{get_PadKind=rope..'InputDefine.PadKind'})
methods(fsm_type,{getLayerCount='System.UInt32',['getLayer(System.UInt32)']='via.motion.MotionFsm2Layer'})
methods('via.behaviortree.BehaviorTree',{getTreeCount='System.UInt32',['getCurrentNodeNameHash(System.UInt32)']='System.UInt32'})
methods('via.motion.MotionFsm2Layer',{get_LocalBankType='System.UInt32',get_TargetMotionLayerNo='System.Int32',
    get_OverwriteLocalBankType='System.Int32'}) -- deliberately wrong return type
local actor_condition=rope..'survivor.actor.ActorCondition'
local timeline_controller=rope..'timeline.SurvivorActorController'
local actor_manager=rope..'gamemastering.ActorManager'
local save_type=actor_manager..'.GameSaveData'
local context_type=rope..'ActorDefine.ActorContextData'
local role_type=rope..'SurvivorDefine.RoleType'
local survivor_type=rope..'SurvivorDefine.SurvivorType'
local contexts='System.Collections.Generic.List`1<'..context_type..'>'
local slot_method='getSurvivor('..role_type..', '..survivor_type..')'
local slot_reader, context_field_reads, invalid_slot_signature
local fields={
    [actor_manager]={ActiveActorList=contexts,StashActorList=contexts,ActorGameSaveData=save_type},
    [save_type]={ActorContextList=contexts},
    [context_type]={SurvivorType=survivor_type,EventMode='System.Boolean',
        EventID=rope..'timeline.TimelineDefine.EventID',MapID=rope..'gamemastering.Map.ID'},
}
methods(contexts,{get_Count='System.Int32',['get_Item(System.Int32)']=context_type})
local bases={[actor_condition]=condition_type,[player_condition]=condition_type,[condition_type]='via.Component',
    [rope..'survivor.npc.NpcCondition']=condition_type,[timeline_controller]='via.Component',
    [fsm_type]='via.behaviortree.BehaviorTree',['via.behaviortree.BehaviorTree']='via.Component'}
local function metadata(owner)
    return {get_full_name=function() return owner end,is_a=function(_,expected)
        local name=owner
        while name do
            if name==expected:get_full_name() then return true end
            name=bases[name]
        end
        return false
    end,get_fields=function()
        assert(owner==survivor_type)
        local result={}
        for name,value in pairs({Invalid=-1,PL0000=0,PL8600=42}) do
            result[#result+1]={get_name=function() return name end,is_static=function() return true end,
                get_type=function() return metadata(survivor_type) end,get_data=function(_,obj) assert(obj==nil); return value end}
        end
        return result
    end,get_field=function(_,key)
        if owner==role_type and key=='ACTOR' then
            return {is_static=function() return true end,get_type=function() return metadata(role_type) end,
                get_data=function(_,obj) assert(obj==nil); return 3 end}
        end
        if fields[owner] and fields[owner][key] then
            return {is_static=function() return false end,get_type=function() return metadata(fields[owner][key]) end,
                get_data=function(_,obj)
                    if owner==context_type then context_field_reads=context_field_reads+1 end
                    return obj[key]
                end}
        end
        assert(owner==actor_condition and key=='ActorController')
        return {is_static=function() return false end,get_type=function() return metadata(timeline_controller) end,
            get_data=function(_,obj) return obj.timeline end}
    end,get_method=function(_,key)
        if owner==manager_type and key==slot_method then
            return {get_return_type=function() return metadata(invalid_slot_signature and actor_condition or condition_type) end,is_static=function() return true end,
                get_param_types=function() return {metadata(role_type),metadata(survivor_type)} end,
                call=function(_,receiver,role,id) assert(receiver==nil and role==3); return slot_reader(id) end}
        end
        local returns=(signatures[owner] or {})[key]
        if not returns then return nil end
        local function td(name) return {get_full_name=function() return name end} end
        local parameter=key:match('%(([^)]+)%)')
        return {get_return_type=function() return td(returns) end,is_static=function() return false end,
            get_param_types=function() return parameter and {td(parameter)} or {} end,
            call=function(_,receiver,...) return receiver:call(key,...) end}
    end}
end
local function identified(address, values)
    local o=getter(values)
    o.get_address=function() return address end
    return o
end
local pad_calls=0
local own=identified(102,{get_GameObject=player,get_PadKind=function() pad_calls=pad_calls+1; return 3 end,
    get_HitPointVital=0})
local extra
local npc=identified(104,{})
local mismatched_calls=0
local native_layer=getter({get_LocalBankType=8,get_TargetMotionLayerNo=2,
    get_OverwriteLocalBankType=function() mismatched_calls=mismatched_calls+1; return 1 end})
local native_fsm=getter({get_GameObject=function() return extra end,getLayerCount=1,['getLayer(System.UInt32)']=native_layer,
    getTreeCount=2,['getCurrentNodeNameHash(System.UInt32)']=function(index) assert(index==0); return 9124249 end})
local wrong_owner=false
local story=identified(105,{get_GameObject=function() return wrong_owner and player or extra end,
    get_HitPointVital=2,get_MotionFsm2=native_fsm})
story.get_type_definition=function() return metadata(actor_condition) end
story.timeline=getter({get_GameObject=function() return extra end})
extra=identified(106,{['getComponent(System.Type)']=function(t) assert(t==condition_type); return story end})
local count, info_reads, registry_reads=3,0,0
local active=getter({get_Instantiated=true,get_GameObject=extra,get_RoleType=3,get_SurvivorType=42})
local dormant=getter({get_Instantiated=false})
local list=getter({get_Count=function() return count end,['get_Item(System.Int32)']=function(i)
    info_reads=info_reads+1; return i==1 and active or dormant
end})
local managers={
    [player_type]=getter({get_CurrentPlayer=player,get_CurrentPlayerCondition=own}),
    [manager_type]=getter({get_PrefabInfoList=function() registry_reads=registry_reads+1; return list end,get_Npc=npc}),
}
local function typed(object,name)
    object.get_type_definition=function() return metadata(name) end
end
for name,object in pairs(managers) do typed(object,name) end
typed(player,'via.GameObject'); typed(extra,'via.GameObject'); typed(own,player_condition)
typed(npc,rope..'survivor.npc.NpcCondition'); typed(story.timeline,timeline_controller)
typed(native_fsm,fsm_type); typed(native_layer,'via.motion.MotionFsm2Layer')
typed(active,prefab_type); typed(dormant,prefab_type); typed(list,list_type)
local renderer = {}
local env = setmetatable({os={time=function() return now end},
    require=function(module)
        if module=='re2_coop.campaign_pose_scope' then return campaign end
        assert(module=="re2_coop.campaign_avatar"); return renderer
    end,
    reframework={get_game_name=function() return "re2" end},
    re={on_script_reset=function(fn) reset=fn end},
    json={load_file=function(path)
        assert(path=='re2_coop_guest_pose.json')
        receipt_reads=receipt_reads+1
        if receipt_error then error('private receipt error must not be emitted') end
        return {schema=1,connected=true,written_at=now,observed_at=now-receipt_age,session_id='private-session',
            pose={campaign_attempt_id=receipt_attempt,campaign_area={},head_rotation={0,1,0,0}}}
    end, dump_file=function(path, data)
        assert(path=="re2_coop_dev_inspector.json"); writes=writes+1; output=data
    end},
    sdk={get_primary_camera=function() camera_reads=camera_reads+1; if camera_error then error('camera read failed') end; return camera end,
        find_type_definition=metadata,get_managed_singleton=function(name) return managers[name] end,
        get_tdb_version=function() return 70 end, typeof=function(name) return name end}}, {__index=_G})
assert(loadfile(script, "t", env))()
assert(writes==0)
renderer.on_inspector_sample(true,player,player)
renderer.on_inspector_sample(true,player,player)
assert(writes==1 and output.player.joints_constructed and output.preview.mesh_id=="pl0001")
assert(output.player.frame==2.5 and output.preview.draw_self and output.partner==nil)
assert(math.abs(output.camera_rotation[1]-math.sqrt(.5))<.00001 and output.camera_rotation[4]>0)
assert(output.player.root_rotation[4]==1 and math.abs(output.player.head_rotation[2]-.6)<.00001)
assert(output.received_head_bound and output.received_head_rotation[2]==1)
renderer.on_inspector_sample(false,player,nil)
assert(writes==2 and output.partner.present==false and output.preview.present==true)
assert(camera_reads==1 and receipt_reads==1, 'shared optional probes ran more than once per second')
local inventory=assert(output.survivors,'native survivor inventory missing')
assert(inventory.player_matches_renderer and inventory.player.pad_kind==3 and inventory.player.vital==0)
assert(#inventory.instances==1 and inventory.instances[1].survivor_type==42 and inventory.instances[1].role==3)
assert(inventory.instances[1].vital==2 and inventory.instances[1].current_player==false)
assert(inventory.instances[1].timeline_controller_owned,'native Actor condition needs its own timeline controller checked')
assert(inventory.instances[1].fsm_tree0_node_hash==9124249 and inventory.instances[1].fsm_tree_count==2)
assert(inventory.instance_count==1)
assert(inventory.instances[1].fsm_layers[1].bank_type==8 and inventory.instances[1].fsm_layers[1].target==2)
assert(inventory.instances[1].fsm_layers[1].bank_override_read_error and mismatched_calls==0)
assert(inventory.area.map==12 and inventory.area.area==4)
assert(inventory.camera_on_player_object==false)
assert(registry_reads==1 and info_reads==3)
count=80
now=22; renderer.on_inspector_sample(false,player,getter({}))
assert(output.partner.read_error and output.preview==nil)
assert(output.survivors.truncated and info_reads==67)
now=23; head_error,root_error,camera_error=true,true,true
renderer.on_inspector_sample(false,player,player)
assert(output.player.frame==2.5 and output.partner.mesh_id=='pl0001', 'optional rotation error discarded actor sample')
assert(output.player.head_rotation_read_error and output.player.root_rotation_read_error and output.camera_rotation_read_error)
assert(output.player.head_rotation==nil and output.player.root_rotation==nil and output.camera_rotation==nil)
now=24; head_error,root_error,camera_error,head_invalid,unbound=false,false,false,true,true
renderer.on_inspector_sample(false,player,player)
assert(output.player.frame==2.5 and not output.player.head_rotation_available and output.player.head_rotation==nil)
assert(not output.received_head_bound and output.received_head_rotation==nil, 'unbound received head was compared to current actor')
now=25; unbound=false; receipt_age=4
renderer.on_inspector_sample(false,player,player)
assert(not output.received_head_bound and output.received_head_rotation==nil, 'stale received head was compared')
now=26; receipt_age=0; receipt_attempt='other-attempt'; wrong_owner=true
renderer.on_inspector_sample(false,player,player)
assert(not output.received_head_bound and output.player.frame==2.5, 'foreign attempt head was compared')
local wrong=output.survivors.instances[1]
assert(wrong.condition_owner_unverified and wrong.vital==nil and wrong.fsm_layers==nil)
assert(output.survivors.player.vital==0 and output.player.frame==2.5)
now=27; receipt_attempt='private-attempt'; receipt_error=true
renderer.on_inspector_sample(false,player,player)
assert(output.received_head_rotation_read_error and output.player.frame==2.5, 'receipt error discarded actor sample')
local before=pad_calls
typed(own,actor_condition)
now=28; renderer.on_inspector_sample(false,player,player)
assert(pad_calls==before and output.survivors.player.pad_kind==nil and output.survivors.player.pad_kind_read_error,
    'a mutated canonical condition of Actor type must never receive a PlayerCondition pad getter')
assert(output.survivors.player.vital==0 and output.survivors.instance_count==1)
typed(own,player_condition)
wrong_owner=false
count=3
local saved_actor=identified(108,{get_GameObject=function() return player end,get_SurvivorType=42})
typed(saved_actor,actor_condition)
saved_actor.timeline=story.timeline
signatures[condition_type].get_SurvivorType=survivor_type
local context={SurvivorType=42,EventMode=false,EventID=9,MapID=12}
typed(context,context_type)
local context_count=1
local natural=getter({get_Count=function() return context_count end,['get_Item(System.Int32)']=function(i)
    assert(i>=0 and i<8); return context
end})
local empty=getter({get_Count=0})
typed(natural,contexts); typed(empty,contexts)
local save={ActorContextList=empty}
typed(save,save_type)
managers[actor_manager]={ActiveActorList=natural,StashActorList=empty,ActorGameSaveData=save}
typed(managers[actor_manager],actor_manager)
slot_reader=function(id) assert(id==42); return saved_actor end
context_field_reads=0
now=29; renderer.on_inspector_sample(false,player,player)
inventory=output.survivors
local slot=assert(inventory.actor_slots and inventory.actor_slots[1],'native Actor slot missing')
assert(slot.survivor_type==42 and slot.present and slot.current_player and slot.timeline_controller_owned==false)
assert(inventory.instances[1].registered_actor_matches_object==false, 'same SurvivorType can refer to a different object')
assert(inventory.instances[1].registered_actor_matches_condition==false)
assert(inventory.actor_contexts.active.entries[1].event_mode==false and inventory.actor_contexts.active.entries[1].event_id==9)
assert(inventory.actor_contexts.active.entries[1].map==12 and inventory.actor_contexts.saved.count==0)
assert(inventory.actor_contexts.active.complete and inventory.actor_contexts.stash.complete)
context_count=10
now=30; renderer.on_inspector_sample(false,player,player)
assert(output.survivors.actor_contexts.active.truncated and not output.survivors.actor_contexts.active.complete)
assert(#output.survivors.actor_contexts.active.entries==8)
typed(context,'via.GameObject')
local field_reads=context_field_reads
local attempts=0
slot_reader=function()
    attempts=attempts+1
    if attempts==2 then error('slot changed while reading') end
    return nil
end
now=31; renderer.on_inspector_sample(false,player,player)
assert(context_field_reads==field_reads and not output.survivors.actor_contexts.active.complete)
assert(output.survivors.actor_slots[1].present==nil and output.survivors.actor_slots[1].read_error)
managers[actor_manager].ActiveActorList=nil
save.ActorContextList=natural
typed(natural,list_type)
slot_reader=function() return nil end
now=32; renderer.on_inspector_sample(false,player,player)
assert(output.survivors.actor_contexts.active.count==nil and not output.survivors.actor_contexts.active.complete)
assert(output.survivors.actor_contexts.saved.count==nil and not output.survivors.actor_contexts.saved.complete)
assert(output.survivors.actor_slots[1].present==false)
local changed_calls=0
slot_reader=function()
    changed_calls=changed_calls+1
    if changed_calls==1 then return saved_actor end
    return story
end
now=33; renderer.on_inspector_sample(false,player,player)
assert(output.survivors.actor_slots[1].changed and output.survivors.actor_slots[1].present==nil)
assert(output.survivors.instances[1].registered_actor_matches_object==nil)
local survivor_manager=managers[manager_type]
managers[manager_type]=nil
typed(natural,contexts); typed(context,context_type); context_count=1
local missing_calls=0
slot_reader=function() missing_calls=missing_calls+1; return nil end
now=34; renderer.on_inspector_sample(false,player,player)
assert(output.survivors.actor_contexts.saved.complete and missing_calls==0 and output.survivors.actor_slots_read_error,
    'a saved type cannot be looked up without a live SurvivorManager')
managers[manager_type]=survivor_manager
local queried={}
slot_reader=function(id) queried[id]=true; return nil end
context.SurvivorType=999
now=35; renderer.on_inspector_sample(false,player,player)
assert(not queried[999] and output.survivors.actor_type_unverified,'unregistered enum value reached the engine')
context.SurvivorType=-1
now=36; renderer.on_inspector_sample(false,player,player)
assert(not queried[-1] and output.survivors.actor_type_unverified,'Invalid sentinel reached the engine')
context.SurvivorType=0
now=37; renderer.on_inspector_sample(false,player,player)
assert(queried[0] and queried[42] and not output.survivors.actor_type_unverified)
reset()
invalid_slot_signature=true
local unsupported_calls=0
slot_reader=function() unsupported_calls=unsupported_calls+1 end
assert(loadfile(script,'t',env))()
now=38; renderer.on_inspector_sample(false,player,player)
assert(output.survivors.actor_slots_read_error and unsupported_calls==0)
reset(); assert(renderer.on_inspector_sample==nil)
print("Runtime inspector: owned actors, mesh and animation readback, sampling limit and teardown passed")
