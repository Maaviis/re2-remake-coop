local script='reframework/diagnostics/re2_coop_audio_observer.lua'
local function fixture(bad_metadata)
    local f={now=100,updates=0,hooks={},writes=0,position={x=1,y=2,z=3},calls=0}
    local signatures={
        triggered={'System.Void',false,{'via.GameObject','via.wwise.RequestInfo','System.String','System.UInt32'}},
        triggeredPosition={'System.Void',false,{'via.GameObject','via.wwise.RequestInfo','System.UInt32'}},
        get_TriggerId={'System.UInt32',false,{}},get_EventId={'System.UInt32',false,{}},
        get_Triggered={'System.Boolean',false,{}},get_IsPositioned={'System.Boolean',false,{}},
        getTriggerIdName={'System.String',true,{'System.UInt32'}},
        getEventIdName={'System.String',true,{'System.UInt32'}},
        get_IsInGameNotPause={'System.Boolean',false,{}},
    }
    local function kind(name) return {get_full_name=function() return name end} end
    local function method(name)
        local spec=assert(signatures[name],name)
        return {name=name,is_static=function() return spec[2] end,
            get_return_type=function() return kind(bad_metadata and name=='get_EventId' and 'System.Int32' or spec[1]) end,
            get_param_types=function() local p={};for i,n in ipairs(spec[3]) do p[i]=kind(n) end;return p end,
            call=function(_,receiver,id)
                assert(receiver==nil and (name=='getTriggerIdName' or name=='getEventIdName'))
                assert(not f.in_hook,'native name resolution reentered the audio callback')
                return name..':'..id
            end}
    end
    local transform={get_position=function() return f.position end}
    local player={get_address=function() return f.player_address or 10 end,
        call=function(_,name) assert(name=='get_Transform');return transform end}
    f.player=player
    local scope={role='H',session_id='session',attempt_id='attempt'}
    local env=setmetatable({os={time=function() return f.now end},
        reframework={get_game_name=function() return 're2' end},
        re={on_pre_application_entry=function(_,fn) f.update=fn end,on_script_reset=function(fn) f.reset=fn end},
        sdk={get_tdb_version=function() return 70 end,
            find_type_definition=function() return {get_method=function(_,name) return method(name) end} end,
            get_managed_singleton=function(name)
                if name=='PlayerManager' then return {call=function() return not f.no_player and player or nil end} end
                assert(name=='app.ropeway.gamemastering.MainFlowManager')
                return {call=function(_,name) assert(name=='get_IsInGameNotPause');return not f.paused end}
            end, game_namespace=function(n) return n end,
            to_managed_object=function(v) return v end,to_int64=function(v) return v end,
            hook=function(m,pre,post) assert(not f.paused);f.hooks[m.name]={pre=pre,post=post} end,
            PreHookResult={CALL_ORIGINAL=1}},
        require=function(name) assert(name=='re2_coop.campaign_pose_scope');return {read_release=function()
            if not f.solo then return scope end
        end} end,
        json={dump_file=function(path,value)
            assert(path=='re2_coop_audio_observer.json' and not f.in_hook)
            f.output=value;f.writes=f.writes+1
        end},log={info=function() end}}, {__index=_G})
    assert(loadfile(script,'t',env),'the optional native audio observer is missing')()
    function f.tick() for _=1,6 do if f.update then f.update() end end end
    function f.emit(callback,request_id,event_id,source)
        local hook=assert(f.hooks[callback])
        local info={call=function(_,name)
            f.calls=f.calls+1
            if f.fail_read then error('request disappeared') end
            local triggered=true
            if f.unconfirmed then triggered=false end
            return ({get_TriggerId=71,get_EventId=event_id or 81,get_Triggered=triggered,get_IsPositioned=callback=='triggeredPosition'})[name]
        end}
        local args={nil,{},source or player,info}
        if callback=='triggered' then args[5],args[6]='foot',request_id else args[5]=request_id end
        f.in_hook=true
        assert(hook.pre(args)==1,'the native audio request was suppressed')
        assert(hook.post(123)==123,'the native audio result changed')
        f.in_hook=false
    end
    return f
end

do
    local f=fixture()
    assert(next(f.hooks)==nil and f.writes==0,'loading the opt-in probe patched the title screen')
    f.paused=true;f.tick();assert(next(f.hooks)==nil)
    f.paused=false;f.tick();assert(f.hooks.triggered and f.hooks.triggeredPosition)
    local calls=f.calls
    f.emit('triggered',1,81,{get_address=function() return 99 end})
    assert(f.calls==calls,'a foreign emitter was inspected')
    f.emit('triggered',1);f.emit('triggeredPosition',1)
    f.tick()
    local state=f.output
    assert(state.available and state.role=='H' and #state.events==1,'one request was counted twice')
    local event=state.events[1]
    assert(event.request_id==1 and event.trigger_id==71 and event.event_id==81 and event.position.x==1)
    assert(event.trigger_name=='getTriggerIdName:71' and event.event_name=='getEventIdName:81')
    assert(event.position_source=='sampled_local_player' and event.position_observed_at==100)
    f.position.x=9;f.emit('triggered',2);f.tick()
    assert(event.position.x==1,'native source values were retained by reference')
    f.unconfirmed=true;f.emit('triggered',3,0);f.unconfirmed=false;f.tick()
    local unresolved=f.output.events[3]
    assert(unresolved and unresolved.triggered==false and unresolved.event_id==0,
        'an unresolved native event was silently dropped or reported as successful playback')
    f.now=103;f.emit('triggered',1);f.tick()
    assert(#f.output.events==3,'an expired ownership sample admitted an event')
    f.emit('triggered',1);f.tick();assert(#f.output.events==4,'a legitimately reused request id was lost')
    f.no_player=true;f.tick();calls=f.calls;f.emit('triggered',5)
    assert(f.calls==calls and not f.output.available,'lost player retained the capture scope')
    f.no_player=false;f.player_address=20;f.solo=true;f.tick();f.emit('triggered',6);f.tick()
    assert(f.output.role=='solo' and #f.output.events==1,'new player inherited the previous event stream')
    f.reset();calls=f.calls;f.emit('triggered',7);f.tick()
    assert(f.calls==calls and not f.output.available and f.output.reason=='script_reset')
end
do
    local f=fixture()
    f.tick()
    for i=1,140 do f.emit('triggeredPosition',i) end
    f.tick();assert(#f.output.events==128 and f.output.discarded==12 and f.output.events[1].request_id==13)
    f.fail_read=true;f.emit('triggered',141);f.fail_read=false;f.tick()
    assert(f.output.read_errors==1 and #f.output.events==128)
    f.now=161;f.tick();local calls=f.calls;f.emit('triggered',142)
    assert(not f.output.available and f.output.reason=='capture_complete' and f.calls==calls,
        'the bounded opt-in capture continued indefinitely')
end
do
    local f=fixture(true)
    assert(next(f.hooks)==nil and f.output.reason=='unsupported_interfaces','unexpected native metadata installed hooks')
end
print('Optional native audio capture: exact source, request dedup, role, copied position, bounded history and reset passed')
