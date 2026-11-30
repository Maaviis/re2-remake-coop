-- Run from the repository root with Lua 5.4.
local native_motion_type = dofile('tests/motion_identity_fixture.lua')
local function new_observer()
    local fixture = {
        now = 100,
        loaded = true,
        position = {x = 0, y = 0, z = 0},
        rotation = {x = 0, y = 0, z = 0, w = 1},
        motion = nil,
        written = {},
    }
    local transform = {
        get_position = function()
            if fixture.area_during_transform then
                fixture.native_area, fixture.area_during_transform = fixture.area_during_transform, nil
            end
            return fixture.position
        end,
        get_rotation = function() return fixture.rotation end,
    }
    local layer = {call = function(_, method)
        if fixture.motion_error then error("motion unavailable") end
        if method == "get_HighestWeightMotionNode" then
            return {call = function(_, field)
                if field == "get_MotionName" then return fixture.motion.name end
                local keys = {get_MotionBankID="bank", get_MotionID="id", get_MotionBankType="bank_type",
                    get_Frame="frame", get_EndFrame="end_frame"}
                return (fixture.node_motion or fixture.motion)[assert(keys[field])]
            end}
        end
        local fields = {get_MotionBankID = "bank", get_MotionID = "id",
            get_Frame = "frame", get_EndFrame = "end_frame"}
        return fixture.motion[assert(fields[method])]
    end}
    local source_bank={get_address=function() return 88 end,call=function(_,name)
        if name=='get_BankID' then return fixture.motion.bank end
        if name=='get_BankType' then return fixture.motion.bank_type end
        assert(name=='get_TargetMotionList')
        return {call=function(_,field) assert(field=='get_ResourcePath');return fixture.motion_list end}
    end}
    local motion_component = {get_address=function() return 89 end,call = function(_, method,a,b,c,info)
        if method=='getActiveMotionBankCount' then return fixture.motion_list and 1 or 0 end
        if method=='getActiveMotionBank(System.UInt32)' then assert(a==0);return source_bank end
        if method=='getMotionInfo(System.UInt32, System.Int32, System.UInt32, via.motion.MotionInfo)' then
            info.name=fixture.motion.name;return true
        end
        if method == "getLayerCount" then return 1 end
        assert(method == "getLayer(System.UInt32)")
        return layer
    end}
    local player = {get_address = function() return fixture.player_address or 10 end, call = function(_, method, argument)
        if method == "get_Transform" then return transform end
        assert(method == "getComponent(System.Type)" and argument == "via.motion.Motion")
        if fixture.motion then return motion_component end
    end}
    local manager = {call = function(_, method)
        if method == "get_CurrentPlayerCondition" then
            local function obj(values) return {call=function(_, k) return values[k] end} end
            local body=fixture.body_model or 'pl1010'
            local folder=body:sub(1,4)..'00'
            local base='natives/stm/SectionRoot/Character/Player/'..folder..'/'..body..'/'..body
            local mesh=obj({getMesh=obj({get_ResourcePath=base..".mesh.2109108288"}),
                            get_Material=obj({get_ResourcePath=base..".mdf2.21"})})
            local head={call=function(_,name)
                assert(name=='get_Rotation')
                if fixture.head_error then error('head joint not ready') end
                return fixture.head_rotation
            end}
            return obj({get_CostumeChanger=obj({get_Body=mesh}),get_HeadJoint=head})
        end
        assert(method == "get_CurrentPlayer")
        if fixture.loaded then return player end
    end}
    local env
    env = setmetatable({
        require = function(name)
            if name == 're2_coop.motion_identity' then
                return assert(loadfile('reframework/autorun/re2_coop/motion_identity.lua','t',env))()
            end
            if name == 're2_coop.sample_clock' then
                local module=dofile('reframework/autorun/re2_coop/sample_clock.lua')
                return {new=function(interval)
                    fixture.uptime=0
                    return module.new(interval,function() return fixture.uptime end)
                end}
            end
            if name == "re2_coop.held_equipment" then
                local held = dofile("reframework/autorun/re2_coop/held_equipment.lua")
                held.capture = function() return fixture.equipment end
                return held
            end
            assert(name == "re2_coop.campaign_pose_scope")
            return assert(loadfile("reframework/autorun/re2_coop/campaign_pose_scope.lua", "t", env))()
        end,
        os = {time = function() return fixture.now end},
        reframework = {get_game_name = function() return "re2" end},
        sdk = {
            get_tdb_version = function() return 70 end,
            typeof = function(name) return name end,
            create_instance_global=function(name)
                assert(name=='via.motion.MotionInfo')
                return {call=function(self,method)
                    if method=='.ctor()' then return end
                    if method=='get_MotionName' then return self.name end
                    assert(method=='get_MotionEndFrame');return fixture.motion.end_frame
                end}
            end,
            get_native_singleton = function(name)
                assert(name == "via.SceneManager")
                return {}
            end,
            find_type_definition = function(name) return native_motion_type(name) or name end,
            call_native_func = function(_, name, method)
                assert(name == "via.SceneManager" and method == "get_CurrentScene")
                return {get_address = function() return fixture.scene_address or 20 end}
            end,
            game_namespace = function(name) return "app.ropeway." .. name end,
            get_managed_singleton = function(name)
                assert(name == "app.ropeway.PlayerManager")
                return manager
            end,
        },
        log = {info = function() end},
        re = {
            on_pre_application_entry = function(name, callback)
                assert(name == "UpdateBehavior")
                fixture.update = function()
                    fixture.uptime=fixture.uptime+(fixture.frame_seconds or 1/120)
                    callback()
                end
            end,
        },
        fs = {read = function(filename)
            if filename == "re2_coop_native_peer.json" then return fixture.peer and "peer" or nil end
            assert(filename == "re2_coop_save_guard.json")
            return fixture.guard and "guard" or nil
        end},
        json = {load_string = function(contents)
            if contents == "peer" then return fixture.peer end
            assert(contents == "guard")
            return fixture.guard
        end, dump_string = function(sample)
            fixture.encoding = sample
            return fixture.fail_encoding and "" or "encoded sample"
        end},
        io = {open = function(path, mode)
            assert(path == "re2_coop_observer.json" and mode == "wb")
            if fixture.fail_open then return nil end
            local pending
            return {
                write = function(self, encoded)
                    assert(encoded == "encoded sample")
                    if fixture.fail_write then return nil, "write failed" end
                    pending = fixture.encoding
                    return self
                end,
                close = function()
                    if fixture.fail_close then return nil, "close failed" end
                    if pending then table.insert(fixture.written, pending) end
                    return true
                end,
            }
        end},
    }, {__index = _G})
    dofile("tests/campaign_area_fixture.lua")(env.sdk, fixture)
    assert(loadfile("reframework/autorun/re2_coop_observer.lua", "t", env))()
    return fixture
