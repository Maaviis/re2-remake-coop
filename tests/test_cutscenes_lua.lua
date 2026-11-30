package.path = 'reframework/autorun/?.lua;' .. package.path
local loaded, mod = pcall(require, 're2_coop.cutscenes')
assert(loaded, 'the paired cutscene coordinator is required')
local attempt = string.rep('d',32)
local function doc(role,peer)
    return {schema=1,role=role,attempt_id=attempt,game_pid=13,at=1234,peer=peer}
end
local function pair()
    local clock=function() return 1234 end
    local host, guest = mod.new(clock), mod.new(clock)
    local function sync()
        local h, g = host:record(), guest:record()
        host:connect(doc('H',g)); guest:connect(doc('G',h))
    end
    sync()
    return host,guest,sync
end
local function start()
    local host, guest, sync = pair()
    assert(not host:admit('evt_20001','timeline:1'))
    sync()
    assert(not guest:admit('evt_20001','movie:8') and guest:record().phase=='waiting')
    sync()
    assert(host:admit('evt_20001','timeline:1'))
    sync()
    assert(guest:admit('evt_20001','movie:8')); sync()
    return host,guest,sync
end
local solo = mod.new()
assert(solo:admit('evt_20001','movie:1') and solo:record()==nil)
local simulated_scope=doc('H'); simulated_scope.simulated=true
local simulation=mod.new(function() return 1234 end)
simulation:connect(simulated_scope)
assert(not simulation:admit('evt_20001','timeline:1'))
simulation:connect(nil,true)
assert(simulation:record()==nil and simulation:admit('evt_20001','timeline:1'),
    'an explicit solo termination must retire its waiting scene')
local host,guest,sync = start()
assert(host:admit('evt_20001','movie:2'))
assert(host:record().occurrence==1)
assert(not guest:host_menu('movie:8'), 'guest cannot initiate a skip')
assert(host:host_menu('timeline:1')); sync()
assert(not guest:authorized() and host:record().decision=='none')
host:finish('movie:2', true); sync()
assert(not guest:authorized() and host:record().phase=='playing')
host:finish('timeline:1', true); sync()
assert(guest:authorized() and host:record().decision=='host_skipped')
assert(not host:admit('evt_20002','timeline:2') and host:record().event=='evt_20001',
    'hold the next host scene until the guest finishes')
local terminal=host:record()
guest:connect(nil); assert(not guest:authorized())
guest:connect(doc('G',terminal)); assert(guest:authorized())
guest:finish('movie:8'); sync()
assert(guest:record().decision=='none')
assert(not host:admit('evt_20001','timeline:1') and host:record().occurrence==2)
sync(); assert(not guest:admit('evt_20001','movie:8')); sync()
assert(host:admit('evt_20001','timeline:1')); sync(); assert(guest:admit('evt_20001','movie:8'))
guest:connect(doc('G',terminal)); assert(not guest:authorized(), 'stale occurrence')
host,guest,sync=start()
assert(host:host_menu('timeline:1'))
host:finish('timeline:1',false); sync()
assert(not guest:authorized() and host:record().decision=='none', 'ignored native request followed by a natural end')
host,guest,sync=start()
host:finish('timeline:1',true); sync()
assert(not guest:authorized(), 'native teardown alone cannot stand in for the host menu choice')
local lease=doc('G',terminal)
local now=1234
local boundary=mod.new(function() return now end)
boundary:connect(lease); assert(boundary:admit('evt_20001','movie:8') and boundary:authorized())
now=1237; assert(not boundary:authorized(), 'recheck host completion lease at dispatch')
host,guest,sync = pair()
assert(not host:admit('evt_20001','timeline:1')); sync()
assert(not guest:admit('evt_20001','movie:8')); sync()
assert(host:admit('evt_20001','timeline:1')); host:finish('timeline:1'); sync()
assert(guest:admit('evt_20001','movie:8'), 'a short host occurrence still witnesses the committed start')
for _,fast in ipairs({'H','G'}) do
    host,guest,sync=start()
    local first,second=host,guest
    local first_key,second_key='timeline:1','movie:8'
    if fast=='G' then first,second=guest,host; first_key,second_key=second_key,first_key end
    assert(host:host_menu('timeline:1'))
    first:finish(first_key,true)
    for _=1,6 do
        sync()
        assert(not first:admit('evt_20002','car') and first:record().phase=='ended')
    end
    second:finish(second_key,true)
    -- The faster peer may never receive the other's ended packet. Its next
    -- matching arrival still acknowledges the previous scene.
    if fast=='H' then guest:connect(doc('G',host:record())) else host:connect(doc('H',guest:record())) end
    assert(not second:admit('evt_20002','car'))
    sync();first:admit('evt_20002','car');sync()
    assert(host:admit('evt_20002','car'));sync()
    assert(guest:admit('evt_20002','car') and guest:record().decision=='none')
