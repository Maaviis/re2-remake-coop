-- Shipping menu, passive native cleanup and scoped guest application with engine/file doubles.
package.path='reframework/autorun/?.lua;'..package.path
local gm='app.ropeway.gamemastering.TimelineEventManager'
local perf='app.ropeway.timeline.TimelinePerformance'
local movies='app.ropeway.gamemastering.MovieManager'
local function run(role,missing_method,throw_on_dispatch)
    local files, hooks, callbacks, reports={}, {}, {}, {}
    local scope,stage,may_apply=nil,string.rep('e',32),true
    local wall, ms=100,0
    local real_time,real_clock=os.time,os.clock
    os.time=function() return wall end
    os.clock=function() return 0 end -- CPU time may stop while the other PC loads.
    local policy={local_guest_start=function() return scope and role=='G' or false end,
        local_scene_start=function() return scope,stage,may_apply end}
    package.loaded['re2_coop.campaign_pose_scope']=policy
    files['re2_coop_host_skip_config.json']={schema=1,enabled=true}
    local function copy(value)
        if type(value)~='table' then return value end
        local result={}
        for key,item in pairs(value) do result[key]=copy(item) end
        return result
    end
    json={load_file=function(path) return copy(files[path]) end,load_string=function(path) return copy(files[path]) end,
        dump_file=function(path,value) files[path]=copy(value); return true end}
    fs={read=function(path) return files[path] and path or '' end}
    local storage
    thread={get_hook_storage=function() return storage end,get_id=function() return 1 end}
    reframework={get_game_name=function() return 're2' end}
    re={on_pre_application_entry=function(_,cb) callbacks[#callbacks+1]=cb end}
    local manager, active, native, skipped, dispatched, resumes
    local audio_ready,content_event,content_skips=false,nil,0
    local function active_contents()
        return {get_size=function() return active and 1 or 0 end,get_element=function()
            return {call=function(_,name)
                if name=='get_Performance' then return native end
                if name=='get_EventID' then return content_event or active:call('get_ID') end
                if name=='get_IsPause' then return audio_ready end
                if name=='skip' then content_skips=content_skips+1; skipped=true end end} end}
    end
    local function invoke(class,name,obj,original)
        local parent=storage; storage={}
        local hook=hooks[class..name]
        local ret
        if not hook or hook[1]({0,obj})~=2 then ret=original() end
        if hook then hook[2](ret) end
        storage=parent
        return ret
    end
    local function definition(name)
        return {get_method=function(_,method)
            if missing_method and method=='cancelProcess' then return nil end
            return {class=name,name=method,is_static=function() return false end,get_param_types=function() return {} end,
                get_return_type=function() return {get_full_name=function() return 'System.Void' end} end,
                call=function(_,obj)
                    if name=='via.Application' and method=='get_UpTimeSecond' then return ms/1000 end
                    return obj:call(method)
                end} end,
            get_field=function(_,key) return {is_static=function() return true end,get_data=function()
                return ({Setup=0,Play=5,Finish=7,Wait=0,SKIP=3})[key] end} end}
    end
    sdk={get_tdb_version=function() return 70 end,PreHookResult={CALL_ORIGINAL=1,SKIP_ORIGINAL=2},
        find_type_definition=definition,to_managed_object=function(o) return o end,
        get_managed_singleton=function(c) if c==gm then return manager end end,
        hook=function(m,pre,post) hooks[m.class..m.name]={pre,post} end}
    log={info=function(msg) reports[#reports+1]=msg end,warn=function(msg)
        if not missing_method and not (throw_on_dispatch and msg:find('guest menu dispatch:',1,true)) then error(msg) end
        reports[#reports+1]=msg
    end}
    local pending,paused_menu,refuse_next=false,false,false
    local inline_skip
    manager={get_address=function() return 42 end,
        get_field=function(_,key) if key=='_ActiveCameraEventInfo' then return active end
            if key=='_CurrentPauseState' then return 0 end
            if key=='_ExecPause' then return false end
            if key=='_PauseEvent' or key=='_WwiseRequestExecEnd' then return audio_ready end
            if key=='_SkipEvent' then return pending end end}
    function manager:call(method)
        if method=='get_CameraEventPlay' or method=='get_CameraEventEnableSkip' then return active~=nil and not paused_menu end
        if method=='get_ActivateContentsList' then return active_contents() end
        if method=='skipEventPauseUI' then
            invoke(gm,method,self,function()
                dispatched=dispatched+1
                if inline_skip then inline_skip()
                elseif refuse_next then refuse_next=false else pending=true end
            end)
            if throw_on_dispatch and role=='G' and (dispatched==1 or dispatched==2) then
                error('simulated failure on the native return boundary')
            end
        elseif method=='resumeEventPauseUI' then resumes=resumes+1 end
    end
    local serial,state=0,0
    local function scene(event)
        serial=serial+1; skipped=false; pending=false; state=5
        local id=serial
        active={get_address=function() return id end, call=function(_,method)
            if method=='get_ID' then return event end
            if method=='get_IsCameraEvent' then return true end
            if method=='get_Skiped' then return skipped end
            if method=='get_State' then return skipped and 3 or 1 end end}
        native={get_address=function() return 100+id end,call=function(_,name)
            if name=='get_State' then return state elseif name=='get_CurrentEventInfo' then return active end end}
    end
    local function tick()
        ms=ms+250; wall=100+math.floor(ms/1000)
        for _,cb in ipairs(callbacks) do cb() end
    end
    local function finish(immediate_reuse)
        invoke(perf,'updateCleanup',native,function() state=7 end)
        if not immediate_reuse then active=nil; tick() end
    end
    dofile('reframework/autorun/re2_coop_cutscenes.lua')
    tick()
    scope={session_id=string.rep('a',32),attempt_id=string.rep('c',32),game_pid=42,role=role}
    dispatched,resumes=0,0
    scene(20011); tick()
    if missing_method then
        assert(#reports==1 and #callbacks==0,'partial metadata must disable optional follow')
        assert(invoke(perf,'updateCleanup',native,function() return 314 end)==314)
        manager:call('skipEventPauseUI')
        assert(dispatched==0 and resumes==1,'guest input remains protected when observation is unsupported')
        os.time,os.clock=real_time,real_clock
        return
    end
    if role=='H' then
        paused_menu=true
        manager:call('skipEventPauseUI'); tick()
        paused_menu=false
        assert(not files['re2_coop_host_skip_local.json'] or
            #(files['re2_coop_host_skip_local.json'].events or {})==0,'menu alone cannot confirm a skip')
        skipped=true; finish()
        local first=files['re2_coop_host_skip_local.json']
        assert(first and #first.events==1 and first.events[1].event==20011,'native cleanup must publish truck end')
        scene(10001); tick(); manager:call('skipEventPauseUI'); skipped=true; finish()
        local both=files['re2_coop_host_skip_local.json']
        assert(#both.events==2 and both.events[2].event==10001,'consecutive ends must survive before bridge reads')
        scene(20011); tick(); manager:call('skipEventPauseUI'); finish()
        assert(#files['re2_coop_host_skip_local.json'].events==2,'natural cleanup cannot publish a menu intent')
        scene(20011); tick(); refuse_next=true; manager:call('skipEventPauseUI')
        assert(not pending); skipped=true; finish()
        assert(#files['re2_coop_host_skip_local.json'].events==2,'a rejected host choice cannot claim a later scripted skip')
        scene(10001); tick(); skipped=true; manager:call('skipEventPauseUI'); finish()
        assert(#files['re2_coop_host_skip_local.json'].events==2,'a menu after an engine skip cannot claim its end')
        scene(20011); tick(); finish(true)
        state=5; skipped=false; pending=false; tick()
        manager:call('skipEventPauseUI'); skipped=true; finish()
        local events=files['re2_coop_host_skip_local.json'].events
        assert(#events==3 and events[3].event==20011 and events[3].occurrence==5,
            'a reused native owner must count a new playing occurrence after confirmed cleanup')
        scene(10001); tick()
        inline_skip=function()
            invoke(perf,'skip',native,function() skipped=true end)
            invoke(perf,'updateCleanup',native,function() state=7 end)
        end
        manager:call('skipEventPauseUI'); tick()
        local last=files['re2_coop_host_skip_local.json'].events
        assert(#last==4 and last[4].event==10001 and last[4].occurrence==3,
            'a same-owner synchronous native skip and cleanup inside the host command must count exactly once')
    else
        manager:call('skipEventPauseUI')
        assert(dispatched==0 and resumes==1)
        local doc={schema=1,session_id=scope.session_id,attempt_id='foreign',game_pid=42,stage=stage,
            events={{event=20011,occurrence=1},{event=10001,occurrence=1}},at=wall}
        files['re2_coop_host_skip_peer.json']=doc
        tick(); assert(dispatched==0,'foreign start must have no effect')
        doc.attempt_id=scope.attempt_id
        doc.at=wall-5; tick(); assert(dispatched==0,'expired command cannot drive native guest skip')
        doc.at=wall
        may_apply=false; tick(); assert(dispatched==0,'a native campaign hold must retain ownership')
        may_apply=true
        refuse_next=true; tick(); assert(dispatched==1 and not pending)
        tick(); doc.at=wall+1; tick(); tick(); tick(); tick()
        assert(dispatched==2 and pending,'a rejected native request must be retried on a renewed matching receipt')
        tick(); assert(dispatched==2,'a pending native skip must not dispatch twice')
        paused_menu=true; audio_ready=true; content_event=10001; doc.at=wall; tick()
        assert(content_skips==0,'an unrelated paused content must never receive the pending skip')
        content_event=20011; doc.at=wall; tick(); tick()
        assert(content_skips==1 and skipped,'complete the accepted native audio request once on its own content')
        audio_ready,content_event,paused_menu=false,nil,false
        finish()
        scene(10001); doc.at=wall; tick(); tick()
        assert(dispatched==3,'an early car end must wait for its own scene')
        skipped=true; finish()
        scene(20011); doc.at=wall; tick()
        assert(dispatched==3,'duplicate truck end must not skip occurrence two')
        scope=nil; tick()
        manager:call('skipEventPauseUI'); assert(dispatched==4,'solo menu must return to native behavior')
    end
    assert(not hooks[perf..'playStart'] and not hooks[movies..'requestPlayAndFinishEvent'])
    os.time,os.clock=real_time,real_clock
end
run('H');run('G');run('G',true);run('G',false,true)
print('Host native cleanup, scoped replay, late arrivals and guest menu authority passed (engine doubles)')
