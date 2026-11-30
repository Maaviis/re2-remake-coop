-- Local launch receipts. Scoped write admission also rereads the native grant.
local M = {}
local function integer(value, minimum)
    return type(value) == 'number' and value % 1 == 0 and value >= minimum
end
local function token(value)
    return type(value) == 'string' and #value == 32 and value:match('^[0-9a-f]+$') ~= nil
end

function M.new(options)
    options = options or {}
    local clock = options.clock or os.time
    local read = options.read or json.load_file
    local run_id = options.run_id
    if run_id == nil then
        -- REFramework's Lua sandbox does not promise os.getenv. The launcher
        -- generates this module before CreateProcess, with the same native token.
        local ok, value = pcall(require, 're2_coop.protected_launch_token')
        if ok then run_id = value end
    end
    local thread_id = options.thread_id or (thread and thread.get_id)
    local requested = (token(run_id) or options.runtime == true) and type(thread_id) == 'function'
    local self = {current = nil, requested = requested,
        reason = requested and 'waiting_for_receipts' or 'launch_identity_unavailable'}
    local started_at, mode = clock(), nil
    local challenge, challenge_thread, challenge_run
    local function document(name)
        local ok, value = pcall(read, name)
        if ok and type(value) == 'table' and value.schema == 1 then return value end
    end
    local function fresh(at, now)
        return integer(at, 0) and at <= now and now - at <= 3
    end
    local session_fields = {schema=true, game_pid=true, run_id=true, local_role=true, revision=true, session_id=true}
    local function local_receipt(now)
        local session = document('re2_coop_local_session.json')
        if not session or not token(session.run_id) or not token(session.session_id)
            or not integer(session.game_pid, 1) or session.game_pid > 0xffffffff
            or not integer(session.revision, 1) or session.revision > 0xffffffff
            or (session.local_role ~= 'H' and session.local_role ~= 'G') then return end
        for key in pairs(session) do if not session_fields[key] then return end end
        local lobby = document('re2_coop_lobby.json')
        if not lobby or not fresh(lobby.written_at, now) or lobby.connected ~= true
            or lobby.game_pid ~= session.game_pid or lobby.role ~= session.local_role
            or lobby.steam_lobby ~= (session.local_role == 'H' and 'owned' or 'joined') then return end
        local member, message = lobby.steam_membership, lobby.lobby
        if type(member) ~= 'table' or not token(member.session_id) or member.revision ~= session.revision
            or type(message) ~= 'table' or message.version ~= 1 or message.type ~= 'lobby_state'
            or message.session_id ~= session.session_id or type(message.data) ~= 'table'
            or message.data.connected ~= true then return end
        local peer = document('re2_coop_native_peer.json')
        if not peer or not fresh(peer.at, now) or peer.at <= started_at or peer.game_pid ~= session.game_pid
            or peer.role ~= session.local_role or peer.revision ~= session.revision
            or type(peer.snapshot_epoch) ~= 'string' or #peer.snapshot_epoch ~= 16
            or not peer.snapshot_epoch:match('^[0-9a-f]+$') then return end
        return {game_pid=session.game_pid, run_id=session.run_id, local_role=session.local_role,
            session_id=session.session_id, revision=session.revision, at=peer.at, launch_at=lobby.written_at}
    end
    local function valid(value, source, now)
        return type(value) == 'table' and value.schema == 1 and value.source == source
            and value.active == true and integer(value.at, 0) and now >= value.at and now - value.at <= 3
            and integer(value.game_pid, 1) and token(value.run_id)
            and value.app_id == 883710 and value.build_id == 11636119
    end
    local function native_receipt(now)
        local ok, value = pcall(read, 're2_coop_native_save_guard.json')
        if ok and valid(value, 'steam_storage_guard', now) and value.reason == 'ok'
            and value.interface == '014' and value.guarded_methods == 10 then return value end
    end
    local function runtime_receipt(value)
        return options.runtime == true and integer(value.runtime_locked_files, 1)
            and value.runtime_locked_files <= 128
    end
    function self:poll()
        self.current = nil
        if not requested then return false end
        self.reason = 'protection_receipt_invalid'
        local now = clock()
        local native = mode ~= 'local' and native_receipt(now)
        if options.runtime and mode ~= 'protected' and not native then
            self.current = local_receipt(now)
            if self.current then
                mode, self.reason = 'local', 'ok'
                return true
            end
            if mode == 'local' then return false end
        end
        if native and native.campaign_namespace ~= nil and (not token(native.campaign_namespace)
            or not runtime_receipt(native)) then return false end
        local active_run, launch_at = run_id, nil
        if native and native.runtime_locked_files ~= nil then
            if not runtime_receipt(native) then return false end
            active_run, launch_at = native.run_id, native.at
        end
        if not token(active_run) then return false end
        -- A token file can outlive RE2. The native plugin must acknowledge
        -- this Lua VM's challenge after checking the thread belongs to itself.
        local owner = thread_id()
        if not integer(owner, 1) or owner > 0xffffffff then return false end
        if owner ~= challenge_thread or challenge_run ~= active_run then
            local nonce = string.format('%08x:%08x%08x%08x%08x', owner, math.random(0, 0x7fffffff),
                math.random(0, 0x7fffffff), math.random(0, 0x7fffffff), math.random(0, 0x7fffffff))
            if not pcall(options.write or fs.write, 're2_coop_save_guard_challenge.txt', nonce) then return false end
            challenge, challenge_thread, challenge_run = nonce, owner, active_run
        end
        if native and native.run_id == active_run and native.lua_challenge == challenge then
            if not launch_at then
                local ok, launch = pcall(read, 're2_coop_protected_launch.json')
                if not ok or not valid(launch, 'inherited_save_locks', now) or launch.run_id ~= active_run
                    or launch.game_pid ~= native.game_pid or not integer(launch.locked_files, 1) then return false end
                launch_at = launch.at
            end
            self.current = {game_pid = native.game_pid, run_id = active_run, at = native.at, launch_at = launch_at,
                runtime = native.runtime_locked_files ~= nil, campaign_namespace = native.campaign_namespace}
            mode, self.reason = 'protected', 'ok'
        end
        return self:ready()
    end
    function self:ready()
        local now, value = clock(), self.current
        return value ~= nil and now >= value.at and now - value.at <= 3
            and now >= value.launch_at and now - value.launch_at <= 3
    end
    function self:matches(binding)
        return self:ready() and type(binding) == 'table'
            and binding.game_pid == self.current.game_pid and binding.run_id == self.current.run_id
            and binding.local_role == self.current.local_role
            and binding.campaign_namespace == self.current.campaign_namespace
    end
    function self:campaign_matches(binding)
        if not self:matches(binding) or not token(binding.campaign_namespace) then return false end
        -- A save worker may run on another thread. Verify the update thread's
        -- existing challenge without issuing a new one from this hook.
        local native = native_receipt(clock())
        return native ~= nil and runtime_receipt(native) and native.game_pid == binding.game_pid
            and native.run_id == binding.run_id and native.lua_challenge == challenge
            and native.campaign_namespace == binding.campaign_namespace
    end
    return self
end
return M
