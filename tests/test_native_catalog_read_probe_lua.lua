-- E2 only: no native game is started by these fixtures.
local function copy(t)
    if type(t)~='table' then return t end
    local out={};for k,v in pairs(t) do out[k]=copy(v) end;return out
end
local function fixture(present)
    local f={now=100,requests=0,present=present,pending=false,activity=true,addresses={manager=1,flow=2,gui=3,title=4,players=5}}
    local id=string.rep('a',32)
    local config={schema=1,id=id,game_pid=42,slot=0,expected_present=present,
        profile_case=present and 'host-native-control' or 'guest-empty-model',source_digest=string.rep('d',64)}
    local native={schema=1,source='steam_storage_guard',active=true,reason='ok',interface='014',guarded_methods=10,
        app_id=883710,build_id=11636119,game_pid=42,run_id=id,at=100}
    local launch={schema=1,source='inherited_save_locks',active=true,app_id=883710,build_id=11636119,
        game_pid=42,run_id=id,locked_files=4,at=100}
    local observer={schema=1,source='steam_catalog_observer',active=true,reason='ok',interface='014',
        app_id=883710,build_id=11636119,game_pid=42,run_id=string.rep('b',32),guard_run_id=id,at=100,
        publication_ok=true,residual_hooks_possible=false,digests_enabled=false,sample=0,tick_ms=0,
        read_calls={0,0,0},classification_errors=0,
        reads={available=true,event_sequence=0,pending=0,retained_keys=0,ambiguous_pending=0,collisions=0,
            overflows=0,unmatched_completions=0,ambiguous_completions=0,bookkeeping_errors=0,events={}},
        metadata={available=true,event_sequence=0,observation_errors=0,bookkeeping_errors=0,
            calls={0,0,0,0,0,0,0,0,0,0},events={}}}
    f.files={native_catalog_probe_config=config,re2_coop_native_save_guard=native,re2_coop_protected_launch=launch,
        re2_coop_catalog_reads=observer,native_catalog_probe_attempt={schema=1,id=id,game_pid=42,slot=0,
            source_digest=config.source_digest,profile_case=config.profile_case,expected_present=present,phase='prepared'}}
    f.native,f.launch,f.observer,f.config=native,launch,observer,config
    local function object(name,call)
        return {call=call,get_address=function() return f.addresses[name] end}
    end
    local detail=object('detail',function(_,method)
        local values={get_EmptyData=false,get_Slot=0,get_LastUpdateTimeStamp=f.bad_stamp and 'nil' or '639301214020000000'}
        assert(values[method]~=nil,'forbidden_detail_call');return values[method]
    end)
    local manager=object('manager',function(_,method,mode,slot)
        if method=='get_IsBusy' or method=='get_IsErrorBusy' then return false end
        if method=='get_IsEnableAccessSaveFileDetailTbl' then return f.accessible~=false end
        if method=='getSaveFileDetail' then assert(mode==1 and slot>=0 and slot<=20);return f.present and slot==0 and detail or nil end
        if method=='getScenarioTypeFromDetailString' then assert(mode==detail);return 0 end
        error('forbidden_native_call_'..method)
    end)
    local title=object('title',function(_,method)
        assert(method=='get_StateValue','forbidden_title_mutation')
        if f.title_state_error then error('fixture_getter_unavailable') end
        return f.title_state or 7
    end)
    local flow=object('flow',function(_,method)
        if method=='get_IsInTitle' then return not f.outside_title end
        if method=='get_IsInLoadGameData' then return false end
        if method=='get_Title' then return title end
        error('forbidden_flow_call_'..method)
    end)
    local gui=object('gui',function(_,method)
        if method=='isTitleMenuOpened' then return f.title_open~=false end
        assert(({isBusyLoad=true,isBusyMenuStory=true,isBusyMenuMain=true,isBusyMenuScenario=true,isBusySelectDifficulty=true})[method],
            'forbidden_gui_call_'..method)
        return false
    end)
    local players=object('players',function(_,method) assert(method=='get_CurrentPlayer');return nil end)
    local methods={}
    for _,name in ipairs({'updateSaveFileDetailTbl','get_SaveFileDetailUpdateRequest','hasInstance',
        'get_SaveState','get_SaveMountPath','get_SaveDirectoryPath'}) do
        methods[name]={is_static=function() return true end,
            get_param_types=function() return name=='updateSaveFileDetailTbl' and {{get_full_name=function() return 'via.UserIndex' end}} or {} end,
            get_return_type=function() return {get_full_name=function() return name=='updateSaveFileDetailTbl' and 'System.Void' or 'System.Boolean' end} end,
            call=function(_,self,index)
                assert(self==nil)
                if name=='updateSaveFileDetailTbl' then
                    assert(index==0 and f.files.native_catalog_probe_attempt.phase=='attempted','marker_not_retained_before_request')
                    f.requests=f.requests+1;return
                end
                if name=='get_SaveFileDetailUpdateRequest' then return f.pending end
                if name=='hasInstance' then return true end
                if name=='get_SaveState' then return 1 end
                if name=='get_SaveMountPath' then return f.mount or './win64_save' end
                if name=='get_SaveDirectoryPath' then return 'SAVESERVICE-LINE-0-' end
            end}
    end
    f.environment=setmetatable({os={time=function() return f.now end},reframework={get_game_name=function() return 're2' end},
        json={load_file=function(name) return copy(f.files[name:gsub('%.json$','')]) end,
            dump_file=function(name,value) f.files[name:gsub('%.json$','')]=copy(value) end},
        re={on_pre_application_entry=function(name,fn) assert(name=='UpdateBehavior');f.callback=fn end},
        sdk={get_tdb_version=function() return 70 end,
            get_managed_singleton=function(name)
                return ({['app.ropeway.gamemastering.SaveDataManager']=manager,['app.ropeway.gamemastering.MainFlowManager']=flow,
                    ['app.ropeway.gui.GUIMaster']=gui,['app.ropeway.PlayerManager']=players})[name]
            end,
            find_type_definition=function(name)
                if name=='app.ropeway.gamemastering.TitleFlow.State' then
                    return {get_fields=function() if f.fields_userdata then return f.fields_userdata end;return {{is_static=function() return true end,
                        get_data=function(_,object) assert(object==nil);return 7 end,
                        get_name=function() return f.enum_name or 'FIXTURE_WAIT' end}} end}
                end
                assert(name=='via.storage.saveService.SaveService')
                return {get_method=function(_,method) return methods[method] end}
            end}}, {__index=_G})
    function f:reload()
        assert(loadfile('tests/re2_coop_catalog_read_probe.lua','t',self.environment))()
    end
    function f:step(now,freeze,tick)
        self.now=now;self.native.at=now;self.launch.at=now;self.observer.at=now
        if not freeze then self.observer.sample=self.observer.sample+1;self.observer.tick_ms=tick or now*1000 end
        if self.activity and self.requests>0 and not self.activity_done then
            self.activity_done=true;self.observer.read_calls[1]=self.observer.read_calls[1]+1
            self.observer.metadata.calls[1]=self.observer.metadata.calls[1]+1
            self.observer.metadata.event_sequence=1
            self.observer.metadata.events={{sequence=1,method='FileExists',target='data000'}}
        end
        self.callback()
        return self.files.native_catalog_read_probe
    end
    function f:request() self:step(100);self:step(102);assert(self.requests==1) end
    function f:finish() self:step(103);self:step(104);return self:step(105) end
    f:reload();return f
