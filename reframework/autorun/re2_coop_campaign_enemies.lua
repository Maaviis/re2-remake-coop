-- Observe active enemies and apply positive host HP during a released Steam campaign.
if reframework:get_game_name() ~= 're2' or sdk.get_tdb_version() ~= 70 then return end

local campaign = require('re2_coop.campaign_pose_scope')
local run_id = 'campaign-enemies-' .. os.time() .. '-' .. tostring({})
local sequence, frames = 0, 0
local visit, visit_count, last_sample_at = nil, 0, nil
local ok, reader = pcall(function() return require('re2_coop.enemy_state').new() end)
if not ok then
    log.info('RE2_COOP_CAMPAIGN_ENEMIES observer unavailable: ' .. tostring(reader))
    return
end
local death_ok, death = pcall(function() return require('re2_coop.death_observer').new({scoped=true}) end)
if not death_ok then
    log.info('RE2_COOP_CAMPAIGN_ENEMIES death observer unavailable: ' .. tostring(death))
    death = nil
end

local function current_context(scope)
    local context = campaign.observed_context(scope)
    if not context or not campaign.same_area(context.area, campaign.read_area())
        or campaign.scene_address() ~= context.scene_address then return nil end
    local manager = sdk.get_managed_singleton(sdk.game_namespace('PlayerManager'))
    local player = manager and manager:call('get_CurrentPlayer')
    if player and player:get_address() == context.player_address then
        context.player = player
        return context
    end
end

local function visit_matches(scope, context)
    return visit and context and visit.attempt == scope.attempt_id and visit.request == scope.request_id
        and visit.epoch == scope.snapshot_epoch and visit.player == context.player_address
        and visit.scene == context.scene_address and campaign.same_area(visit.area, context.area)
end

local function legacy_combat_mode()
    local read, guard = pcall(json.load_file, 're2_coop_save_guard.json')
    if not read or type(guard) ~= 'table' or guard.schema ~= 1 or guard.active ~= true
        or guard.hooks ~= 26 or guard.protection_active ~= true
        or type(guard.at) ~= 'number' or guard.at > os.time() or os.time() - guard.at > 3
        or type(guard.protection) ~= 'table' or guard.protection.local_role ~= nil then return false end
    local namespace = guard.protection.campaign_namespace
    if namespace == nil then return true end -- Existing protected saved-slot profile.
    return type(namespace) == 'string' and #namespace == 32 and namespace:match('^[0-9a-f]+$') ~= nil
        and guard.runtime_protection == true and guard.campaign_mount_ready == namespace
end

local function authorize(receipt)
    if not legacy_combat_mode() then return false end
    local scope = campaign.read_release()
    if not scope or scope.role ~= 'G' or scope.request_id ~= receipt.load.request_id
        or scope.session_id ~= receipt.session_id or scope.attempt_id ~= receipt.campaign_attempt
        or not campaign.peer_matches(scope) then return false end
    local context = current_context(scope)
    return context ~= nil and campaign.same_area(context.area, receipt.view.campaign_area)
end

local function authorize_hit(receipt)
    if not legacy_combat_mode() then return false end
    local scope = campaign.read_release()
    if not scope or scope.role ~= 'H' or scope.request_id ~= receipt.request_id
        or scope.attempt_id ~= receipt.attempt_id or not campaign.peer_matches(scope) then return false end
    local context = current_context(scope)
    return visit_matches(scope, context) and visit.token == receipt.host_visit
        and campaign.same_area(context.area, receipt.area)
end

local function publish(state, reason)
    sequence = sequence + 1
    pcall(json.dump_file, 're2_coop_campaign_enemy_state.json', {
        schema=1, source='re2', tdb=70, run_id=run_id, sequence=sequence, observed_at=os.time(),
        scope='registered_and_stored_enemy_contexts', available=state ~= nil, reason=reason, state=state,
    })
end

