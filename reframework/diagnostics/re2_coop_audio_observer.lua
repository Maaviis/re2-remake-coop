-- Developer opt-in, 60-second capture. Never triggers, redirects or suppresses audio.
-- This script is not installed by the consumer package.
if reframework:get_game_name() ~= 're2' or sdk.get_tdb_version() ~= 70 then return end
local campaign = require('re2_coop.campaign_pose_scope')
local callback_type = 'app.ropeway.WwiseContainerApp'
local request_type = 'via.wwise.RequestInfo'
local manager_type = 'via.wwise.WwiseManager'
local flow_type = 'app.ropeway.gamemastering.MainFlowManager'
local output = 're2_coop_audio_observer.json'
local run_id = tostring({})
local enabled, installed, frames, sequence = true, false, 0, 0
local binding, deadline, stream
local events, seen, order = {}, {}, {}
local discarded, read_errors = 0, 0
local metadata, reason
local name_cache, name_count = {}, 0

local function integer(value)
    return math.type(value) == 'integer' and value >= 0 and value <= 0xffffffff
end
local function resolve_name(member, id, allow_native)
    if id==0 then return end
    local key=tostring(member)..':'..id
    local cached=name_cache[key]
    if cached~=nil then return cached or nil end
    if not allow_native then return end
    local ok,name=pcall(member.call,member,nil,id)
    local result=ok and type(name)=='string' and #name>0 and #name<=256 and name or false
    if name_count>=256 then name_cache,name_count={},0 end
    name_cache[key],name_count=result,name_count+1
    return result or nil
end
local function clone(value)
    if type(value) ~= 'table' then return value end
    local result = {}; for key,item in pairs(value) do result[key] = clone(item) end
    return result
end
local function publish(available, why)
    local document = {schema=1, source='re2', tdb=70, scope='native_local_player_audio_callbacks',
        run_id=run_id, observed_at=os.time(), available=available, reason=why,
        role=stream and stream.role, session_id=stream and stream.session_id,
        attempt_id=stream and stream.attempt_id, sequence=sequence,
        discarded=discarded, read_errors=read_errors, events=clone(events)}
    -- Resolve names outside the native callback. An empty name remains unknown.
    if metadata then
        for _,event in ipairs(document.events) do
            event.trigger_name=resolve_name(metadata.trigger_name,event.trigger_id,available)
            event.event_name=resolve_name(metadata.event_name,event.event_id,available)
        end
    end
    pcall(json.dump_file, output, document)
