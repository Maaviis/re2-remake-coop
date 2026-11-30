-- Isolated E3 diagnostic only. Copy manually into an owned test instance.
-- No load/save request, menu action, peer message or consumer admission.
local phase, requested, baseline, observer_run, quiet_key, quiet_at, previous, completed
local first_seen, last_write, last_phase, bound_config, identity, last_sample, last_tick, last_observation
phase = 'waiting_for_protected_title'
local output = {schema=1, evidence='E3', phase=phase, catalog_requests=0, game_load_requests=0}

local function read(name)
    local ok, value = pcall(json.load_file, name)
    return ok and type(value)=='table' and value or nil
end
local function title_state(title)
    -- Same read-only getter used by re2_coop_title_trace.lua. Optional detail
    -- for the title owner; it never changes admission or requests a transition.
    if not title then return {available=false} end
    local ok,value=pcall(title.call,title,'get_StateValue')
    if not ok or math.type(value)~='integer' then return {available=false} end
    local result={available=true,value=value}
    local found,fields=pcall(function()
        return sdk.find_type_definition('app.ropeway.gamemastering.TitleFlow.State'):get_fields()
    end)
    if found and (type(fields)=='table' or type(fields)=='userdata') then
        for index=1,128 do
            local indexed,field=pcall(function() return fields[index] end)
            if not indexed or field==nil then break end
            local named,name=pcall(function()
                if field:is_static() and field:get_data(nil)==value then return field:get_name() end
            end)
            if named and type(name)=='string' and #name<=96 and name:match('^[A-Za-z_][A-Za-z0-9_]*$') then
                result.name=name;break
            end
        end
    end
    return result
end
local function fresh(value, now)
    return type(value)=='table' and type(value.at)=='number' and 0<=now-value.at and now-value.at<=3
end
local function same(a,b)
    if type(a)~=type(b) then return false end
    if type(a)~='table' then return a==b end
    for k,v in pairs(a) do if not same(v,b[k]) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end
    return true
