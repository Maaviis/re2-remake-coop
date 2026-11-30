local M = dofile('reframework/autorun/re2_coop/save_protection.lua')
local now, reads, documents, challenge = 100, 0, {}, nil
local id = string.rep('a', 32)
local function reset()
    documents = {}
    for _, value in ipairs({
        {name = 'native_save_guard', source = 'steam_storage_guard', reason = 'ok', interface = '014', guarded_methods = 10},
        {name = 'protected_launch', source = 'inherited_save_locks', locked_files = 12}}) do
        value.schema, value.at, value.active = 1, 100, true
        value.run_id, value.game_pid, value.app_id, value.build_id = id, 42, 883710, 11636119
        if value.name == 'native_save_guard' then value.lua_challenge = challenge end
        documents['re2_coop_' .. value.name .. '.json'] = value
    end
end
local options = {run_id = id, thread_id = function() return 9876 end, clock = function() return now end,
    read = function(name)
        reads = reads + 1
        return documents[name]
    end,
    write = function(name, value)
        assert(name == 're2_coop_save_guard_challenge.txt' and #value == 41 and value:sub(1, 9) == '00002694:')
        challenge = value
    end}
local state = M.new(options)
assert(state.requested and not state:poll() and challenge, 'a new Lua VM did not request proof from its own plugin')
reset()
assert(state:poll() and state:matches({run_id = id, game_pid = 42}))
local before = reads
assert(state:ready())
now = 104
assert(not state:ready(), 'cached proof did not expire without polling')
assert(reads == before, 'hook-safe readiness performed file I/O')
now = 99
assert(not state:ready(), 'future cached proof accepted')
now = 100
for _, name in ipairs({'re2_coop_native_save_guard.json', 're2_coop_protected_launch.json'}) do
    for _, change in ipairs({{'at', 96}, {'at', 101}, {'active', false}, {'game_pid', 43},
        {'run_id', string.rep('b', 32)}, {'schema', true}, {'app_id', 1}, {'build_id', 0}}) do
        reset()
        documents[name][change[1]] = change[2]
        assert(not state:poll(), 'invalid protection proof accepted: ' .. name .. '/' .. change[1])
        assert(not state:ready(), 'failed polling retained earlier proof')
    end
end
reset()
documents['re2_coop_native_save_guard.json'].guarded_methods = 9
assert(not state:poll())
reset(); documents['re2_coop_protected_launch.json'].locked_files = 0
assert(not state:poll())
reset(); documents['re2_coop_native_save_guard.json'] = nil
assert(not state:poll())
reset(); assert(state:poll())
assert(not state:matches({run_id = id, game_pid = 43}))
assert(not state:matches({run_id = string.rep('b', 32), game_pid = 42}))
local previous = challenge
local another = M.new(options)
assert(not another:poll() and previous ~= challenge, 'old native proof survived a new Lua VM')
reset()
assert(another:poll() and not state:poll(), 'native proof was not bound to the active Lua VM')
local stock = M.new({run_id = '', read = function() error('stock launch read a stale guard proof') end})
assert(not stock.requested and not stock:poll(), 'a stock launch tried to activate the save guard')
reset()
local native = documents['re2_coop_native_save_guard.json']
documents['re2_coop_protected_launch.json'] = nil
native.runtime_locked_files = 12
local runtime_options = {}
for key, value in pairs(options) do runtime_options[key] = value end
runtime_options.run_id, runtime_options.runtime = '', true
local runtime = M.new(runtime_options)
assert(runtime.requested and not runtime:poll(), 'stale runtime proof was accepted')
native.lua_challenge = challenge
assert(runtime:poll() and runtime:matches({run_id = id, game_pid = 42}))
local scope = string.rep('c',32)
native.campaign_namespace = scope
assert(runtime:poll() and runtime.current.campaign_namespace == scope, 'native campaign namespace missing')
local bound = {game_pid=42,run_id=id,campaign_namespace=scope}
assert(runtime:campaign_matches(bound))
for _, field in ipairs({'game_pid','run_id','campaign_namespace','lua_challenge','guarded_methods',
        'at','active','reason','app_id','build_id','interface','runtime_locked_files'}) do
    local old = native[field]
    native[field] = nil
    assert(not runtime:campaign_matches(bound), 'fresh native grant required on write: '..field)
    native[field] = old
end
native.campaign_namespace = '../bad'
assert(not runtime:poll(), 'malformed namespace accepted')
native.campaign_namespace = scope
native.runtime_locked_files = 0
assert(not runtime:poll() and not runtime:ready(), 'lost runtime protection stayed ready')
print('Save protection: paired native/launch receipts, replay rejection and cached hook-safe expiry passed')

local local_session = {schema=1,game_pid=42,run_id=id,local_role='G',revision=9,session_id=scope}
local member = {revision=9,session_id=string.rep('d',32)}
local lobby = {schema=1,written_at=101,steam_membership=member,connected=true,game_pid=42,
    steam_lobby='joined',role='G',lobby={type='lobby_state',version=1,session_id=scope,data={connected=true}}}
local peer = {schema=1,at=101,game_pid=42,revision=9,role='G',snapshot_epoch=string.rep('e',16)}
documents = {}
documents['re2_coop_local_session.json'] = local_session
documents['re2_coop_lobby.json'],documents['re2_coop_native_peer.json']=lobby,peer
local normal = M.new(runtime_options)
now=101
local compact={game_pid=42,run_id=id,local_role='G'}
assert(normal:poll() and normal:matches(compact),'fresh paired guest did not acquire local policy')
assert(not normal:matches({game_pid=42,run_id=id}),'local binding accepted a legacy command')
for _, change in ipairs({
    {local_session,'run_id','invalid'}, {local_session,'schema',2}, {local_session,'local_role','x'},
    {local_session,'campaign_namespace',scope},
    {lobby,'connected',false}, {lobby,'written_at',97}, {lobby,'written_at',102}, {lobby,'role','H'},
    {lobby,'game_pid',41}, {lobby,'steam_lobby','owned'}, {lobby.lobby,'session_id',id},
    {lobby.lobby.data,'connected',false}, {member,'revision',8}, {member,'session_id','bad'},
    {peer,'at',97}, {peer,'at',102}, {peer,'game_pid',43}, {peer,'revision',8}, {peer,'role','-'},
    {peer,'snapshot_epoch',''}}) do
    local object,key,value=change[1],change[2],change[3]
    local previous=object[key]
    object[key]=value
    assert(not normal:poll() and not normal:matches(compact),'stale local binding accepted: '..key)
    object[key]=previous
end
local previous = M.new(runtime_options)
assert(not previous:poll(),'a previous process heartbeat survived a new Lua VM')
now=102;peer.at=102;lobby.written_at=102
assert(previous:poll())
local_session.local_role,lobby.role,lobby.steam_lobby,peer.role='H','H','owned','H'
assert(previous:poll() and previous:matches({game_pid=42,run_id=id,local_role='H'}))
print('Local receipts require matching fresh game, role, shared session and native membership')