end

local function sample(fixture)
    for _ = 1, 6 do fixture.update() end
end

for _,fps in ipairs({30,60,120}) do
    local fixture=new_observer()
    fixture.frame_seconds=1/fps
    for frame=1,fps*10 do
        fixture.now=100+math.floor(frame/fps)
        fixture.position.x=frame
        fixture.update()
    end
    assert(#fixture.written==200, 'the production observer must sample movement at 20 Hz at '..fps..' FPS')
end

-- Re-reading the lease must still notice replacement, withdrawal and expiry on every call.
do
    local now, bytes, reads, decodes = 100, "peer-a", 0, 0
    local scope = {game_pid=1, role="G", revision=2, snapshot_epoch="epoch"}
    local env = setmetatable({
        os={time=function() return now end},
        fs={read=function() reads=reads+1; return bytes end},
        json={load_string=function(value)
            decodes=decodes+1
            if value=="broken" then error("incomplete write") end
            return {schema=1, at=100, game_pid=1, role="G", revision=value=="peer-a" and 2 or 3,
                snapshot_epoch="epoch"}
        end},
    }, {__index=_G})
    local campaign = assert(loadfile("reframework/autorun/re2_coop/campaign_pose_scope.lua", "t", env))()
    for _=1,20 do assert(campaign.peer_matches(scope)) end
    assert(reads==20 and decodes==1, "unchanged peer decoded "..decodes.." times")
    now=103
    assert(not campaign.peer_matches(scope))
    now, bytes=100, "peer-b"
    assert(not campaign.peer_matches(scope))
    bytes="broken"
    assert(not campaign.peer_matches(scope))
    bytes=nil
    assert(not campaign.peer_matches(scope))
    bytes="peer-a"
    assert(campaign.peer_matches(scope))
end

local cases = {
    {"publishes scoped head-only movement and isolates a missing native head", function()
        local f=new_observer()
        local request, epoch, attempt, run=string.rep('a',32),string.rep('b',16),string.rep('c',32),string.rep('d',32)
        f.native_area={scenario=1,map=112,area=5}
        f.guard={schema=1,at=100,active=true,protection_active=true,in_title=false,load_phase='scene_loaded',
            load_error='',policy_id=request,load_request_id=request,guard_run_id='guard',
            protection={game_pid=123,run_id=run},load_hold={schema=1,scope='prepared_load_native_pause',
                observed_at=100,phase='released',native_phase='released',load_request_id=request,pause_id=request,
                guard_run_id='guard',campaign={session_id='session',game_pid=123,role='G',revision=7,
                    snapshot_epoch=epoch,attempt_id=attempt,scenario=1,protection_run_id=run,local_player='10',local_scene='20'}}}
        f.peer={schema=1,at=100,game_pid=123,role='G',revision=7,snapshot_epoch=epoch}
        f.head_rotation={x=0,y=0,z=0,w=2}
        sample(f);assert(f.written[1].head_rotation[4]==1,'native head rotation must be normalized')
        f.head_rotation={x=0,y=1.2,z=0,w=1.6}
        sample(f)
        assert(#f.written==2 and math.abs(f.written[2].head_rotation[2]-.6)<.00001,
            'head-only movement was suppressed with the stationary root')
        f.head_rotation={x=0,y=-.6,z=0,w=-.8}
        sample(f);assert(#f.written==2,'equivalent head quaternion restarted observation')
        f.head_error=true;sample(f)
        assert(f.written[3].available and f.written[3].head_rotation==nil,'a missing head invalidated the body pose')
        f.head_error=false;f.head_rotation={x=0,y=0,z=0,w=0};sample(f)
        assert(#f.written==3,'an invalid head created redundant samples')
        f.guard=nil;sample(f)
        assert(f.written[4].available==false and f.written[4].head_rotation==nil,'head survived scope loss')
    end},
    {"publishes an attempt only in its released scene and withdraws it on departure", function()
        local fixture = new_observer()
        local id, native_epoch, attempt, run = string.rep("a", 32), string.rep("b", 16),
            string.rep("c", 32), string.rep("d", 32)
        fixture.native_area = {scenario = 1, map = 112, area = 5}
        fixture.motion = {bank=1,id=160,name="same_native_clip",frame=40,end_frame=120}
        fixture.node_motion = {bank=1000,id=160,bank_type=0x80000004,frame=6,end_frame=48}
        sample(fixture)
        assert(fixture.written[1].campaign_attempt_id == nil)
        assert(fixture.written[1].motion.bank == 1 and fixture.written[1].motion.frame == 40
            and fixture.written[1].motion.bank_type == nil)
        fixture.guard = {schema=1, at=fixture.now, active=true, protection_active=true, in_title=false, has_player=true,
            load_phase="scene_loaded", load_error="", policy_id=id, load_request_id=id, guard_run_id="guard-run",
            protection={game_pid=123, run_id=run},
            load_hold={schema=1, scope="prepared_load_native_pause", observed_at=fixture.now, phase="released",
                native_phase="released", load_request_id=id, pause_id=id, guard_run_id="guard-run",
                campaign={session_id="session", game_pid=123, role="G", revision=7, snapshot_epoch=native_epoch,
                    attempt_id=attempt, scenario=1, protection_run_id=run, local_player="10", local_scene="20"}}}
        fixture.peer = {schema=1, at=fixture.now, game_pid=123, role="G", revision=7, snapshot_epoch=native_epoch}
        fixture.equipment={flashlight={joint="l_weapon",p={0,0,0},q={0,0,0,1},s={1,1,1},lit=true}}
        local delayed = new_observer()
        delayed.guard, delayed.peer = fixture.guard, fixture.peer
        sample(delayed)
        assert(delayed.written[1].available == false, "missing initial area should withdraw the pose")
        delayed.scene_address, delayed.native_area = 21, fixture.native_area
        sample(delayed)
        assert(#delayed.written == 1, "scene replaced before initial published area")
        sample(fixture)
        assert(fixture.written[2].campaign_attempt_id == attempt, "stationary pose did not enter the campaign")
        assert(fixture.written[2].body_model=='pl1010', 'observed body must use matching native mesh and material')
        assert(fixture.written[2].equipment.flashlight.lit)
        assert(fixture.written[2].campaign_area.map == 112 and fixture.written[2].campaign_local_context.scene == "20")
        assert(fixture.written[2].motion.bank == 1000 and fixture.written[2].motion.frame == 6
            and fixture.written[2].motion.end_frame == 48)
        assert(fixture.written[2].motion.bank_type == 0x80000004,
            "the scoped sample must carry the source node's full unsigned bank type")
        local release = fixture.guard
        fixture.guard = nil
        sample(fixture)
        assert(fixture.written[3].available == false)
        assert(fixture.written[3].equipment == nil)
        release.has_player = false -- The guard's observer field can lag a temporary failure.
        fixture.guard = release
        sample(fixture)
        assert(fixture.written[4].campaign_attempt_id == attempt, "a transient proof failure stranded the sender")
        fixture.peer.snapshot_epoch = string.rep("e", 16)
        sample(fixture)
        assert(fixture.written[5].available == false, "a replaced native connection retained the old tag")
        fixture.peer.snapshot_epoch = native_epoch
        sample(fixture)
        assert(fixture.written[6].campaign_attempt_id == attempt)
        fixture.scene_address, fixture.loaded = 21, false
        fixture.position.x = 5
        sample(fixture)
        assert(fixture.written[7].available == false and fixture.written[7].position == nil)
        assert(fixture.written[7].campaign_attempt_id == nil)
        fixture.scene_address, fixture.loaded = 20, true
        sample(fixture)
        assert(#fixture.written == 7, "old scene token was reusable after a scene change")
        fixture.scene_address, fixture.loading = 21, true
        fixture.native_area = {scenario = 1, map = 119, area = 9}
        sample(fixture)
        assert(#fixture.written == 7, "reported a new area while the scene was loading")
        fixture.loading = false
        sample(fixture)
        assert(fixture.written[8].campaign_attempt_id == attempt)
        assert(fixture.written[8].campaign_area.map == 119 and fixture.written[8].campaign_local_context.scene == "21")
        fixture.area_during_transform = {scenario = 1, map = 119, area = 10}
        sample(fixture)
        assert(fixture.written[9].available == false, "area changed during pose sampling")
        sample(fixture)
        assert(fixture.written[10].campaign_area.area == 10, "same-map area change was lost")
        local hold = fixture.guard.load_hold
        local function bind(request, session, attempt_id, scene)
            fixture.guard.policy_id, fixture.guard.load_request_id = request, request
            hold.load_request_id, hold.pause_id = request, request
            hold.campaign.session_id, hold.campaign.attempt_id, hold.campaign.local_scene = session, attempt_id, scene
        end
        local new_id, new_attempt = string.rep('1',32), string.rep('2',32)
        bind(new_id, 'new-session', new_attempt, '22')
        sample(fixture)
        assert(fixture.written[#fixture.written].available == false, "replacement release must match the native scene")
        fixture.scene_address = 22
        sample(fixture)
        assert(fixture.written[#fixture.written].campaign_attempt_id == new_attempt,
            "a newly released campaign in the same engine process must publish a fresh scoped pose")
        bind(id, 'session', attempt, '20')
        fixture.scene_address = 20
        sample(fixture)
        assert(fixture.written[#fixture.written].available == false, "replayed release revived a retired sender")
    end},
    {"refreshes a stationary pose and reports absence and return", function()
        local fixture = new_observer()
        sample(fixture)
        sample(fixture)
        assert(#fixture.written == 1 and fixture.written[1].observed_at == 100)
        fixture.now = 101
        sample(fixture)
        assert(#fixture.written == 2 and fixture.written[2].observed_at == 101)
        assert(fixture.written[2].position[1] == fixture.written[1].position[1])
        fixture.loaded = false
        sample(fixture)
        fixture.now = 102
        sample(fixture)
        assert(#fixture.written == 3 and fixture.written[3].available == false)
        assert(fixture.written[3].position == nil and fixture.written[3].rotation == nil)
        fixture.loaded = true
        sample(fixture)
        assert(#fixture.written == 4 and fixture.written[4].available == true)
        assert(fixture.written[4].sequence == 4)
    end},
    {"emits rotation at an unchanged position", function()
        local fixture = new_observer()
        sample(fixture)
        fixture.rotation.y, fixture.rotation.w = 0.5, 0.5
        sample(fixture)
        assert(#fixture.written == 2, "rotation-only sample was dropped")
        local pose = fixture.written[2]
        assert(pose.sequence == 2 and pose.position[1] == 0)
        assert(pose.rotation[2] == 0.5 and pose.rotation[4] == 0.5)
    end},
    {"does not resend an equivalent quaternion with flipped sign and scale", function()
        local fixture = new_observer()
        fixture.rotation.y, fixture.rotation.w = 0.5, 0.5
        sample(fixture)
        fixture.rotation.y, fixture.rotation.w = -1, -1
        sample(fixture)
        assert(#fixture.written == 1, "equivalent orientation produced another sample")
    end},
    {"emits translation and suppresses unchanged poses", function()
        local fixture = new_observer()
        sample(fixture)
        sample(fixture)
        fixture.position.x = 1
        sample(fixture)
        assert(#fixture.written == 2 and fixture.written[2].position[1] == 1)
    end},
    {"emits motion-only changes without losing the player pose", function()
        local fixture = new_observer()
        fixture.motion = {bank = 1, id = 160, name = "pl00_0160_OFF_Gazing_Idle_F_Loop",
            frame = 10, end_frame = 1100}
        sample(fixture)
        assert(fixture.written[1].motion.frame == 10)
        fixture.motion.frame = 12
        sample(fixture)
        assert(#fixture.written == 2 and fixture.written[2].motion.frame == 12)
        fixture.motion_error = true
        sample(fixture)
        assert(#fixture.written == 3 and fixture.written[3].motion == nil)
        assert(fixture.written[3].position[1] == 0)
    end},
    {"retries an unchanged pose after an output failure", function()
        for _, failure in ipairs({"fail_open", "fail_write", "fail_close", "fail_encoding"}) do
            local fixture = new_observer()
            sample(fixture)
            fixture.position.x = 2
            fixture[failure] = true
            sample(fixture)
            assert(#fixture.written == 1, failure .. " was accepted")
            fixture[failure] = false
            sample(fixture)
            assert(#fixture.written == 2, failure .. " consumed the new pose")
            assert(fixture.written[2].sequence == 2 and fixture.written[2].position[1] == 2)
        end
    end},
    {"reports an unavailable pose when the position or quaternion is invalid", function()
        local fixture = new_observer()
        fixture.position.x = 0 / 0
        sample(fixture)
        fixture.position.x, fixture.rotation.w = 0, 0
        sample(fixture)
        assert(#fixture.written == 1 and fixture.written[1].available == false)
        fixture.rotation.w = 1
        sample(fixture)
        assert(#fixture.written == 2 and fixture.written[2].sequence == 2)
    end},
}

cases[#cases+1] = {"keeps the host story while publishing each role's actual native survivor", function()
    -- Native input/physics are not emulated here. This pins the observer contract
    -- after the new-game driver selects a different local survivor on the guest.
    for scenario=0,1 do
        for _,role in ipairs({'H','G'}) do
            local f=new_observer()
            local local_character=role=='H' and scenario or 1-scenario
            f.body_model=local_character==0 and 'pl0010' or 'pl1010'
            f.native_area={scenario=scenario,map=347,area=0}
            f.motion={bank=1000,id=160,bank_type=local_character,name='observed_native_'..f.body_model,
                frame=12,end_frame=48}
            -- Synthetic source resource proves forwarding; no installed path claim.
            local motion_list='sectionroot/animation/player/'..(local_character==0 and 'pl00' or 'pl10')
                ..'/motion/test_guest_run.motlist'
            f.motion_list='natives/stm/'..motion_list..'.99'
            local id,epoch,attempt,run=('a'):rep(32),('b'):rep(16),('c'):rep(32),('d'):rep(32)
            f.guard={schema=1,at=100,active=true,protection_active=true,in_title=false,load_phase='scene_loaded',
                load_error='',policy_id=id,load_request_id=id,guard_run_id='guard',protection={game_pid=123,run_id=run},
                load_hold={schema=1,scope='prepared_load_native_pause',observed_at=100,phase='released',native_phase='released',
                    load_request_id=id,pause_id=id,guard_run_id='guard',campaign={session_id='session',game_pid=123,
                        role=role,revision=7,snapshot_epoch=epoch,attempt_id=attempt,scenario=scenario,
                        protection_run_id=run,local_player='10',local_scene='20'}}}
            f.peer={schema=1,at=100,game_pid=123,role=role,revision=7,snapshot_epoch=epoch}
            sample(f)
            local pose=f.written[1]
            assert(pose.available and pose.campaign_attempt_id==attempt and pose.campaign_area.scenario==scenario)
            assert(pose.body_model==f.body_model and pose.motion.name==f.motion.name
                and pose.motion.bank_type==local_character,'native survivor identity was inferred from the host story')
            assert(pose.motion.list==motion_list,'actual native source list was not forwarded')
            f.motion_list=f.motion_list:gsub('test_guest_run','test_guest_walk')
            sample(f)
            assert(#f.written==2 and f.written[2].motion.list==motion_list:gsub('test_guest_run','test_guest_walk'),
                'resource-only native replacement was cached or suppressed with a stationary pose')
            f.position.x=1;f.motion.frame=24;sample(f)
            assert(#f.written==3 and f.written[3].position[1]==1 and f.written[3].motion.frame==24,
                'the alternate survivor stopped publishing movement or native animation phase')
            f.guard=nil;sample(f)
            assert(f.written[4].available==false,'native survivor retained an old campaign scope')
        end
    end
end}

local failures = 0
for _, case in ipairs(cases) do
    local ok, err = pcall(case[2])
    if ok then
        print("ok - " .. case[1])
    else
        failures = failures + 1
        io.stderr:write("not ok - " .. case[1] .. ": " .. tostring(err) .. "\n")
    end
end
print(string.format("%d Lua observer tests, %d failures", #cases, failures))
if failures > 0 then os.exit(1) end
