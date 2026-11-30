local script = 'reframework/autorun/re2_coop_campaign_enemies.lua'
local area = {scenario=1, map=4, area=2}
local scope = {role='H', attempt_id=string.rep('a', 32), request_id=string.rep('b', 32),
    session_id=string.rep('c', 32), snapshot_epoch=string.rep('d', 16),
    release_id=string.rep('e',32), game_pid=42, revision=2}
local current, connected, native_area = nil, true, area
local installed, sealed, capture_count = false, false, 0
local frame, reset, authorize, latest
local now = 100
local namespace = string.rep('f',32)
local legacy_guard = {schema=1, active=true, hooks=26, at=100, protection_active=true,
    runtime_protection=true, campaign_mount_ready=namespace,
    protection={campaign_namespace=namespace}}
local guard = legacy_guard
local hit_documents, hit_writes, watched = {}, 0, nil
local damage = {sequence=0, events={}}
function damage:set_local_player(value) watched=value end
function damage:snapshot() return {sequence=self.sequence, events=self.events} end
function damage:stop() watched=nil end
local player = {get_address=function() return 12 end}
local death = {started=false, events={}}
function death:set_scope(visit) if self.visit ~= visit then self.visit, self.events = visit, {} end end
function death:start() assert(self.visit); self.started=true end
function death:snapshot() return {events=self.events} end
function death:stop() self.stopped=true end

local campaign = {
    read_release=function() return current end,
    peer_matches=function() return connected end,
    observed_context=function() return {player_address=12, scene_address=21, area=area} end,
    read_area=function() return native_area end,
    scene_address=function() return 21 end,
    same_area=function(a, b)
        return a and b and a.scenario == b.scenario and a.map == b.map and a.area == b.area
    end,
}
local modules = {
    ['re2_coop.campaign_pose_scope']=campaign,
    ['re2_coop.enemy_state']={new=function() return {capture=function()
        capture_count = capture_count + 1
        return {checkpoint={scenario=1}}, 'ok'
    end} end},
    ['re2_coop.damage_observer']={new=function(options) assert(options.scoped); return damage end},
    ['re2_coop.death_observer']={new=function(options) assert(options.scoped); return death end},
    ['re2_coop.guest_enemy_hp']={new=function(options)
        assert(options.damage_only)
        authorize = options.authorize
        return function() end
    end},
    ['re2_coop.guest_enemy_readback']={install=function(_, options)
        assert(not sealed and options.campaign)
        installed = true
    end, fresh=function(at, time) return at <= time and time-at <= 3 end},
}
local environment = setmetatable({
    require=function(name) assert(not sealed, 'late native module load'); return assert(modules[name]) end,
    os={time=function() return now end},
    reframework={get_game_name=function() return 're2' end},
    sdk={get_tdb_version=function() return 70 end, game_namespace=function(name) return name end,
        get_managed_singleton=function() return {call=function() return player end} end},
    re={on_pre_application_entry=function(name, callback) assert(name=='UpdateBehavior'); frame=callback end,
        on_script_reset=function(callback) reset=callback end},
    fs={read=function() return nil end},
    json={load_file=function() return guard end, dump_file=function(name, value)
        if name=='re2_coop_campaign_enemy_state.json' then latest=value
        else hit_documents[name]=value; hit_writes=hit_writes+1 end
    end},
}, {__index=_G})
modules['re2_coop.campaign_hits'] = assert(loadfile('reframework/autorun/re2_coop/campaign_hits.lua', 't', environment))()
assert(loadfile(script, 't', environment))()
assert(installed and frame and reset)
sealed = true
local function tick()
    for _ = 1, 6 do frame() end
end

tick()
assert(not latest and capture_count == 0 and not death.started)
current = scope
tick()
assert(capture_count == 1 and latest.available and latest.state.campaign_area == area)
assert(latest.state.campaign_binding.request_id == scope.request_id
    and latest.state.campaign_binding.attempt_id == scope.attempt_id
    and latest.state.campaign_binding.release_id == scope.release_id
    and latest.state.campaign_binding.snapshot_epoch == scope.snapshot_epoch
    and latest.state.campaign_binding.local_player == '12'
    and latest.state.campaign_binding.local_scene == '21'
    and latest.state.campaign_binding.game_pid == 42)
local first_visit = latest.state.campaign_visit
assert(death.started and death.visit == first_visit and not next(latest.state.campaign_death_callbacks))
death.events = {{id='confirmed', at=100, hp_present=true, hp_on_entry=0, sequence=4},
    {id='missing', at=100, hp_present=false, sequence=5},
    {id='old', at=96, hp_present=true, hp_on_entry=0, sequence=6}}
now = 101
tick()
local callbacks = latest.state.campaign_death_callbacks
assert(callbacks.confirmed.sequence==4 and not callbacks.missing and not callbacks.old)
local receipt = {load={request_id=scope.request_id}, session_id=scope.session_id,
    campaign_attempt=scope.attempt_id, view={campaign_area=area}}
assert(not authorize(receipt))
scope.role = 'G'
assert(authorize(receipt))
legacy_guard.protection.campaign_namespace = nil
legacy_guard.campaign_mount_ready = nil
assert(authorize(receipt), 'protected saved-slot campaigns without a namespace remain supported')
tick()
assert(watched==player and hit_writes==1, 'protected legacy guest must retain its hit observer')
guard={protection={local_role='G'}}
assert(not authorize(receipt), 'native-local observation must never authorize the saved-slot HP writer')
tick()
assert(watched==nil and hit_writes==2, 'leaving legacy mode must clear the prior observer once')
local cleared = hit_documents['re2_coop_campaign_guest_hits.json']
assert(cleared.request_id==nil and #cleared.hits==0)
now=102
tick()
assert(latest.available and watched==nil and hit_writes==2,
    'native local observation must not activate damage capture or write guest hit files')
guard=nil
assert(not authorize(receipt), 'missing guard must never authorize the saved-slot HP writer')
guard={protection={campaign_namespace=namespace}}
assert(not authorize(receipt), 'an unprotected namespace must not activate legacy HP/hit authority')
tick()
assert(watched==nil and hit_writes==2)
guard=legacy_guard
receipt.campaign_attempt = string.rep('e', 32)
assert(not authorize(receipt))
receipt.campaign_attempt = scope.attempt_id
native_area = {scenario=1, map=4, area=3}
assert(not authorize(receipt))
now = 102
tick()
assert(not latest.available and capture_count == 3 and not death.visit and #death.events==0)
native_area = area
connected = false
tick()
assert(not latest.available and not authorize(receipt))
connected = true
tick()
assert(latest.available and capture_count == 4 and latest.state.campaign_visit ~= first_visit)
reset()
assert(not latest.available and latest.reason=='script_reset' and death.stopped)
print('Campaign enemies: autorun initialization, host observation, guest scope, area changes and disconnect passed')
