-- Opt-in follow for the two TDB70 camera timelines observed in the Leon intro.
-- Observation hooks always run the original method. Only the existing menu filter can consume input.
local M = {}
local root = 'app.ropeway.'
local manager_type = root .. 'gamemastering.TimelineEventManager'
local performance_type = root .. 'timeline.TimelinePerformance'
local local_file, peer_file = 're2_coop_host_skip_local.json', 're2_coop_host_skip_peer.json'

local function read(path)
    local ok, bytes = pcall(fs.read, path)
    if not ok or type(bytes) ~= 'string' or #bytes == 0 or #bytes > 16384 then return nil end
    local parsed, value = pcall(json.load_string, bytes)
    if parsed and type(value) == 'table' then return value end
end

local function constant(type_name, name)
    local field = assert(sdk.find_type_definition(type_name):get_field(name), name)
    assert(field:is_static(), name)
    return assert(field:get_data(nil), name)
end

function M.install(campaign)
    local finish = constant(root .. 'timeline.UpdateState', 'Finish')
    local play = constant(root .. 'timeline.UpdateState', 'Play')
    local setup = constant(root .. 'timeline.UpdateState', 'Setup')
    local skipped = constant(root .. 'timeline.PerformanceInfo.EventState', 'SKIP')
    local wait = constant(manager_type .. '.CameraEventPauseState', 'Wait')
    local receipt_due = require('re2_coop.sample_clock').new(.1)
    local self, counts, ends = {}, {}, {}
    local scope, stage, scene, disabled, dirty, command, first_read, armed, may_apply

    local function matches(doc)
        return scope and doc and doc.schema == 1 and doc.attempt_id == scope.attempt_id
            and doc.game_pid == scope.game_pid and doc.session_id == scope.session_id and doc.stage == stage
    end

    local function bind(may_adopt)
        local current, request
        if campaign.local_scene_start then current, request, may_apply = campaign.local_scene_start() end
        if not current then return false end
        if scope ~= current or stage ~= request then
            if not may_adopt then return false end
            -- The loader owns one immutable prepared scope throughout this local start.
            scope, stage, scene, counts, ends, command, first_read = current, request, nil, {}, {}, nil, true
            -- A script reload mid-attempt cannot reconstruct missed occurrence boundaries.
            disabled, dirty = matches(read(local_file)), true
        end
        return not disabled
    end

    local function publish()
        if not dirty then return end
        local ok, result = pcall(json.dump_file, local_file, {schema=1, game_pid=scope.game_pid,
            session_id=scope.session_id, attempt_id=scope.attempt_id, stage=stage, events=ends})
        if ok and result ~= false then dirty=false end
    end

    local function active_content(manager, event, address)
        local contents=manager:call('get_ActivateContentsList')
        local count=contents and contents:get_size() or 0
        if count > 64 then return end
        for i=0,count-1 do
            local content=contents:get_element(i)
            if content and content:call('get_EventID') == event then
                local performance=content:call('get_Performance')
                local info=performance and performance:call('get_CurrentEventInfo')
                if info and info:get_address() == address and info:call('get_ID') == event then
                    return content,performance
                end
            end
        end
    end

    local function observe(manager)
        if not manager then return end
        local playing = manager:call('get_CameraEventPlay') == true
        local info = manager:get_field('_ActiveCameraEventInfo')
        if not info or info:call('get_IsCameraEvent') ~= true then return end
        local event = info:call('get_ID')
        if event ~= 20011 and event ~= 10001 then return end
        local address = info:get_address()
        if scene and not scene.ended and scene.info == address and scene.event == event then
            if playing or scene.attempt_at then return scene,info end
            return
        end
        if not playing then return end
        -- IDs and managed instances can be reused. A retained manager flag or
        -- Finish state cannot create the next occurrence.
        local _,performance = active_content(manager,event,address)
        if not performance or performance:call('get_State') ~= play then return end
        counts[event] = (counts[event] or 0) + 1
        scene = {event=event, occurrence=counts[event], info=address, owner=performance:get_address()}
        return scene, info
    end

    local menu_calls = {}

    local function confirm_host_end(current)
        if current.host_accepted and current.ended_skipped and not current.reported and #ends < 128 then
            ends[#ends+1]={event=current.event,occurrence=current.occurrence}
            current.reported,dirty=true,true
            log.info('RE2_COOP_CUTSCENE host native end '..current.event..'/'..current.occurrence)
        end
    end

    self.begin_host_menu = function(manager)
        if not bind() or scope.role ~= 'H' then return end
        if not manager or not scene or scene.ended or scene.native_skipped or manager:get_field('_SkipEvent') ~= false then return end
        -- The confirmed menu may run after the engine lowered its playback flag.
        local info=manager:get_field('_ActiveCameraEventInfo')
        if info and info:get_address() == scene.info and info:call('get_ID') == scene.event and info:call('get_Skiped') == false
            and info:call('get_State') ~= skipped then
            local id=thread.get_id()
            local call={id=id,previous=menu_calls[id],scene=scene,manager=manager}
            menu_calls[id]=call
            return call
        end
    end

    self.end_host_menu = function(call)
        menu_calls[call.id]=call.previous
        if not bind() or call.scene ~= scene then return end
        local info=call.manager:get_field('_ActiveCameraEventInfo')
        if call.accepted or (info and info:get_address() == scene.info and info:call('get_ID') == scene.event
            and call.manager:get_field('_SkipEvent') == true) then
            scene.host_accepted=true
            confirm_host_end(scene)
        end
    end

    local function inspect(performance)
        if not bind() or not scene or scene.ended or performance:get_address() ~= scene.owner then return end
        local info = performance:call('get_CurrentEventInfo')
        if not info or info:get_address() ~= scene.info or info:call('get_ID') ~= scene.event then return end
        return info
    end

    local function hook(name, before, after)
        local method = assert(sdk.find_type_definition(performance_type):get_method(name), name)
        assert(not method:is_static() and #method:get_param_types() == 0
            and method:get_return_type():get_full_name() == 'System.Void', name)
        sdk.hook(method, function(args)
            if armed then
                local ok, err = pcall(before, sdk.to_managed_object(args[2]), thread.get_hook_storage())
                if not ok then log.warn('RE2_COOP_CUTSCENE observe '..name..' '..tostring(err)) end
            end
            return sdk.PreHookResult.CALL_ORIGINAL
        end, function(value)
            if armed then
                local ok, err = pcall(after, thread.get_hook_storage())
                if not ok then log.warn('RE2_COOP_CUTSCENE observe '..name..' '..tostring(err)) end
            end
            return value
        end)
    end

    hook('skip', function(performance, storage)
        local info=inspect(performance)
        if info and info:call('get_State') ~= skipped then storage.info,storage.scene=info,scene end
    end, function(storage)
        if storage.info and storage.scene == scene and storage.info:call('get_State') == skipped then
            scene.native_skipped=true
            local menu=menu_calls[thread.get_id()]
            if menu and menu.scene == scene then menu.accepted=true end
        end
    end)

    for _, name in ipairs({'updateCleanup','resetProcess','cancelProcess'}) do
        hook(name, function(performance, storage)
            local info=inspect(performance)
            if not info then return end
            storage.scene, storage.performance = scene, performance
            storage.accepted = scene.native_skipped or info:call('get_Skiped') == true
        end, function(storage)
            if not storage.performance or not bind() or storage.scene ~= scene or scene.ended then return end
            local phase=storage.performance:call('get_State')
            if phase ~= finish and (name ~= 'resetProcess' or phase ~= setup) then return end
            scene.ended = true
            if storage.accepted and scope.role == 'H' then
                scene.ended_skipped=true
                confirm_host_end(scene)
            elseif scope.role == 'G' and scene.attempt_at then
                log.info('RE2_COOP_CUTSCENE guest cleanup '..scene.event..'/'..scene.occurrence..
                    ' native_skipped='..tostring(storage.accepted == true))
            end
        end)
    end

    local function authorized(current)
        local now=os.time()
        if receipt_due() or first_read then
            command, first_read=read(peer_file),false
        end
        if not matches(command) or type(command.at) ~= 'number' or now < command.at or now-command.at > 2
            or type(command.events) ~= 'table' or #command.events > 128 then return false end
        for _,end_event in ipairs(command.events) do
            if end_event.event == current.event and end_event.occurrence == current.occurrence then return true end
        end
        return false
    end

    local function follow(manager,current,info)
        if not authorized(current) or info:call('get_Skiped') == true or current.native_skipped then return end
        local queued=manager:get_field('_SkipEvent')
        if not current.requested then
            if not (current.attempt_at and queued == true) then
                if queued ~= false or current.attempt_at == command.at or manager:call('get_CameraEventPlay') ~= true
                    or manager:call('get_CameraEventEnableSkip') ~= true then return end
                local _,performance=active_content(manager,current.event,current.info)
                if not performance or performance:get_address() ~= current.owner or performance:call('get_State') ~= play then return end
                current.attempt_at=command.at
                self.dispatching,self.thread=manager:get_address(),thread.get_id()
                local ok,err=pcall(manager.call,manager,'skipEventPauseUI')
                self.dispatching,self.thread=nil,nil
                if not ok then log.warn('RE2_COOP_CUTSCENE guest menu dispatch: '..tostring(err)) end
                if scene ~= current or current.ended then return end
                if manager:get_field('_SkipEvent') ~= true and not current.native_skipped
                    and info:call('get_Skiped') ~= true then return end
            end
            current.requested=true
            log.info('RE2_COOP_CUTSCENE guest native request '..current.event..'/'..current.occurrence)
            return
        end
        -- Historic E3 on EV011: native audio completed but the manager still had
        -- the skip queued on this paused content. Resume only that native operation.
        if current.finished_request or manager:get_field('_SkipEvent') ~= true
            or manager:get_field('_CurrentPauseState') ~= wait or manager:get_field('_ExecPause') ~= false
            or manager:get_field('_PauseEvent') ~= true or manager:get_field('_WwiseRequestExecEnd') ~= true then return end
        local content,performance=active_content(manager,current.event,current.info)
        if content and performance:get_address() == current.owner and content:call('get_IsPause') == true and scene == current then
            current.finished_request=true
            content:call('skip')
        end
    end

    re.on_pre_application_entry('UpdateBehavior',function()
        if not armed then return end
        local ok,err=pcall(function()
            if not bind(true) then return end
            publish()
            local manager=sdk.get_managed_singleton(manager_type)
            local current,info=observe(manager)
            if current and scope.role == 'G' and may_apply then follow(manager,current,info) end
        end)
        if not ok then log.warn('RE2_COOP_CUTSCENE observation: '..tostring(err)) end
    end)
    armed=true
    return self
end
return M