end
local function method(owner, name, result, static, params)
    local definition = assert(sdk.find_type_definition(owner), 'missing_audio_type')
    local member = assert(definition:get_method(name), 'missing_audio_method:' .. name)
    assert(member:is_static()==static and member:get_return_type():get_full_name()==result,
        'unsupported_audio_method:' .. name)
    local types = member:get_param_types()
    assert(#types==#params, 'unsupported_audio_parameters:' .. name)
    for index,kind in ipairs(params) do assert(types[index]:get_full_name()==kind, 'unsupported_audio_parameter:' .. name) end
    return member
end
local ok,value = pcall(function()
    local definitions = {
        triggered=method(callback_type,'triggered','System.Void',false,
            {'via.GameObject',request_type,'System.String','System.UInt32'}),
        triggeredPosition=method(callback_type,'triggeredPosition','System.Void',false,
            {'via.GameObject',request_type,'System.UInt32'}),
        trigger_name=method(manager_type,'getTriggerIdName','System.String',true,{'System.UInt32'}),
        event_name=method(manager_type,'getEventIdName','System.String',true,{'System.UInt32'}),
    }
    method(flow_type,'get_IsInGameNotPause','System.Boolean',false,{})
    for _,name in ipairs({'get_TriggerId','get_EventId','get_Triggered','get_IsPositioned'}) do
        method(request_type,name,(name=='get_TriggerId' or name=='get_EventId') and 'System.UInt32' or 'System.Boolean',false,{})
    end
    return definitions
end)
if not ok then
    reason='unsupported_interfaces'; publish(false,reason)
    pcall(log.info,'RE2_COOP_AUDIO_OBSERVER unavailable: ' .. tostring(value))
    return
end
metadata=value

local function install()
    for _,name in ipairs({'triggered','triggeredPosition'}) do
        sdk.hook(metadata[name],function(args)
            local scope = binding
            local at = os.time()
            if not enabled or not scope or at < scope.at or at-scope.at > 1 or at >= deadline then
                return sdk.PreHookResult.CALL_ORIGINAL
            end
            local captured,event = pcall(function()
                local source = sdk.to_managed_object(args[3])
                if not source or source:get_address() ~= scope.player then return end
                local request = assert(sdk.to_managed_object(args[4]), 'missing_audio_request')
                local request_id = sdk.to_int64(args[name=='triggered' and 6 or 5]) & 0xffffffff
                local trigger_id, event_id = request:call('get_TriggerId'), request:call('get_EventId')
                local positioned, triggered = request:call('get_IsPositioned'), request:call('get_Triggered')
                assert(integer(request_id) and integer(trigger_id) and integer(event_id)
                    and type(positioned)=='boolean' and type(triggered)=='boolean', 'invalid_audio_request')
                return {at=at, request_id=request_id, trigger_id=trigger_id, event_id=event_id,
                    callback=name, positioned=positioned, triggered=triggered, source='local_player',
                    position={x=scope.position.x,y=scope.position.y,z=scope.position.z},
                    position_source='sampled_local_player', position_observed_at=scope.at}
            end)
            if not captured then read_errors=read_errors+1
            elseif event then
                local previous = seen[event.request_id]
                if not previous or previous.trigger_id~=event.trigger_id or previous.event_id~=event.event_id
                    or at < previous.at or at-previous.at > 2 then
                    sequence=sequence+1; event.sequence=sequence
                    seen[event.request_id]=event; order[#order+1]=event; events[#events+1]=event
                    if #events>128 then table.remove(events,1); discarded=discarded+1 end
                    if #order>256 then
                        local expired=table.remove(order,1)
                        if seen[expired.request_id]==expired then seen[expired.request_id]=nil end
                    end
                end
            end
            return sdk.PreHookResult.CALL_ORIGINAL
        end,function(retval) return retval end)
    end
    installed=true
end

local function update()
    local at = os.time()
    if deadline and at >= deadline then enabled=false; binding=nil; publish(false,'capture_complete'); return end
    local flow = sdk.get_managed_singleton(flow_type)
    local manager = sdk.get_managed_singleton(sdk.game_namespace('PlayerManager'))
    local player = manager and manager:call('get_CurrentPlayer')
    if not flow or flow:call('get_IsInGameNotPause')~=true or not player then
        binding=nil; publish(false,'gameplay_not_ready'); return
    end
    local address=player:get_address()
    local transform=player:call('get_Transform')
    local p=transform and transform:get_position()
    if not address or address==0 or not p then binding=nil;publish(false,'player_position_unavailable');return end
    for _,number in ipairs({p.x,p.y,p.z}) do
        if type(number)~='number' or not (number > -math.huge and number < math.huge) then
            binding=nil;publish(false,'player_position_unavailable');return
        end
    end
    local scope=campaign.read_release()
    local role=scope and scope.role or 'solo'
    local key=tostring(address)..':'..role..':'..tostring(scope and scope.session_id)..':'..tostring(scope and scope.attempt_id)
    if not stream or stream.key~=key then
        stream={key=key,role=role,session_id=scope and scope.session_id,attempt_id=scope and scope.attempt_id}
        events,seen,order={},{},{}
        discarded,read_errors=0,0
    end
    binding={player=address,at=at,position={x=p.x,y=p.y,z=p.z}}
    deadline=deadline or at+60
    if not installed then install() end
    publish(true,'capturing')
end
re.on_pre_application_entry('UpdateBehavior',function()
    if not enabled then return end
    frames=frames+1
    if frames%6~=0 then return end
    local worked,err=pcall(update)
    if not worked then
        enabled=false;binding=nil;publish(false,'capture_failed')
        pcall(log.info,'RE2_COOP_AUDIO_OBSERVER failed: ' .. tostring(err))
    end
end)
re.on_script_reset(function() enabled=false;binding=nil;publish(false,'script_reset') end)