end

do
    local f=fixture(true);f.title_open=false
    local result=f:step(100)
    assert(result.waiting_reason=='native_title_not_idle' and f.requests==0)
    assert(result.preflight.title_state.available and result.preflight.title_state.value==7
        and result.preflight.title_state.name=='FIXTURE_WAIT','closed title state is not observed')
    result=f:step(191)
    assert(result.phase=='failed' and result.reason=='probe_preflight_timeout' and f.requests==0,
        'closed title diagnostic bypassed existing timeout')
end
do
    local f=fixture(true);f.title_state_error=true;f:request();local result=f:finish()
    assert(result.phase=='complete' and result.preflight.title_state.available==false and f.requests==1,
        'optional title getter failure changed catalog admission')
end
do
    local f=fixture(true);f.enum_name=string.rep('x',1000);f:step(100)
    assert(f.files.native_catalog_read_probe.preflight.title_state.name==nil,'unbounded enum name exported')
end
do
    -- Sol returns an unwrapped C++ vector as iterable userdata. A temporary
    -- handle supplies that Lua shape without loading any native SDK or game.
    local f=fixture(true);local handle=assert(io.tmpfile());local previous=getmetatable(handle)
    local fields={{is_static=function() return true end,get_data=function() return 7 end,
        get_name=function() return 'FIXTURE_USERDATA' end}}
    debug.setmetatable(handle,{__index=function(_,index) return fields[index] end})
    f.fields_userdata=handle
    local ok,reason=pcall(function()
        local result=f:step(100)
        assert(result.preflight.title_state.name=='FIXTURE_USERDATA','native vector shape was ignored')
        assert(f.requests==0,'optional enum observation issued a catalog request')
    end)
    debug.setmetatable(handle,previous);handle:close();assert(ok,reason)