local function observe(scope)
    local before = current_context(scope)
    if not visit_matches(scope, before) then return nil, 'campaign_context_unavailable' end
    local callbacks = {}
    if death and scope.role == 'H' then
        local now = os.time()
        for _, event in ipairs(death:snapshot().events) do
            if event.hp_present and event.hp_on_entry <= 0 and event.at <= now and now - event.at <= 3 then
                callbacks[event.id] = {sequence=event.sequence, at=event.at}
            end
        end
    end
    local state, reason = reader.capture()
    if not state then return nil, reason end
    local current = campaign.read_release()
    if not current or current.attempt_id ~= scope.attempt_id or current.request_id ~= scope.request_id
        or current.snapshot_epoch ~= scope.snapshot_epoch or current.release_id ~= scope.release_id
        or current.session_id ~= scope.session_id or current.role ~= scope.role
        or current.revision ~= scope.revision or current.game_pid ~= scope.game_pid
        or not campaign.peer_matches(current) then
        return nil, 'campaign_scope_changed'
    end
    local after = current_context(current)
    if not visit_matches(current, after) or state.checkpoint.scenario ~= after.area.scenario then
        return nil, 'campaign_context_changed'
    end
    state.campaign_area, state.campaign_visit = after.area, visit.token
    if current.release_id then
        state.campaign_binding = {
            request_id=current.request_id, session_id=current.session_id, attempt_id=current.attempt_id,
            release_id=current.release_id, snapshot_epoch=current.snapshot_epoch,
            game_pid=current.game_pid, role=current.role, revision=current.revision,
            local_player=tostring(after.player_address), local_scene=tostring(after.scene_address),
        }
    end
    state.campaign_death_callbacks = callbacks
    return state, 'ok'
end

-- Resolve REFramework modules and install callbacks during autorun initialization.
local apply_hit
local guest_ok, guest_error = pcall(function()
    local hp, hit = require('re2_coop.guest_enemy_hp').new({
        damage_only=true, authorize=authorize, authorize_hit=authorize_hit,
    })
    apply_hit = hit
    require('re2_coop.guest_enemy_readback').install(hp, {campaign=true})
end)
if not guest_ok then log.info('RE2_COOP_CAMPAIGN_ENEMIES guest HP unavailable: ' .. tostring(guest_error)) end

local damage_ok, damage = pcall(function() return require('re2_coop.damage_observer').new({scoped=true}) end)
if not damage_ok then log.info('RE2_COOP_CAMPAIGN_ENEMIES guest hit observer unavailable: ' .. tostring(damage)) end
local hits = require('re2_coop.campaign_hits').new(damage_ok and damage or nil, observe, apply_hit)
local legacy_active = false

local function update_legacy_hits(scope, context)
    if scope and context and legacy_combat_mode() then
        legacy_active = true
        pcall(hits.update, scope, context)
    elseif legacy_active then
        legacy_active = false
        pcall(hits.update) -- Clear a prior legacy binding once, without activating a local source.
    end
end

re.on_pre_application_entry('UpdateBehavior', function()
    frames = frames + 1
    if frames % 6 ~= 0 then return end
    local scope = campaign.read_release()
    local context
    if scope and campaign.peer_matches(scope) then
        local resolved, observed = pcall(current_context, scope)
        if resolved then context = observed end
    end
    if not context then
        if death then death:set_scope(nil) end
        update_legacy_hits()
        if visit then publish(nil, 'campaign_scope_unavailable') end
        visit, last_sample_at = nil, nil
        return
    end
    if not visit_matches(scope, context) then
        visit_count = visit_count + 1
        visit = {token=run_id .. '-' .. visit_count, attempt=scope.attempt_id, request=scope.request_id,
            epoch=scope.snapshot_epoch, player=context.player_address, scene=context.scene_address, area=context.area}
        last_sample_at = nil
    end
    context.visit = visit.token
    if death then
        death:set_scope(scope.role == 'H' and visit.token or nil)
        if scope.role == 'H' and not death.started then death:start() end
    end
    update_legacy_hits(scope, context)
    local now = os.time()
    if now == last_sample_at then return end
    last_sample_at = now
    local ok, state, reason = pcall(observe, scope)
    if not ok then state, reason = nil, 'campaign_enemy_read_failed' end
    publish(state, reason)
end)

re.on_script_reset(function()
    if death then death:stop() end
    pcall(hits.reset)
    if visit then publish(nil, 'script_reset') end
end)