end
local function counters(value)
    local key={}
    for _,group in ipairs({value.read_calls,value.metadata.calls}) do
        assert(type(group)=='table','observer_counters_missing')
        for _,n in ipairs(group) do
            assert(math.type(n)=='integer' and n>=0,'invalid_observer_counter')
            key[#key+1]=tostring(n)
        end
    end
    assert(#value.read_calls==3 and #value.metadata.calls==10,'observer_counter_shape_changed')
    key[#key+1]=tostring(value.reads.event_sequence)
    key[#key+1]=tostring(value.metadata.event_sequence)
    key[#key+1]=tostring(value.reads.pending)
    return table.concat(key,':')
end
local function sum(values)
    local n=0;for _,v in ipairs(values) do n=n+v end;return n
end
local function qualified(value)
    if value.reads.pending~=0 or type(value.reads.retained_keys)~='number' or value.reads.retained_keys>=64 then return false end
    for _,field in ipairs({'classification_errors'}) do if value[field]~=0 then return false end end
    for _,field in ipairs({'ambiguous_pending','collisions','overflows','unmatched_completions',
        'ambiguous_completions','bookkeeping_errors'}) do if value.reads[field]~=0 then return false end end
    for _,field in ipairs({'observation_errors','bookkeeping_errors'}) do if value.metadata[field]~=0 then return false end end
    return true
end
local function retained_window(before,after)
    local delta=after.event_sequence-before.event_sequence
    if delta<0 or delta>128 then return false end
    local retained={}
    for _,event in ipairs(after.events or {}) do retained[event.sequence]=true end
    for n=before.event_sequence+1,after.event_sequence do if not retained[n] then return false end end
    return true
end
local function monotonic(before,after)
    for _,name in ipairs({'read_calls'}) do
        for i,n in ipairs(before[name]) do if after[name][i]<n then return false end end
    end
    for i,n in ipairs(before.metadata.calls) do if after.metadata.calls[i]<n then return false end end
    return after.reads.event_sequence>=before.reads.event_sequence
        and after.metadata.event_sequence>=before.metadata.event_sequence
end
local function publish(now)
    output.phase,output.at = phase,now
    if now~=last_write or phase~=last_phase then
        json.dump_file('native_catalog_read_probe.json',output)
        last_write,last_phase=now,phase
    end
end
local function tick()
    local now=os.time()
    if phase=='failed' or phase=='complete' then return end
    local config=read('native_catalog_probe_config.json')
    if not config then assert(not bound_config,'probe_config_lost');return end
    assert(config.schema==1 and type(config.id)=='string' and config.id:match('^[0-9a-f]+$')
        and #config.id==32 and math.type(config.game_pid)=='integer' and config.game_pid>0
        and math.type(config.slot)=='integer' and config.slot>=0 and config.slot<=20
        and type(config.expected_present)=='boolean'
        and (config.profile_case=='host-native-control' or config.profile_case=='guest-empty-model'
            or config.profile_case=='foreign-envelope-control')
        and config.expected_present==(config.profile_case=='host-native-control')
        and type(config.source_digest)=='string' and #config.source_digest==64
        and config.source_digest:match('^[0-9a-f]+$'),'invalid_probe_config')
    if bound_config then assert(same(bound_config,config),'probe_config_changed') end
    bound_config=bound_config or config
    output.id,output.game_pid,output.slot=config.id,config.game_pid,config.slot
    output.profile_case,output.source_digest,output.expected_present=config.profile_case,config.source_digest,config.expected_present
    first_seen=first_seen or now
    assert(now>=first_seen and now-first_seen<=90,'probe_preflight_timeout')
    if requested then assert(now>=requested and now-requested<=8,'catalog_refresh_timeout') end
    assert(reframework:get_game_name()=='re2' and sdk.get_tdb_version()==70,'unsupported_game')
    local native=read('re2_coop_native_save_guard.json')
    local launch=read('re2_coop_protected_launch.json')
    local observed=read('re2_coop_catalog_reads.json')
    local ready=fresh(native,now) and native.schema==1 and native.source=='steam_storage_guard'
        and native.active==true and native.reason=='ok' and native.interface=='014' and native.guarded_methods==10
        and native.app_id==883710 and native.build_id==11636119 and native.game_pid==config.game_pid
        and native.run_id==config.id and native.campaign_namespace==nil
        and (native.checkpoint_import==nil or native.checkpoint_import.phase=='idle')
        and fresh(launch,now) and launch.schema==1 and launch.source=='inherited_save_locks'
        and launch.active==true and launch.game_pid==config.game_pid and launch.run_id==config.id
        and launch.app_id==883710 and launch.build_id==11636119
        and math.type(launch.locked_files)=='integer' and launch.locked_files>0
        and fresh(observed,now) and observed.schema==1
        and observed.source=='steam_catalog_observer' and observed.active==true and observed.reason=='ok'
        and observed.interface=='014' and observed.app_id==883710 and observed.build_id==11636119
        and observed.game_pid==config.game_pid and observed.guard_run_id==config.id
        and observed.publication_ok==true and observed.residual_hooks_possible==false and observed.digests_enabled==false
        and type(observed.run_id)=='string' and #observed.run_id==32 and observed.run_id:match('^[0-9a-f]+$')
        and math.type(observed.sample)=='integer' and math.type(observed.tick_ms)=='integer'
        and observed.sample>0 and observed.tick_ms>=0
        and type(observed.reads)=='table' and observed.reads.available==true
        and math.type(observed.reads.event_sequence)=='integer'
        and observed.reads.event_sequence>=0 and type(observed.metadata)=='table' and observed.metadata.available==true
        and math.type(observed.metadata.event_sequence)=='integer' and observed.metadata.event_sequence>=0
    if not ready then
        output.waiting_reason='protection_or_observer_not_fresh'
        assert(not requested,'protection_or_observer_lost');quiet_at=nil;quiet_key=nil;publish(now);return
    end
    if observer_run then assert(observer_run==observed.run_id,'observer_run_changed') end
    observer_run=observed.run_id
    local key=counters(observed)
    local marker=read('native_catalog_probe_attempt.json')
    assert(marker and marker.schema==1 and marker.id==config.id and marker.game_pid==config.game_pid
        and marker.slot==config.slot and marker.source_digest==config.source_digest and marker.profile_case==config.profile_case
        and marker.expected_present==config.expected_present
        and marker.phase==(requested and 'attempted' or 'prepared'),'probe_attempt_marker_invalid')
    local manager=sdk.get_managed_singleton('app.ropeway.gamemastering.SaveDataManager')
    local flow=sdk.get_managed_singleton('app.ropeway.gamemastering.MainFlowManager')
    local gui=sdk.get_managed_singleton('app.ropeway.gui.GUIMaster')
    local players=sdk.get_managed_singleton('app.ropeway.PlayerManager')
    if not manager or not flow or not gui then
        output.waiting_reason='native_singletons_missing'
        assert(not requested,'native_context_lost');quiet_at=nil;quiet_key=nil;publish(now);return
    end
    local service=assert(sdk.find_type_definition('via.storage.saveService.SaveService'))
    local function getter(name) return assert(service:get_method(name)):call(nil) end
    local title=flow:call('get_Title')
    local state={in_title=flow:call('get_IsInTitle'),has_title=title~=nil,load_flow=flow:call('get_IsInLoadGameData'),
        busy=manager:call('get_IsBusy'),error_busy=manager:call('get_IsErrorBusy'),
        service_present=getter('hasInstance'),save_state=getter('get_SaveState'),
        standard_mount=getter('get_SaveMountPath')=='./win64_save',standard_directory=getter('get_SaveDirectoryPath')=='SAVESERVICE-LINE-0-',
        busy_load=gui:call('isBusyLoad'),busy_story=gui:call('isBusyMenuStory'),busy_scenario=gui:call('isBusyMenuScenario'),
        busy_difficulty=gui:call('isBusySelectDifficulty'),title_open=gui:call('isTitleMenuOpened'),main_busy=gui:call('isBusyMenuMain'),
        has_player=players and players:call('get_CurrentPlayer')~=nil or false,
        title_state=title_state(title)}
    output.preflight=state
    local idle=state.in_title==true and state.has_title and state.load_flow==false and state.busy==false and state.error_busy==false
        and state.service_present==true and state.save_state==1 and state.standard_mount and state.standard_directory
        and state.busy_load==false and state.busy_story==false and state.busy_scenario==false and state.busy_difficulty==false
        and (state.title_open==true or state.main_busy==true) and not state.has_player
    if not idle then output.waiting_reason='native_title_not_idle';assert(not requested,'protected_title_changed');quiet_at=nil;quiet_key=nil;publish(now);return end
    output.waiting_reason=nil
    local current_identity={manager=tostring(manager:get_address()),flow=tostring(flow:get_address()),
        gui=tostring(gui:get_address()),title=tostring(title:get_address()),players=players and tostring(players:get_address()) or false}
    if identity then assert(same(identity,current_identity),'native_context_replaced') end
    identity=current_identity
    local update=assert(service:get_method('updateSaveFileDetailTbl'))
    local pending=assert(service:get_method('get_SaveFileDetailUpdateRequest'))
    assert(update:is_static() and #update:get_param_types()==1
        and update:get_param_types()[1]:get_full_name()=='via.UserIndex'
        and update:get_return_type():get_full_name()=='System.Void'
        and pending:is_static() and #pending:get_param_types()==0
        and pending:get_return_type():get_full_name()=='System.Boolean','catalog_method_signature_changed')
    local updating=pending:call(nil)
    assert(type(updating)=='boolean','invalid_catalog_pending')
    local accessible=manager:call('get_IsEnableAccessSaveFileDetailTbl')
    output.native_catalog_pending=updating
    output.native_catalog_accessible=accessible
    output.observer_read_pending=observed.reads.pending
    output.observer_sample=observed.sample
    if requested then
        output.pending_true_observed=output.pending_true_observed or updating
        if updating or accessible~=true then previous=nil;completed=nil end
    end
    if not requested and updating then
        output.waiting_reason='native_catalog_update_pending'
        quiet_at=nil;quiet_key=nil;publish(now);return
    end
    if not requested and observed.reads.pending~=0 then
        output.waiting_reason='observer_read_requests_pending'
        quiet_at=nil;quiet_key=nil;publish(now);return
    end
    if last_sample then
        assert(observed.sample>=last_sample and observed.tick_ms>=last_tick,'observer_sample_rollback')
        assert(monotonic(last_observation,observed),'observer_counter_rollback')
        if observed.sample==last_sample or observed.tick_ms==last_tick then publish(now);return end
    end
    last_sample,last_tick,last_observation=observed.sample,observed.tick_ms,observed
    if not requested then
        if quiet_key~=key or not quiet_at then quiet_key,quiet_at=key,observed.tick_ms end
        phase='waiting_for_quiet_catalog'
        output.waiting_reason='awaiting_quiet_storage_window'
        if observed.tick_ms-quiet_at>=2000 then
            baseline,requested,identity=observed,now,current_identity
            output.before=baseline
            output.baseline_observation_qualified=qualified(observed)
            marker.phase='attempted'
            json.dump_file('native_catalog_probe_attempt.json',marker)
            assert(same(read('native_catalog_probe_attempt.json'),marker),'probe_attempt_marker_not_retained')
            output.catalog_requests=1
            output.pending_true_observed=false
            output.waiting_reason=nil
            phase='refreshing'
            update:call(nil,0)
        end
        publish(now);return
    end
    assert(now>=requested and now-requested<=8,'catalog_refresh_timeout')
    assert(monotonic(baseline,observed),'observer_counter_rollback')
    if updating or accessible~=true then
        output.pending_true_observed=output.pending_true_observed or updating
        previous=nil;publish(now);return
    end
    local snapshot={entries={},selected_present=false,scenario_count=0}
    for slot=0,20 do
        local detail=manager:call('getSaveFileDetail',1,slot)
        if detail then
            local empty=detail:call('get_EmptyData')
            assert(type(empty)=='boolean','invalid_native_detail')
            if not empty then
                assert(detail:call('get_Slot')==slot,'native_detail_slot_mismatch')
                local timestamp=detail:call('get_LastUpdateTimeStamp')
                local stamp=tostring(timestamp)
                local scenario=manager:call('getScenarioTypeFromDetailString',detail)
                assert(timestamp~=nil and stamp:match('^[0-9]+$') and #stamp<=19 and tonumber(stamp)>0
                    and math.type(scenario)=='integer' and scenario>=0 and scenario<=3,'invalid_native_detail_identity')
                local entry={slot=slot,timestamp=stamp,scenario=scenario}
                snapshot.entries[tostring(slot)]=entry
                snapshot.scenario_count=snapshot.scenario_count+1
                if slot==config.slot then snapshot.selected_present=true end
            end
        end
    end
    output.catalog=snapshot
    if previous and now>previous.at and same(previous.snapshot,snapshot) then
        assert(snapshot.selected_present==config.expected_present,'catalog_control_expectation_failed')
        completed=completed or now
        -- Let the independently published native snapshot include the completed window.
        if now>completed then
            output.after=observed
            output.distinct_catalog_samples=2
            output.in_title,output.has_player=true,false
            output.storage_calls_in_window=sum(observed.read_calls)+sum(observed.metadata.calls)
                -sum(baseline.read_calls)-sum(baseline.metadata.calls)
            output.storage_activity_observed=output.storage_calls_in_window>0
            output.observation_qualified=output.baseline_observation_qualified and qualified(observed)
                and retained_window(baseline.reads,observed.reads) and retained_window(baseline.metadata,observed.metadata)
            output.outcome=not output.storage_activity_observed and 'stable_catalog_without_storage_activity'
                or output.observation_qualified and 'catalog_checked_with_bounded_storage_observation'
                or 'catalog_checked_storage_observation_inconclusive'
            phase='complete'
        end
    else previous={at=now,snapshot=snapshot};completed=nil end
    publish(now)
end

re.on_pre_application_entry('UpdateBehavior',function()
    local ok,reason=pcall(tick)
    if not ok then
        phase='failed'
        output.reason=tostring(reason):match('([^:%s]+)$') or 'probe_failed'
        publish(os.time())
    end
end)
