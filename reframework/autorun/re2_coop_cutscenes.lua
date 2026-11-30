-- Phase C keeps playback native. A paired guest's skip choice returns to the scene.
if reframework:get_game_name() ~= 're2' or sdk.get_tdb_version() ~= 70 then return end

local campaign = require('re2_coop.campaign_pose_scope')
local original, block = sdk.PreHookResult.CALL_ORIGINAL, sdk.PreHookResult.SKIP_ORIGINAL
local armed = false
local follow

local function menu_command(owner, name)
    local method = assert(owner:get_method(name), name)
    assert(not method:is_static() and #method:get_param_types() == 0
        and method:get_return_type():get_full_name() == 'System.Void', name)
    return method
end

local function intercept(skip, resume, movie)
    sdk.hook(skip, function(args)
        if not armed then return original end
        if follow and not movie then
            local manager = sdk.to_managed_object(args[2])
            if manager and follow.dispatching == manager:get_address() and follow.thread == thread.get_id() then
                return original
            end
            local ok, call = pcall(follow.begin_host_menu, manager)
            if ok then thread.get_hook_storage().re2_host_menu = call
            else log.warn('RE2_COOP_CUTSCENE host menu observation: ' .. tostring(call)) end
        end
        local guest
        if campaign.local_guest_start then guest = campaign.local_guest_start() end
        if guest == nil then
            local scope = campaign.read_release()
            guest = scope and scope.role == 'G' and scope.release_id and campaign.peer_matches(scope)
        end
        if not guest then return original end
        local manager = sdk.to_managed_object(args[2])
        if not manager or (movie and manager:get_field('_IsOpenPauseUI') ~= true) then return original end
        -- RE2 has already accepted a dialog choice. Use the ordinary resume command
        -- so its native audio and pause state can unwind without requesting a skip.
        local ok, err = pcall(resume.call, resume, manager)
        if not ok then log.warn('RE2_COOP_CUTSCENE guest menu resume failed: ' .. tostring(err)) end
        return block
    end, function(value)
        if follow and not movie then
            local call=thread.get_hook_storage().re2_host_menu
            if call then
                local ok,err=pcall(follow.end_host_menu,call)
                if not ok then log.warn('RE2_COOP_CUTSCENE host menu result: '..tostring(err)) end
            end
        end
        return value
    end)
end

local ok, err = pcall(function()
    local timeline = assert(sdk.find_type_definition('app.ropeway.gamemastering.TimelineEventManager'))
    local movies = assert(sdk.find_type_definition('app.ropeway.gamemastering.MovieManager'))
    local camera_skip, camera_resume = menu_command(timeline, 'skipEventPauseUI'), menu_command(timeline, 'resumeEventPauseUI')
    local movie_skip, movie_resume = menu_command(movies, 'requestSkipMovie'), menu_command(movies, 'requestResumeMovie')
    assert(movies:get_field('_IsOpenPauseUI'))
    intercept(camera_skip, camera_resume, false)
    intercept(movie_skip, movie_resume, true)
    armed = true
end)
if not ok then log.warn('RE2_COOP_CUTSCENE guest menu hooks unavailable: ' .. tostring(err)) end
local read, config = pcall(json.load_file, 're2_coop_host_skip_config.json')
if armed and read and type(config) == 'table' and config.schema == 1 and config.enabled == true then
    local installed, result = pcall(function() return require('re2_coop.host_skip').install(campaign) end)
    if installed then follow = result else log.warn('RE2_COOP_CUTSCENE host skip unavailable: ' .. tostring(result)) end
end
