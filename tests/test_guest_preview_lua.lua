local f = {scene=11, area={scenario=0,map=174,area=0}, active=false, samples={}, clears=0, logs={}, text={},
    player_reads=0, scope_reads=0, scene_reads=0, motion_type_reads=0, advances=0}
local native_motion_type = dofile('tests/motion_identity_fixture.lua')
local node_values = {get_MotionBankID=1000,get_MotionID=160,get_MotionBankType=4,
    get_MotionName='observed_idle',get_Frame=8,get_EndFrame=200}
local node = {call=function(_,name) return node_values[name] end}
local layer = {call=function(_,name) assert(name=='get_HighestWeightMotionNode'); return node end}
local motion = {call=function(_,name)
    if name=='getLayerCount' then return 1 end
    assert(name=='getLayer(System.UInt32)'); return layer
end}
local transform = {get_position=function() return {x=2,y=3,z=4} end,
    get_rotation=function() return f.rotation or {x=0,y=0,z=0,w=1} end}
local player = {get_address=function() return 10 end,call=function(_,name)
    if name=='get_Transform' then return transform end
    assert(name=='getComponent(System.Type)'); return motion
end}
local env
env = setmetatable({
    reframework={get_game_name=function() return 're2' end,is_key_down=function(_,key)
        assert(key==0x74); return f.down==true
    end},
    re={on_pre_application_entry=function(entry,fn) assert(entry=='UpdateBehavior'); f.update=fn end,
        on_script_reset=function(fn) f.reset=fn end,on_frame=function(fn) f.draw=fn end},
    sdk={get_tdb_version=function() return 70 end,typeof=function() f.motion_type_reads=f.motion_type_reads+1; return 'motion' end,
        find_type_definition=native_motion_type,
        game_namespace=function(name) return name end,get_managed_singleton=function(name)
            if name=='PlayerManager' then
                f.player_reads=f.player_reads+1
                return {call=function() if not f.no_player then return player end end}
            end
            if name=='app.ropeway.gamemastering.MainFlowManager' then return {call=function(_,method)
                assert(method=='get_IsInGameNotPause'); return not f.paused
            end} end
        end},
    draw={text=function(s) f.text[#f.text+1]=s end},
    log={info=function(s) f.logs[#f.logs+1]=s end},
    fs={read=function(path)
        assert(path=='re2_coop_native_collision_preview.json')
        return f.physics_config and 'config' or nil
    end},
    json={load_string=function() return f.physics_config end},
    require=function(name)
        if name=='re2_coop.motion_identity' then
            return assert(loadfile('reframework/autorun/re2_coop/motion_identity.lua','t',env))()
        end
        if name=='re2_coop.cutscene_test_peer' then return {active=function() f.scope_reads=f.scope_reads+1;return f.active end,
            preview_ready=function() return f.intro_ended end} end
        if name=='re2_coop.campaign_pose_scope' then
            return {scene_address=function() f.scene_reads=f.scene_reads+1;return f.scene end,
                read_area=function() return not f.loading and f.area or nil end,
                same_area=function(a,b) return a and b and a.scenario==b.scenario and a.map==b.map and a.area==b.area end}
        end
        if name=='re2_coop.owned_character_controller' then
            return {attach=function(root,p,current)
                f.physics_attaches=(f.physics_attaches or 0)+1
                assert(root==f.root and root~=player and p==player)
                local actual,source,scene=current()
                assert(actual==root and source==player and scene==f.scene)
                if f.physics_partial_create then return nil,'owned_physics_root_cleanup_required' end
                f.physics_alive=true
                return {clear=function()
                    f.physics_clears=(f.physics_clears or 0)+1
                    f.cleanup_order=f.cleanup_order or {};f.cleanup_order[#f.cleanup_order+1]='physics'
                    if f.physics_fail_clear then return false end
                    f.physics_alive=false;return true
                end,sample=function()
                    f.physics_samples=(f.physics_samples or 0)+1
                    return {frame=f.physics_samples,advanced=true,wall_contacts=1,ground_contacts=0,ceiling_contacts=0}
                end}
            end}
        end
        assert(name=='re2_coop.campaign_avatar')
        return {valid_motion=function(m) return m and m.name=='observed_idle' end,new=function(preview,clock,before_clear)
            assert(preview==true and type(before_clear)=='function')
            f.root={get_address=function() return 30 end}
            return {update=function(_,p,sample) assert(p==player); f.samples[#f.samples+1]=sample; return true,'visible' end,
                preview_root=function() return f.root end,
                advance=function()
                    f.advances=f.advances+1
                    if f.internal_clear then
                        before_clear();f.root=nil;f.physics_alive=false;return false
                    end
                end,
                clear=function()
                    if f.fail_clear then error('native renderer busy') end
                    before_clear()
                    assert(not f.physics_alive or f.physics_fail_clear,'destroyed preview before native capsule cleanup')
                    f.cleanup_order=f.cleanup_order or {};f.cleanup_order[#f.cleanup_order+1]='root'
                    f.root=nil;f.physics_alive=false;f.clears=f.clears+1
                end}
        end}
    end}, {__index=_G})
local script=loadfile('reframework/autorun/re2_coop_guest_preview.lua','t',env)
if script then script() end
assert(f.update and f.reset and f.draw,'solo guest renderer is missing')
local function tick() for _=1,6 do f.update() end; f.draw() end
local function press() f.down=true; tick(); f.down=false; tick() end
tick(); assert(#f.samples==0 and #f.text==0)
f.active=true; f.loading=true
tick()
assert(f.player_reads==0 and f.scope_reads==0 and f.scene_reads==0 and f.motion_type_reads==0,
    'an unrequested preview touched the game while the new campaign was loading')
press()
f.loading=false
tick()
assert(f.scene_reads==0 and #f.samples==0,'an early key press was replayed after the world loaded')
press(); assert(#f.samples==0,'waiting intro admitted the preview')
f.intro_ended=true; f.loading=true
press(); assert(f.scene_reads==0 and f.player_reads==0,'loading world was inspected after F5')
f.loading=false; f.paused=true
press(); assert(#f.samples==0,'pause admitted preview')
f.paused=false
tick(); assert(#f.samples==0)
press()
local sample=assert(f.samples[1],'F5 in playable world did not render')
assert(sample.motion.bank==1000 and sample.motion.frame==8 and sample.campaign_area.map==174)
assert(sample.motion.bank_type==4, 'the protected preview must exercise typed clip selection')
assert(sample.origin.x>2 and sample.origin.y==3 and sample.origin.z>4)
assert(f.advances>0, 'the preview must advance the renderer between sample ticks')
assert(f.text[#f.text]:find('Simulierter Gast',1,true))
assert(not sample.campaign_attempt_id and not sample.session_id)
f.rotation={x=0,y=math.sqrt(0.5),z=0,w=math.sqrt(0.5)}
tick(); assert(f.samples[#f.samples].origin.z<4,'offset did not follow player rotation')
f.scene=12
tick(); assert(f.clears==1,'the old scene retained its preview')
local scene_count=#f.samples
tick(); assert(#f.samples==scene_count,'changed scene rearmed the preview')
press()
f.no_player=true
tick()
local count=#f.samples
tick(); assert(#f.samples==count,'missing player supplied a preview')
f.no_player=false
tick(); assert(#f.samples==count,'lost player rearmed the preview'); press(); assert(#f.samples>count)
press(); count=#f.samples
tick(); assert(#f.samples==count,'F5 could not disable the preview')
press()
local before=f.clears
f.active=false
tick(); assert(f.clears==before+1,'preview survived real lobby or opt-out')
local after=#f.samples
tick(); assert(#f.samples==after)
f.active=true
tick(); assert(#f.samples==after,'scope restoration rearmed the preview'); press(); before=f.clears
f.fail_clear=true; press(); after=#f.samples; f.fail_clear=false
tick(); assert(#f.samples==after and f.clears==before+1,'failed teardown resumed the disabled renderer')
press(); before=f.clears
f.reset(); assert(f.clears==before+1,'preview survived script reset')
assert(not f.physics_attaches,'ordinary solo preview activated native physics without explicit opt-in')
f.physics_config={schema=1,enabled=true,foreign=true}
press();assert(not f.physics_attaches,'unknown configuration keys enabled native physics');press()
f.physics_config={schema=1,enabled=true}
press()
assert(f.physics_attaches==1 and f.physics_samples>0,'explicit opt-in did not attach the native preview controller')
local physical_clears=f.physics_clears or 0
press()
assert(f.physics_clears==physical_clears+1 and not f.physics_alive)
assert(f.cleanup_order[#f.cleanup_order-1]=='physics' and f.cleanup_order[#f.cleanup_order]=='root',
    'native capsule was not cleared before preview root destruction')
press();before=f.clears
f.physics_fail_clear=true;press()
assert(f.clears==before+1 and not f.root,'uncertain component cleanup did not destroy the owned preview root')
f.physics_fail_clear=false
f.physics_partial_create=true;before=f.clears;press()
assert(f.clears==before+1 and not f.root,'partial native component creation retained the preview root')
f.physics_partial_create=false
local tries=f.physics_attaches
tick();tick()
assert(f.physics_attaches==tries,'failed physics test rearmed itself without a new F5 request')
press();assert(f.physics_alive)
tries=f.physics_attaches;physical_clears=f.physics_clears
f.internal_clear=true;tick();f.internal_clear=false
assert(f.physics_clears==physical_clears+1 and not f.physics_alive,
    'renderer internal advance cleanup bypassed the native capsule')
tick();tick();assert(f.physics_attaches==tries,'internal cleanup automatically rearmed native physics')
print('ok - local preview follows the observed player, remains visibly simulated and clears on scope or scene loss')
