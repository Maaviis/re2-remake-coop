-- TDB70 native first-run campaigns. No save reference or load permission is created.
local M = {}
local root = 'app.ropeway.'
local flow_name, title_name = root..'gamemastering.MainFlowManager', root..'gamemastering.TitleFlow'
local gui_name, manager_name = root..'gui.GUIMaster', root..'gamemastering.SaveDataManager'
local scenarios, difficulties = {LEON_A=0, CLAIRE_A=1}, {EASY=0, NORMAL=1, HARD=2}
local guest_character = {LEON_A={survivor=1,player=1000}, CLAIRE_A={survivor=0,player=0}}

function M.selection(value)
    if type(value) ~= 'table' or scenarios[value.scenario] == nil or difficulties[value.difficulty] == nil then return false end
    for key in pairs(value) do if key ~= 'scenario' and key ~= 'difficulty' then return false end end
    return true
end

function M.matches(data, value)
    return M.selection(value) and type(data) == 'table' and data.save_slot == nil and data.save_ref == nil
        and M.selection(data.new_game) and data.new_game.scenario == value.scenario and data.new_game.difficulty == value.difficulty
end

function M.scenario(value) return scenarios[value] end

function M.new(guard, loader)
    assert(reframework:get_game_name() == 're2' and sdk.get_tdb_version() == 70)
    local function method(type_name, name, result, arg)
        local def = assert(sdk.find_type_definition(type_name))
        local m = assert(def:get_method(name))
        local args = m:get_param_types()
        assert(not m:is_static() and m:get_return_type():get_full_name() == result
            and #args == (arg and 1 or 0) and (not arg or args[1]:get_full_name() == arg), name)
        return m
    end
    local function enum(type_name, entries)
        local def = assert(sdk.find_type_definition(type_name))
        for key, expected in pairs(entries) do
            local field = assert(def:get_field(key))
            assert(field:is_static() and field:get_data(nil) == expected, key)
        end
    end
    enum(flow_name..'.ScenarioType', scenarios)
    enum(flow_name..'.Difficulty', difficulties)
    enum(title_name..'.State', {FINALIZE=29})
    local setup = method(flow_name,'setupNewGame','System.Void',flow_name..'.ScenarioType')
    local difficulty = method(flow_name,'setDifficulty','System.Void',flow_name..'.Difficulty')
    local get_difficulty = method(flow_name,'get_CurrentDifficulty',flow_name..'.Difficulty')
    local get_scenario = method(flow_name,'get_CurrentScenarioType',flow_name..'.ScenarioType')
    local reset_to_title = method(flow_name,'goResetGameToTitle','System.Void')
    local get_title_state = method(title_name,'get_StateValue',title_name..'.State')
    local finalize = method(title_name,'set_StateValue','System.Void',title_name..'.State')
    local close_title = method(gui_name,'closeTitleMenu','System.Void','System.Action')
    local close_main = method(gui_name,'closeMenuMain','System.Void','System.Action')
    method(flow_name,'get_Title',title_name)
    method(root..'PlayerManager','get_CurrentPlayer','via.GameObject')
    for _, name in ipairs({'get_IsInTitle','get_IsInLoadGameData','get_IsFinishedLoadScene'}) do
        method(flow_name,name,'System.Boolean')
    end
    for _, name in ipairs({'get_IsBusy','get_IsErrorBusy'}) do method(manager_name,name,'System.Boolean') end
    for _, name in ipairs({'isTitleMenuOpened','isBusyMenuMain','isBusyMenuStory','isBusyMenuScenario','isBusySelectDifficulty','isBusyLoad'}) do
        method(gui_name, name, 'System.Boolean')
    end
    local active, title_address, title_state, binding, world_player
    local close_requested, recovery
    local guest_api, guest, original_survivor
    local self = {}
    local function prepare_guest_api()
        if guest_api then return end
        local survivor = root..'SurvivorDefine.SurvivorType'
        local player = root..'PlayerDefine.PlayerType'
        local condition = root..'survivor.player.PlayerCondition'
        enum(survivor, {PL0000=0,PL1000=1})
        enum(player, {PL0000=0,PL1000=1000})
        guest_api = {
            set_survivor=method(flow_name,'set_LoadSurvivorType','System.Void',survivor),
            get_survivor=method(flow_name,'get_LoadSurvivorType',survivor),
            player_type=method(root..'PlayerManager','get_CurrentPlayerType',player),
            condition=method(root..'PlayerManager','get_CurrentPlayerCondition',condition),
            own_type=method(condition,'get_OwnType',player),
            controller=method(condition,'get_Controller',root..'survivor.player.PlayerController'),
        }
    end
    local function guard_idle()
        return guard.active == true and guard.hook_count == 26
            and guard.policy == nil and guard.allowed_load_calls == 0 and guard.denied_loads == 0
    end
    local function protected(receipt)
        if receipt and receipt.local_role then return guard_idle() and guard:local_ready(receipt) end
        return guard_idle() and guard.protection:matches(receipt)
            and (not guard.campaign_mode and not receipt.campaign_namespace or guard:campaign_ready(receipt))
    end
    local function native()
        return assert(sdk.get_managed_singleton(flow_name)), assert(sdk.get_managed_singleton(gui_name)),
            assert(sdk.get_managed_singleton(manager_name)), sdk.get_managed_singleton(root..'PlayerManager')
    end
    local function no_other_menu(gui)
        return gui:call('isBusyMenuStory') == false and gui:call('isBusyMenuScenario') == false
            and gui:call('isBusySelectDifficulty') == false and gui:call('isBusyLoad') == false
    end
    local function at_title(flow, manager, players)
        return flow:call('get_IsInTitle') == true and flow:call('get_IsInLoadGameData') == false
            and manager:call('get_IsBusy') == false and manager:call('get_IsErrorBusy') == false
            and (not players or players:call('get_CurrentPlayer') == nil)
    end
    local function menu_open(gui)
        local title, main = gui:call('isTitleMenuOpened'), gui:call('isBusyMenuMain')
        if title == true or main == true then return true end
        if title == false and main == false then return false end
    end
    local function ready(selection, receipt)
        if active or not M.selection(selection) or not protected(receipt) or next(guard.writes) then return false end
        if receipt.local_role == 'G' then prepare_guest_api() end
        local flow, gui, manager, players = native()
        return at_title(flow,manager,players) and flow:call('get_Title') ~= nil and no_other_menu(gui)
            and menu_open(gui)
    end
    function self:ready(selection, receipt)
        local ok, result = pcall(ready, selection, receipt)
        if ok and result then return true end
        return false, 'new_game_title_not_ready'
    end
    local function owns_title(flow)
        local title = flow:call('get_Title')
        return title and title:get_address() == title_address and title_state ~= 29 and get_title_state:call(title) == title_state
    end
    local function restore_title()
        local flow, gui, manager, players = native()
        if not at_title(flow,manager,players) or not no_other_menu(gui) or not owns_title(flow) then return end
        local was_closed = menu_open(gui) == false
        if original_survivor ~= nil and get_scenario:call(flow) == scenarios[active.scenario]
            and guest_api.get_survivor:call(flow) == guest.survivor then
            -- A native setter can apply its value before raising. Trust its readback.
            pcall(guest_api.set_survivor.call,guest_api.set_survivor,flow,original_survivor)
            assert(guest_api.get_survivor:call(flow) == original_survivor)
        end
        reset_to_title:call(flow)
        recovery = {left_menu=was_closed}
    end
    local function fail(reason)
        local restore = loader.phase == 'closing_menu' and close_requested and guard_idle()
        loader.phase, loader.error = 'failed', reason
        if restore then pcall(restore_title) end
        return false, reason
    end
    function self:recoverable()
        if not recovery or loader.phase ~= 'failed' or loader.new_game ~= active then return false end
        local ok, restored = pcall(function()
            local flow, gui, manager, players = native()
            local open = menu_open(gui)
            -- A closing animation may still report the old menu immediately after the reset request.
            if flow:call('get_IsInTitle') == false or open == false then
                recovery.left_menu = true
                return false
            end
            local title = flow:call('get_Title')
            return open == true and title ~= nil and (recovery.left_menu or title:get_address() ~= title_address)
                and at_title(flow,manager,players) and no_other_menu(gui) and get_title_state:call(title) ~= 29
        end)
        return ok and restored == true
    end
    function self:reset_failed()
        if not self:recoverable() then return false end
        active, binding, recovery = nil,nil,nil
        guest, original_survivor = nil,nil
        close_requested = false
        loader.new_game, loader.request_id, loader.started_at = nil,nil,nil
        loader.phase, loader.error = 'idle',''
        return true
    end
    function self:start(selection, id, receipt)
        if not self:ready(selection, receipt) then return false, 'new_game_title_not_ready' end
        active = {scenario=selection.scenario, difficulty=selection.difficulty}
        guest = receipt.local_role == 'G' and guest_character[active.scenario] or nil
        binding = {game_pid=receipt.game_pid,run_id=receipt.run_id,local_role=receipt.local_role,
            campaign_namespace=receipt.campaign_namespace}
        loader.new_game, loader.request_id, loader.started_at = active, id, os.time()
        loader.phase, loader.error = 'closing_menu', ''
        local ok = pcall(function()
            local flow, gui, manager, players = native()
            local title = assert(flow:call('get_Title'))
            title_address, title_state = title:get_address(), get_title_state:call(title)
            assert(math.type(title_state) == 'integer' and title_state ~= 29)
            difficulty:call(flow, difficulties[active.difficulty])
            setup:call(flow, scenarios[active.scenario])
            if gui:call('isTitleMenuOpened') then
                close_requested = true
                close_title:call(gui,nil)
            end
            if gui:call('isBusyMenuMain') then
                close_requested = true
                close_main:call(gui,nil)
            end
            if guest then
                -- setupNewGame chooses the story survivor. The separate load selector
                -- belongs to this title transaction until FINALIZE hands it to RE2.
                assert(close_requested and protected(binding) and at_title(flow,manager,players)
                    and no_other_menu(gui) and owns_title(flow)
                    and get_scenario:call(flow) == scenarios[active.scenario])
                original_survivor = guest_api.get_survivor:call(flow)
                assert(original_survivor == 0 or original_survivor == 1)
                guest_api.set_survivor:call(flow,guest.survivor)
                assert(guest_api.get_survivor:call(flow) == guest.survivor and get_scenario:call(flow) == scenarios[active.scenario]
                    and get_difficulty:call(flow) == difficulties[active.difficulty])
            end
        end)
        if not ok then return fail('new_game_setup_failed') end
        return true
    end
    local function current_player(flow, gui, manager, players)
        if manager:call('get_IsBusy') ~= false or manager:call('get_IsErrorBusy') ~= false
            or flow:call('get_IsInTitle') ~= false or flow:call('get_IsInLoadGameData') ~= false
            or flow:call('get_IsFinishedLoadScene') ~= true or gui:call('isTitleMenuOpened') ~= false
            or gui:call('isBusyMenuMain') ~= false or not no_other_menu(gui) then return nil end
        return players and players:call('get_CurrentPlayer')
    end
    function self:poll(admitted, recheck)
        if not active or (loader.phase ~= 'closing_menu' and loader.phase ~= 'loading') then return end
        if not protected(binding) then return fail('new_game_protection_lost') end
        if admitted ~= true then return fail('new_game_lobby_changed') end
        local now = os.time()
        if now < loader.started_at or now - loader.started_at > (loader.phase == 'closing_menu' and 8 or 120) then
            return fail('new_game_transition_timeout')
        end
        local ok = pcall(function()
            local flow, gui, manager, players = native()
            if loader.phase == 'closing_menu' then
                local title = flow:call('get_Title')
                if not title or title:get_address() ~= title_address or not at_title(flow,manager,players)
                    or not no_other_menu(gui) then return fail('new_game_title_changed') end
                if gui:call('isTitleMenuOpened') == false and gui:call('isBusyMenuMain') == false then
                    if not recheck() or not protected(binding) then return fail('new_game_admission_lost') end
                    if guest and not owns_title(flow) then return fail('new_game_title_changed') end
                    if guest and (guest_api.get_survivor:call(flow) ~= guest.survivor
                        or get_scenario:call(flow) ~= scenarios[active.scenario]
                        or get_difficulty:call(flow) ~= difficulties[active.difficulty]) then return fail('new_game_selection_mismatch') end
                    loader.phase = 'loading'
                    finalize:call(title,29)
                end
                return
            end
            local player = current_player(flow,gui,manager,players)
            if player then
                if get_scenario:call(flow) ~= scenarios[active.scenario]
                    or get_difficulty:call(flow) ~= difficulties[active.difficulty] then return fail('new_game_selection_mismatch') end
                world_player, loader.phase = player:get_address(), 'scene_loaded'
            end
        end)
        if not ok then return fail('new_game_transition_failed') end
    end
    function self:world(read_area)
        if not active or loader.phase ~= 'scene_loaded' or not protected(binding) then return nil end
        local flow, gui, manager, players = native()
        local player = current_player(flow,gui,manager,players)
        if not player or player:get_address() ~= world_player then return nil end
        local area = read_area()
        local scenario, level = get_scenario:call(flow), get_difficulty:call(flow)
        if type(area) ~= 'table' or scenario ~= scenarios[active.scenario] or area.scenario ~= scenario
            or level ~= difficulties[active.difficulty] or math.type(area.map) ~= 'integer'
            or math.type(area.area) ~= 'integer' or area.map < 1 or area.map >= 435
            or area.area < 0 or area.area >= 6 then return nil end
        if guest then
            -- The paired world witness is read while the native start hold is active.
            -- Keep controller queries out of the loading callback.
            local condition = guest_api.condition:call(players)
            if not condition or not guest_api.controller:call(condition) then return nil end
            if guest_api.get_survivor:call(flow) ~= guest.survivor or guest_api.player_type:call(players) ~= guest.player
                or guest_api.own_type:call(condition) ~= guest.player then
                -- Reporting and release can read the same native tick. An incomplete
                -- owner is pending under the existing start deadline, not two failures.
                return nil
            end
        end
        return {request_id=loader.request_id,observed_at=os.time(),scenario=scenario,difficulty=level,map=area.map,area=area.area}
    end
    return self
end
return M
