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
local player = getter({get_DrawSelf=true, get_Transform=transform, ["getComponent(System.Type)"]=function(t)
    if t == "via.motion.Motion" then return motion end
    assert(t == "via.render.Mesh"); return mesh
end})
player.get_address=function() return 101 end
local campaign = {
    read_release=function() return {session_id='private-session',attempt_id='private-attempt'} end,
    observed_context=function() return {player_address=101,scene_address=102,area={}} end,
    scene_address=function() return 102 end,
    read_area=function() return {} end,
    same_area=function() return true end,
    peer_matches=function() return not unbound end,
}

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
now=22; renderer.on_inspector_sample(false,player,getter({}))
assert(output.partner.read_error and output.preview==nil)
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
now=26; receipt_age=0; receipt_attempt='other-attempt'
renderer.on_inspector_sample(false,player,player)
assert(not output.received_head_bound and output.player.frame==2.5, 'foreign attempt head was compared')
now=27; receipt_attempt='private-attempt'; receipt_error=true
renderer.on_inspector_sample(false,player,player)
assert(output.received_head_rotation_read_error and output.player.frame==2.5, 'receipt error discarded actor sample')
reset(); assert(renderer.on_inspector_sample==nil)
print("Runtime inspector: owned actors, mesh and animation readback, sampling limit and teardown passed")