end
for _,present in ipairs({true,false}) do
    local f=fixture(present);f:request();local result=f:finish()
    assert(result.phase=='complete' and result.catalog.selected_present==present and f.requests==1)
    assert(result.outcome=='catalog_checked_with_bounded_storage_observation' and result.observation_qualified)
    assert(result.game_load_requests==0 and result.source_digest==f.config.source_digest)
    local finished_at=result.at;f:step(110);assert(f.files.native_catalog_read_probe.at==finished_at,'terminal receipt renewed without checks')
end
do
    local f=fixture(true);f.pending=true
    local result=f:step(100)
    assert(f.requests==0 and result.native_catalog_pending==true and result.native_catalog_accessible==true
        and result.waiting_reason=='native_catalog_update_pending','native pending gate is not diagnosed')
end
do
    local f=fixture(true);f.observer.reads.pending=24
    local result=f:step(100)
    assert(f.requests==0 and result.native_catalog_pending==false and result.observer_read_pending==24
        and result.waiting_reason=='observer_read_requests_pending','observer pending gate is not diagnosed')
    result=f:step(101,true)
    assert(result.waiting_reason=='observer_read_requests_pending' and f.requests==0,'duplicate sample concealed pending gate')
    f.observer.reads.pending=0;f:step(102);f:step(104);assert(f.requests==1,'cleared pending gate lost quiet interval')
end
do
    local f=fixture(true);f:step(100)
    f.observer.read_calls[1]=1;f:step(102);assert(f.requests==0,'sync reads did not reset quiet interval')
    f:step(104);assert(f.requests==1)
end
do
    local f=fixture(true);f:step(100,false,100000);f:step(102,false,100100)
    assert(f.requests==0,'wall-clock jump fabricated two quiet seconds')
    f:step(103,false,102000);assert(f.requests==1)
end
for _,field in ipairs({'re2_coop_protected_launch','re2_coop_native_save_guard','re2_coop_catalog_reads'}) do
    local f=fixture(true);f.files[field]=nil;f:step(100);f:step(103);assert(f.requests==0,'missing protection reached request')
end
do
    local f=fixture(true);f.native.campaign_namespace=string.rep('c',32);f:step(100);f:step(103)
    assert(f.requests==0,'writable campaign mount accepted')
end
for _,change in ipairs({
    function(f) f.config.slot=1 end,
    function(f) f.files.native_catalog_probe_config=nil end,
    function(f) f.files.native_catalog_probe_attempt=nil end,
    function(f) f.addresses.manager=99 end,
    function(f) f.mount='./coop-save-foreign' end,
    function(f) f.observer.guard_run_id=string.rep('c',32) end}) do
    local f=fixture(true);f:request();change(f);local result=f:step(103,true)
    assert(result.phase=='failed' and f.requests==1,'scope loss passed through frozen observation')
end
do
    local f=fixture(true);f:request();f:finish();f:reload();local result=f:step(106)
    assert(result.phase=='failed' and f.requests==1,'Lua reload repeated native request')
end
do
    local f=fixture(true);f.activity=false;f:request();local result=f:finish()
    assert(result.phase=='complete' and result.outcome=='stable_catalog_without_storage_activity'
        and not result.storage_activity_observed,'unchanged catalog fabricated native IO')
end
do
    local f=fixture(true);f:request();f.pending=true;f:step(103);local result=f:step(111)
    assert(result.phase=='failed' and f.requests==1,'pending catalog did not expire')
end
for _,field in ipairs({'pending','accessible'}) do
    local f=fixture(true);f:request();f:step(103)
    f[field]=field=='pending';f:step(104,true)
    f[field]=field=='accessible';f:step(105)
    assert(f:step(106).phase~='complete','duplicate sample bridged a transient catalog transition')
    assert(f:step(107).phase=='complete' and f.requests==1)
end
do
    local f=fixture(true);f:request();f.bad_stamp=true
    assert(f:step(103).phase=='failed','invalid timestamp accepted')
end
do
    local f=fixture(true);f:request();f:step(103);f.observer.read_calls[1]=0
    assert(f:step(104).phase=='failed','decreasing counters accepted')
end
do
    local f=fixture(true);f:request();f.observer.classification_errors=1;local result=f:finish()
    assert(result.phase=='complete' and result.outcome=='catalog_checked_storage_observation_inconclusive'
        and not result.observation_qualified,'trace errors concealed')
end
print('Catalog probe E2: one marked refresh, native/context/lock gates, immutable scope, real quiet time, reload and qualified observation passed')