end
print('Back-to-back scenes acknowledged after either host or guest finished first')
host,guest,sync = start()
host:finish('timeline:1'); guest:finish('movie:8'); sync()
host:connect(nil,false,true)
assert(not host:admit('evt_10005','timeline:2') and host:record().phase=='ended',
    'a fresh local campaign must hold a newly reached scene during a missing peer receipt')
host:connect(nil,false,false)
assert(host:admit('evt_10005','timeline:2'),
    'a missing local campaign must stop holding a previously unowned scene')
host:connect(nil,false,true)
assert(not host:admit('evt_10005','timeline:2'))
sync()
assert(not host:admit('evt_10005','timeline:2') and host:record().event=='evt_10005')
sync()
assert(not guest:admit('evt_10005','movie:7'))
sync()
assert(host:admit('evt_10005','timeline:2'), 'restored receipts must use matching native arrival')
sync(); assert(guest:admit('evt_10005','movie:7'))
local h,g,exchange=pair()
assert(not h:admit('evt_20001','timeline:1'))
assert(not g:admit('evt_20002','movie:2')); exchange()
assert(not h:admit('evt_20002','movie:2'))
assert(not g:admit('evt_20001','timeline:1') and g:record().event=='evt_20001',
    'guest follows host ordering and publishes arrival before playing')
exchange(); assert(h:admit('evt_20001','timeline:1'))
exchange(); assert(g:admit('evt_20001','timeline:1'))
g:finish('timeline:1');h:finish('timeline:1');exchange()
assert(not g:admit('evt_20002','movie:2'));exchange()
assert(h:admit('evt_20002','movie:2') and h:record().occurrence==1)
exchange();assert(g:admit('evt_20002','movie:2') and g:record().occurrence==1)
-- Run the normal autorun with only the engine/ImGui/file boundary substituted.
local hooks, frames, calls, keys, drawn, received, publication = {}, {}, {}, {}, {}, nil, nil
local root='app.ropeway.'
local timeline=root..'timeline.TimelinePerformance'
local event_manager=root..'gamemastering.TimelineEventManager'
local contents=root..'timeline.TimelineContents'
local player=root..'movie.MoviePlayer'
local manager=root..'gamemastering.MovieManager'
local enum=root..'timeline.TimelineDefine.EventID'
local defs={}
local function type_of(name)
    return {get_full_name=function() return name end}
end
local function definition(name)
    local d=type_of(name)
    local values={EV000=20000,PreStart=2,Standby=3,PlayStart=4,Play=5,Kick=6,Request=7,Wait=0,Setup=0,SKIP=3,Refresh=11,Finish=7,Cleanup=6}
    if name:match('EventOrder$') then values.Play=1 end
    if name:match('Phase$') then values.Play=8;values.Finish=12 end
    function d:get_fields()
        local function event(name, id)
            return {is_static=function() return true end, get_name=function() return name end, get_data=function() return id end}
        end
        return {event('EV000',20000), event('EV011',20011), event('CF001',10001)}
    end
    function d:get_field(key)
        return {is_static=function() return true end,get_data=function() return values[key] end}
    end
    function d:get_method(key)
        local args, returns={},'System.Void'
        if key=='requestPlayAndFinishEvent' then args={type_of(player),type_of('System.Boolean'),type_of(enum)};returns='System.Boolean' end
        if key=='requestPlayWithPlayer' then args={type_of(player),type_of('System.Action'),type_of('System.Action')} end
        local method={is_static=function() return false end,get_param_types=function() return args end,
            get_return_type=function() return type_of(returns) end,key=name..'.'..key}
        function method:call(obj,...) return obj:call(key,...) end
        return method
    end
    return d
end
local storage={}
thread={get_id=function() return 42 end,get_hook_storage=function() return storage end}
sdk={find_type_definition=function(name) defs[name]=defs[name] or definition(name);return defs[name] end,
    to_managed_object=function(value) return value end,to_int64=function(x) return type(x)=='table' and x:get_address() or x end,
    get_tdb_version=function() return 70 end,PreHookResult={CALL_ORIGINAL=1,SKIP_ORIGINAL=2},
    hook=function(method,pre,post) hooks[method.key]={pre,post} end}
local function invoke(t,method,obj,orig,...)
    local outer=storage;storage={}
    local h=hooks[t..'.'..method]
    local result=314
    if not h or h[1]({0,obj,...})~=2 then
        calls[method]=(calls[method] or 0)+1
        if orig then result=orig() end
    end
    if h then result=h[2](result) end
    storage=outer
    return result
end
local function object(t,address,fields)
    local o={get_address=function() return address end,get_type_definition=function() return sdk.find_type_definition(t) end,
        get_field=function(_,key) return fields[key] end}
    function o:call(key,...)
        if type(fields[key])=='function' then return fields[key](...) end
        if fields[key]~=nil then return fields[key] end
        return invoke(t,key,self,nil,...)
    end
    return o
end
local camera_fields={get_CameraEventPlay=true,get_CameraEventEnableSkip=true}
local camera=object(event_manager,501,camera_fields)
sdk.get_managed_singleton=function(name) if name==event_manager then return camera end end
local wall=1234
os.time=function() return wall end
reframework={get_game_name=function() return 're2' end,is_key_down=function(_,k) return keys[k] or false end,
    is_drawing_ui=function() return false end}
local updates={}
re={on_frame=function(cb) frames[#frames+1]=cb end,
    on_pre_application_entry=function(name,cb) assert(name=='UpdateBehavior');updates[#updates+1]=cb end}
local function tick() for _,f in ipairs(updates) do f() end end
local function draw() for _,f in ipairs(frames) do f() end end
local function frame() tick(); draw() end
local layer={add_rect_filled=function() end,add_text=function(_,a,b,c) drawn[#drawn+1]=c end}
imgui={get_foreground_draw_list=function() return layer end,get_display_size=function() return {x=1280,y=720} end,
    calc_text_size=function() return {x=200,y=15} end}
fs={read=function() return '' end}
json={load_file=function() return nil end,dump_file=function() error('simulator must not publish real records') end}
local hud_warnings=0
log={info=function() end,error=function(msg) error(msg) end,warn=function() hud_warnings=hud_warnings+1 end}
local sim_on,cross_clock_boundary,sim_role=false,false,'H'
package.loaded['re2_coop.cutscene_test_peer']={
    poll=function(real)
        if sim_on and not real then
            if cross_clock_boundary then wall=wall+1; cross_clock_boundary=false end
            local d=doc(sim_role,received); d.simulated=true; d.at=os.time(); return d
        end
    end,publish=function(r) publication=r end}
-- Replay the first transition from b3ac2eb on the shipping entry point.
-- Guest arrival at the car was observed. Host car entry below is the native
-- retry we want to remain possible while the host still has no guest reply.
local function consumer_transition(role, host_skipped)
    local old_fs,old_json,old_clock,old_key=fs,json,os.clock,reframework.is_key_down
    local old_calls=calls
    calls={}
    local time_ms,input_reads=0,0
    local local_pid=role=='H' and 101 or 202
    local receipt={schema=1,role=role,game_pid=local_pid,attempt_id=string.rep('6',32),
        local_run_id=string.rep('5',32)}
    local epoch,request,session=string.rep('a',16),string.rep('b',32),string.rep('c',32)
    local membership={schema=1,revision=1,role=role,game_pid=local_pid,snapshot_epoch=epoch}
    local hold={schema=1,scope='prepared_load_native_pause',phase='released',native_phase='released',
        load_request_id=request,pause_id=request,guard_run_id='guard',
        campaign={role=role,session_id=session,revision=1,game_pid=local_pid,snapshot_epoch=epoch,
            attempt_id=receipt.attempt_id,protection_run_id=receipt.local_run_id,scenario=1,local_player='10',local_scene='20'},
        release={id=request,snapshot_epoch=epoch}}
    local guard={schema=1,active=true,protection_active=true,in_title=false,load_phase='scene_loaded',load_error='',
        load_request_id=request,policy_id=request,guard_run_id='guard',load_hold=hold,
        protection={game_pid=local_pid,local_role=role,run_id=receipt.local_run_id}}
    local files={['re2_coop_cutscene_peer.json']=receipt,['re2_coop_native_peer.json']=membership,
        ['re2_coop_save_guard.json']=guard,
        ['re2_coop_local_session.json']={schema=1,local_role=role,game_pid=local_pid,run_id=receipt.local_run_id,
            revision=1,session_id=session}}
    local read_count=0
    fs={read=function(path)
        read_count=read_count+1
        return files[path] and read_count..':'..path or ''
    end}
    json={load_string=function(bytes) return files[bytes:match(':(.+)$')] end,
        dump_file=function() error('the consumer cannot publish scene decisions') end}
    os.clock=function() return time_ms/1000 end
    reframework.is_key_down=function() input_reads=input_reads+1; return false end
    dofile('reframework/autorun/re2_coop_cutscenes.lua')
    local function sample(ms,phase,skipped)
        time_ms=ms
        wall=1234+math.floor(ms/1000)
        receipt.at,membership.at,guard.at,hold.observed_at=wall,wall,wall,wall
        receipt.peer=phase and {event='evt_20011',occurrence=1,phase=phase,
            vote=skipped and 1 or 0,decision=skipped and 'host_skipped' or 'none'}
        tick()
    end
    local function receiver(id,address)
        local fields={get_IsCameraEvent=true,get_ID=id,get_Skiped=false}
        local info=object(root..'timeline.PerformanceInfo',address,fields)
        local native={get_State=4,get_CurrentEventInfo=info}
        local perf=object(timeline,address+1,native)
        return perf,native,info,fields
    end
    local truck,truck_state,truck_info,truck_fields=receiver(20011,701)
    camera_fields._ActiveCameraEventInfo=truck_info
    local function play(perf,state)
        if state.get_State==4 then invoke(timeline,'playStart',perf,function() state.get_State=5 end) end
    end
    sample(0); play(truck,truck_state)
    sample(723,'waiting'); play(truck,truck_state)
    sample(1729,'playing'); play(truck,truck_state)
    assert(truck_state.get_State==5,'fixture must reach the first native scene on '..role)
    if host_skipped or role=='G' then
        invoke(event_manager,'skipEventPauseUI',camera,function() truck_fields.get_Skiped=true end)
        assert(truck_fields.get_Skiped==(role=='H'),'guest timeline menu must resume the native scene without skipping')
        assert((calls.resumeEventPauseUI or 0)==(role=='G' and 1 or 0))
    end
    local movie_fields={_IsOpenPauseUI=true}
    local movie=object(manager,910,movie_fields)
    local function movie_skip()
        local skipped=false
        invoke(manager,'requestSkipMovie',movie,function() skipped=true end)
        return skipped
    end
    assert(movie_skip()==(role=='H'),'guest movie menu must resume the native scene without skipping')
    assert((calls.requestResumeMovie or 0)==(role=='G' and 1 or 0))
    movie_fields._IsOpenPauseUI=false
    assert(movie_skip(),'a movie request outside the pause UI belongs to the engine')
    if role=='G' then
        movie_fields._IsOpenPauseUI=true
        local policy=require('re2_coop.campaign_pose_scope')
        local binding={local_role='G',session_id=session,game_pid=local_pid,revision=1}
        local state={active=true,local_mode=true,local_binding=binding}
        local loader={phase='loading',request_id=request}
        local selection={new_game={},scope={role='G',session_id=session,game_pid=local_pid,membership={revision=1}}}
        policy.local_guest_start=function()
            return policy.owns_guest_start(state,loader,request,selection)
        end
        files['re2_coop_save_guard.json']=nil
        assert(not movie_skip(),'a guest in the intro cannot skip before the world receipt exists')
        local skipped=false
        invoke(event_manager,'skipEventPauseUI',camera,function() skipped=true end)
        assert(not skipped,'early camera intro obeys the same native guest role')
        loader.phase='scene_loaded'
        files['re2_coop_native_peer.json']=nil
        assert(not movie_skip(),'a receipt gap cannot grant skip authority to an active guest')
        state.local_binding=nil
        assert(movie_skip(),'retiring the guest must restore normal native menus')
        state.local_binding=binding
        selection.scope.session_id='other'
        assert(movie_skip(),'another start must not inherit the old role')
        policy.local_guest_start=nil
        files['re2_coop_native_peer.json']=membership
        files['re2_coop_save_guard.json']=guard
        files['re2_coop_cutscene_peer.json']=nil
        assert(not movie_skip(),'guest input policy does not need a scene receipt')
        membership.snapshot_epoch=string.rep('d',16)
        assert(movie_skip(),'a different Steam membership cannot inherit a guest release')
        membership.snapshot_epoch=epoch
        hold.phase='held'
        assert(movie_skip(),'an unreleased campaign cannot change the menu action')
        hold.phase='released'
        membership.at=wall-3
        assert(movie_skip(),'a stale Steam receipt cannot affect an ordinary menu')
        files['re2_coop_save_guard.json']=nil
        assert(movie_skip(),'solo movie menu must retain its native skip')
        local solo_skipped=false
        invoke(event_manager,'skipEventPauseUI',camera,function() solo_skipped=true end)
        assert(solo_skipped,'solo camera menu must retain its native skip')
        files['re2_coop_save_guard.json']=guard
    end
    if role=='H' then sample(6824,'playing') else sample(6824,'ended',host_skipped) end
    invoke(timeline,'updateCleanup',truck,function() truck_state.get_State=7 end)
    local car,car_state=receiver(10001,801)
    local plays_at_first_car_retry
    -- No later guest acknowledgement in either host recording. Exercise the
    -- same loss on the guest as a second, synthetic ordering.
    for _,ms in ipairs({9033,11199,37483,120000}) do
        sample(ms); play(car,car_state)
        if ms==9033 then plays_at_first_car_retry=car_state.get_State==5 end
    end
    local clean=#updates==0 and #frames==0 and input_reads==0
    for key in pairs(hooks) do
        if key~=event_manager..'.skipEventPauseUI' and key~=manager..'.requestSkipMovie' then clean=false end
    end
    hooks,updates,frames,calls={},{},{},old_calls
    fs,json,os.clock,reframework.is_key_down=old_fs,old_json,old_clock,old_key
    camera_fields._ActiveCameraEventInfo=nil
    wall=1234
    return plays_at_first_car_retry,car_state.get_State==5,clean
end
for _,host_skipped in ipairs({true,false}) do
    local host_car,host_eventual,host_clean=consumer_transition('H',host_skipped)
    local guest_car,guest_eventual,guest_clean=consumer_transition('G',host_skipped)
    assert(host_eventual and guest_eventual,
        'consumer blocked native evt_10001 after evt_20011 with no subsequent scene receipt: H='..
        tostring(host_eventual)..' G='..tostring(guest_eventual))
    assert(host_car and guest_car,'native car playback must start on the first eligible tick on both PCs')
    assert(host_clean and guest_clean,'only the two native menu commands may be intercepted')
end
print('Consumer lets both roles advance to the next native scene during a sustained receipt gap')

local ok=pcall(dofile,'reframework/diagnostics/re2_coop_cutscene_sync_experiment.lua')
assert(ok and hooks[timeline..'.playStart'] and hooks[manager..'.requestPlayAndFinishEvent'],
    'experimental diagnostic must install typed movie and camera start gates')
local info_fields={get_IsCameraEvent=false,get_ID=20000,get_EnableSkip=true}
local info=object(root..'timeline.PerformanceInfo',201,info_fields)
local content_fields={get_CurrentOrder=1,get_IsPause=false,get_EventID=20000}
local content=object(contents,301,content_fields)
local t_fields={get_State=2,get_CurrentEventInfo=info,_Contents=content}
local t=object(timeline,401,t_fields)
content_fields.get_Performance=t
camera_fields.get_ActivateContentsList={get_size=function() return 1 end,get_element=function() return content end}
frame(); invoke(timeline,'updateProcess',t)
assert(calls.updateProcess==1)
sim_on=true;frame()
invoke(timeline,'updateProcess',t);assert(calls.updateProcess==2 and not publication)
t_fields.get_State=4
invoke(timeline,'playStart',t);tick()
assert(calls.playStart==1 and not publication,'a non-camera event starts without a partner')
t_fields.get_State=2
info_fields.get_IsCameraEvent=true
-- TDB70 prepares actors and fades in PreStart. A separate TimelineContents.update
-- dispatches playStart on each tick in state 4 until the original changes it to 5.
invoke(timeline,'updateProcess',t,function() t_fields.get_State=4 end)
assert(t_fields.get_State==4,'camera and fade preparation must run before the partner arrives')
local function content_update()
    if t_fields.get_State==4 then
        invoke(timeline,'playStart',t,function() t_fields.get_State=5 end)
    end
end
sim_on=false;tick();content_update()
assert(t_fields.get_State==4 and calls.playStart==1 and not publication,
    'a camera newly reached during a solo peer receipt gap must wait')
sim_on=true;tick()
content_update();tick()
invoke(timeline,'updateProcess',t);content_update();tick()
assert(t_fields.get_State==4 and calls.playStart==1 and publication and publication.phase=='waiting',
    'hold the native camera start across retries and publish waiting without drawing')
local good_layer=imgui.get_foreground_draw_list
imgui.get_foreground_draw_list=function() error('HUD fixture unavailable') end
draw();draw();assert(hud_warnings==1)
imgui.get_foreground_draw_list=good_layer;draw()
assert(table.concat(drawn,' '):match('Simulierter Gast'))
local function hud_text()
    drawn={}
    draw()
    return table.concat(drawn,' ')
end
local waiting_text=hud_text()
assert(waiting_text:find('F2 Gast ankommen lassen',1,true) and not waiting_text:find('F3') and not waiting_text:find('F4'),
    'show only the guest arrival control while waiting')
sim_on=false;tick();content_update()
assert(t_fields.get_State==4 and calls.playStart==1,
    'a missing solo receipt must not release an already waiting native camera')
sim_on=true
cross_clock_boundary=true
tick(); content_update()
assert(t_fields.get_State==4 and calls.playStart==1,
    'a freshly reported solo scope across a wall-clock second must retain its waiting native camera')
received={event='evt_20000',occurrence=1,phase='waiting',vote=0,decision='none'}
tick();content_update();content_update()
assert(calls.playStart==2 and t_fields.get_State==5,'partner arrival releases the original audiovisual start exactly once')
received.phase='playing';frame()
local playing_text=hud_text()
assert(not playing_text:find('F4') and not playing_text:find('F3'))
invoke(timeline,'skip',t)
assert(not calls.skip,'downstream dispatch cannot initiate the host decision')
camera_fields._ActiveCameraEventInfo=info
invoke(event_manager,'skipEventPauseUI',camera,function() camera_fields._SkipEvent=true end);frame()
assert(calls.skipEventPauseUI==1 and not calls.resumeEventPauseUI and publication.decision=='none',
    'run the actual host menu in place')
camera_fields._PauseEvent,camera_fields._WwiseRequestExecEnd=true,true
camera_fields._ExecPause,camera_fields._CurrentPauseState=true,5
info_fields.get_Skiped=false
content_fields.get_IsPause=true
content_fields.skip=function()
    invoke(contents,'skip',content,function()
        content_fields.get_IsPause=false
        invoke(timeline,'skip',t,function() info_fields.get_State=3 end)
    end)
end
tick()
assert(not calls.skip, 'wait until the native audio pause transition completes')
camera_fields._ExecPause,camera_fields._CurrentPauseState=false,0
camera_fields._ActiveCameraEventInfo=object(root..'timeline.PerformanceInfo',202,info_fields)
tick();assert(not calls.skip, 'an unrelated camera must not consume the pending dispatch')
camera_fields._ActiveCameraEventInfo=info
tick();tick()
assert(calls.skip==2 and publication.phase=='playing' and publication.decision=='none')
t_fields.get_State=6
invoke(timeline,'updateCleanup',t);frame()
assert(publication.phase=='playing','cleanup can return early while actors or fades are still running')
invoke(timeline,'updateCleanup',t,function() t_fields.get_State=7 end);frame()
assert(publication.phase=='ended' and publication.decision=='host_skipped')
local m=object(manager,91,{})
local mf={get_CurrentPhase=6,isEnablePause=true}
local mp=object(player,111,mf)
local other=object(player,112,mf)
received.phase='ended';frame()
assert(invoke(manager,'requestPlayAndFinishEvent',m,function() return 0 end,mp,1,20000)==0)
invoke(player,'update',mp); assert(calls.update==1)
assert(invoke(manager,'requestPlayAndFinishEvent',m,function() return 257 end,mp,1,20000)==257)
invoke(player,'update',other); invoke(player,'update',mp); frame()
assert(calls.update==2 and publication.occurrence==2 and publication.phase=='waiting')
received.occurrence,received.phase,received.vote,received.decision=2,'waiting',0,'none';frame()
invoke(player,'update',mp);assert(calls.update==3)
received.phase='playing';frame()
mf.get_CurrentPhase=8
invoke(player,'requestSkip',mp);frame()
assert(not calls.requestSkip and publication.decision=='none')
local movie_menu=object(manager,92,{_StaticPlayer=mp,_IsOpenPauseUI=true})
invoke(manager,'requestSkipMovie',object(manager,93,{_StaticPlayer=other,_IsOpenPauseUI=true}));frame()
assert(publication.decision=='none')
invoke(manager,'requestSkipMovie',object(manager,94,{_StaticPlayer=mp,_IsOpenPauseUI=false}));frame()
invoke(player,'requestSkip',mp);assert(not calls.requestSkip)
invoke(manager,'requestSkipMovie',movie_menu,function()
    invoke(player,'requestSkip',mp,function() mf.get_CurrentPhase=11 end)
end);frame()
assert(calls.requestSkip==1 and not calls.requestResumeMovie and publication.decision=='none')
mf.get_CurrentPhase=12
invoke(player,'doUpdateFinish',mp);frame()
assert(publication.phase=='playing','native finish can still be pending')
invoke(player,'doUpdateFinish',mp,function() mf.get_CurrentPhase=0 end);frame()
assert(publication.phase=='ended' and publication.decision=='host_skipped')
mf.get_CurrentPhase=6
received.phase='ended';frame()
local function forward()
    return invoke(player,'requestPlayWithPlayer',other,nil,mp,'native onplay','native onfinish') and 1
end
assert(invoke(manager,'requestPlayAndFinishEvent',m,forward,mp,1,20000)==1)
local count=calls.update
invoke(player,'update',mp);invoke(player,'update',other);frame()
assert(calls.update==count+1 and publication.occurrence==3,
    'only the forwarded playback receiver may be held, the source player remains untouched')
received.occurrence,received.phase=3,'waiting';frame()
invoke(player,'update',other)
assert(calls.update==count+2)
mf.get_CurrentPhase=8
local paused_forwarded=object(manager,95,{_StaticPlayer=other,_IsOpenPauseUI=true})
invoke(manager,'requestSkipMovie',paused_forwarded,function() invoke(player,'requestSkip',other) end)
mf.get_CurrentPhase=12
invoke(player,'doUpdateFinish',other,function() mf.get_CurrentPhase=0 end);tick()
assert(publication.phase=='ended' and publication.decision=='none',
    'native movie ignored the host request: natural finish cannot authorize a guest skip')

-- Guest control and fresh terminal receipts on the native camera and movie entry points.
sim_role='G';received={event='evt_20000',occurrence=1,phase='playing',vote=0,decision='none'}
tick();t_fields.get_State=4;info_fields.get_Skiped=false
content_update();tick()
local menu_count=calls.skipEventPauseUI
invoke(event_manager,'skipEventPauseUI',camera);tick()
assert(calls.skipEventPauseUI==menu_count and calls.resumeEventPauseUI==1 and publication.decision=='none')
for _,record in ipairs({{'playing',1,'request',1},{'ended',0,'none',1},{'ended',1,'host_skipped',2}}) do
    received.phase,received.vote,received.decision,received.occurrence=table.unpack(record)
    tick();assert(calls.skipEventPauseUI==menu_count)
end
received.occurrence=1
camera_fields.get_CameraEventEnableSkip=false
tick();assert(calls.skipEventPauseUI==menu_count,'respect native skip availability')
camera_fields.get_CameraEventEnableSkip=true
local unexpected_error=log.error
local errors=0
camera_fields.skipEventPauseUI=function() error('test native dispatch rejected') end
log.error=function(message)
    if message:find('test native dispatch rejected',1,true) then errors=errors+1 else unexpected_error(message) end
end
tick();tick();assert(errors==1, 'a failing native skip must not spin')
camera_fields.skipEventPauseUI=function()
    invoke(event_manager,'skipEventPauseUI',camera,function() camera_fields._SkipEvent=true end)
end
camera_fields._SkipEvent=false
sim_on=false;keys[0x75]=true;tick();keys[0x75]=false;tick()
sim_on=true;tick();assert(calls.skipEventPauseUI==menu_count, 'an input during a receipt gap must not retry')
camera_fields._ExecPause=true
keys[0x75]=true;tick();keys[0x75]=false;tick();tick()
assert(calls.skipEventPauseUI==menu_count+1,'apply the host completion once')
local previous_content_skip=content_fields.skip
local old_skips=calls.skip
content_fields.get_IsPause=true
content_fields.skip=function() error('test native dispatch rejected') end
-- Hold the native audio transition for a fresh guest attempt until the callback
-- can be exercised independently of the initial manager request.
do
    camera_fields._ExecPause=false
    tick();tick()
    assert(errors==2 and calls.skip==old_skips)
    content_fields.skip=previous_content_skip
    keys[0x75]=true;tick();keys[0x75]=false;tick()
    assert(calls.skip==old_skips+2 and not content_fields.get_IsPause)
end
log.error=unexpected_error
invoke(timeline,'cancelProcess',t,function() t_fields.get_State=7 end)
tick()
mf.get_CurrentPhase=6
invoke(manager,'requestPlayAndFinishEvent',m,function() return 1 end,mp,1,20000)
invoke(player,'update',mp)
received.occurrence,received.phase,received.vote,received.decision=2,'playing',0,'none'
tick();invoke(player,'update',mp);mf.get_CurrentPhase=8
local skip_count=calls.requestSkip
local movie_count=calls.requestSkipMovie
invoke(manager,'requestSkipMovie',movie_menu);invoke(player,'requestSkip',mp);tick()
assert(calls.requestSkipMovie==movie_count and calls.requestResumeMovie==1 and calls.requestSkip==skip_count)
received.phase,received.vote,received.decision='ended',1,'host_skipped';tick()
invoke(player,'update',mp);invoke(player,'update',mp)
assert(calls.requestSkip==skip_count+1 and hud_text():find('F6'), 'recognize a native no-op and offer one explicit retry')
mf.requestSkip=function() invoke(player,'requestSkip',mp,function() mf.get_CurrentPhase=11 end) end
keys[0x75]=true;tick();keys[0x75]=false;tick()
invoke(player,'update',mp);invoke(player,'update',mp)
assert(calls.requestSkip==skip_count+2)
mf.get_CurrentPhase=12
invoke(player,'doUpdateFinish',mp,function() mf.get_CurrentPhase=0 end);tick()
assert(publication.phase=='ended' and publication.decision=='none')
mf.get_CurrentPhase=6

-- The real bridge may briefly publish no peer document while RE2 still owns
-- the same native campaign namespace. Exercise both the movie binding and the
-- fallback to ordinary playback after that namespace changes.
sim_on=false
local peer_path='re2_coop_cutscene_peer.json'
local guard_path='re2_coop_native_save_guard.json'
local binding={source='steam_storage_guard',active=true,game_pid=13,at=wall,
    run_id=string.rep('a',32),campaign_namespace=string.rep('b',32)}
local real=doc('G')
real.at=wall
local files={[peer_path]=real,[guard_path]=binding}
fs.read=function(path) return files[path] and path or '' end
json.load_string=function(path) return files[path] end
local emitted
json.dump_file=function(path,record)
    assert(path=='re2_coop_cutscene_local.json')
    emitted=record
end
local timer=0
os.clock=function() return timer end
local function read_receipts()
    timer=timer+1
    tick()
end
read_receipts()
files[peer_path]=nil;read_receipts()
local new_movie=object(player,113,mf)
count=calls.update
assert(invoke(manager,'requestPlayAndFinishEvent',m,function() return 1 end,new_movie,1,20000)==1)
invoke(player,'update',new_movie)
assert(calls.update==count and emitted==nil,
    'a movie registered during a real bridge gap is held without publishing a fabricated arrival')
files[peer_path]=real;read_receipts()
invoke(player,'update',new_movie);read_receipts()
assert(calls.update==count and emitted and emitted.phase=='waiting')
real.peer={event='evt_20000',occurrence=1,phase='waiting',decision='none',vote=0}
read_receipts();invoke(player,'update',new_movie)
assert(calls.update==count, 'the guest must not start the next movie while the host is waiting')
real.peer.phase='playing'
read_receipts();invoke(player,'update',new_movie)
assert(calls.update==count+1, 'only the fresh matching peer resumes the held movie')
files[peer_path]=nil; wall=wall+1
local failure={schema=1,role='G',game_pid=real.game_pid,attempt_id=string.rep('f',32),
    transitions={{phase='failed',detail='campaign_protection_lost'}}}
files['re2_coop_campaign_release_status.json']=failure
read_receipts(); drawn={}; draw()
assert(not table.concat(drawn,' '):find('Kampagne angehalten',1,true))
failure.attempt_id=real.attempt_id; wall=wall+1
files[peer_path]=real; real.at,real.peer=wall,nil;binding.at=wall
read_receipts(); drawn={}; draw()
assert(table.concat(drawn,' '):find('Kampagne angehalten',1,true),
    'a terminal release failure for this actual attempt must show recovery instructions')
real.peer={event='evt_20000',occurrence=1,phase='ended',decision='host_skipped',vote=1}
mf.get_CurrentPhase=8;read_receipts()
local stopped_skips=calls.requestSkip
invoke(player,'update',new_movie)
assert(calls.requestSkip==stopped_skips,'terminal release failure cannot be revived by a later receipt')
count=count+1
mf.get_CurrentPhase=12
invoke(player,'doUpdateFinish',new_movie,function() mf.get_CurrentPhase=0 end);mf.get_CurrentPhase=6
files[peer_path]=nil;binding.campaign_namespace=string.rep('c',32);read_receipts()
local next_movie=object(player,114,mf)
invoke(manager,'requestPlayAndFinishEvent',m,function() return 1 end,next_movie,1,20000)
invoke(player,'update',next_movie)
assert(calls.update==count+2,'a different native save namespace cannot hold an unrelated movie')
files[peer_path]=real;read_receipts()
local another_movie=object(player,115,mf)
invoke(manager,'requestPlayAndFinishEvent',m,function() return 1 end,another_movie,1,20000)
invoke(player,'update',another_movie)
assert(calls.update==count+3,'an old bridge attempt cannot adopt a different native save namespace')


-- Consumer local-save sessions have a native membership receipt and no guard.
files[guard_path]=nil
real=doc('G',{event='evt_20000',occurrence=1,phase='waiting',vote=0,decision='none'})
real.attempt_id,real.at,real.local_run_id=string.rep('e',32),wall,string.rep('5',32)
files[peer_path]=real
files['re2_coop_local_session.json']={schema=1,local_role='G',revision=4,game_pid=13,run_id=real.local_run_id}
local membership={schema=1,role='G',revision=4,game_pid=13,at=wall}
files['re2_coop_native_peer.json']=membership
read_receipts()
local local_movie=object(player,116,mf)
count=calls.update
invoke(manager,'requestPlayAndFinishEvent',m,function() return 1 end,local_movie,1,20000)
invoke(player,'update',local_movie);read_receipts()
assert(calls.update==count and emitted.attempt_id==real.attempt_id and emitted.phase=='waiting')
real.peer.phase='playing';read_receipts();invoke(player,'update',local_movie)
assert(calls.update==count+1)
mf.get_CurrentPhase=8
skip_count=calls.requestSkip
local local_menu=object(manager,96,{_StaticPlayer=local_movie,_IsOpenPauseUI=true})
invoke(manager,'requestSkipMovie',local_menu);invoke(player,'update',local_movie)
assert(calls.requestSkip==skip_count)
real.peer.phase,real.peer.vote,real.peer.decision='ended',1,'host_skipped'
membership.revision=5;read_receipts();invoke(player,'update',local_movie)
assert(calls.requestSkip==skip_count, 'reject a completed host skip from a different native membership')
membership.revision=4;read_receipts()
mf.requestSkip=function() invoke(player,'requestSkip',local_movie,function() mf.get_CurrentPhase=11 end) end
invoke(player,'update',local_movie);invoke(player,'update',local_movie)
assert(calls.requestSkip==skip_count+1)
mf.get_CurrentPhase=12
invoke(player,'doUpdateFinish',local_movie,function() mf.get_CurrentPhase=0 end);read_receipts()
assert(emitted.phase=='ended' and emitted.decision=='none' and emitted.attempt_id==real.attempt_id)
print('Experimental diagnostic verified native host completion and local-save guest follow in the fixture')
