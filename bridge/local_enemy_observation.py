"""Read-only enemy observations for a released native-local new-game attempt.

This profile has no saved-slot receipt, damage intent, native writer or AI lease.
Its separate output cannot authorize the legacy guest HP adapter.
"""

from copy import deepcopy
from pathlib import Path
import time

from enemy_live import EnemyLiveFeed, unavailable_view
from enemy_witness import EnemyStateFile, _enemy_state
from load_witness import MAX_AGE, _integer, _read_json
from lobby_sync import validate_new_game, write_json
from observer import valid_campaign_area
from save_protection import validate_local_binding


PROFILE = 'native_local_enemy_observation_v1'


def _fresh(value, now):
    return _integer(value, 1) and 0 <= now-value <= MAX_AGE


class LocalEnemyReader(EnemyStateFile):
    # A verified new game has no SaveGUID until the first save. This is never
    # a saved-slot receipt; enemy identities and the actual GameGUID stay strict.
    validate_state = staticmethod(lambda state: _enemy_state(state, native_local=True))

    def __init__(self, data, policy, receipt, binding):
        super().__init__(data, campaign=True)
        validate_local_binding(binding)
        validate_new_game(policy['new_game'])
        self.policy, self.receipt, self.binding = deepcopy((policy, receipt, binding))
        self.owner = None
        self.owner_lost = False
        if (policy.get('schema') != 4 or policy.get('protection') != binding
                or policy.get('reference') is not None
                or policy['id'] != receipt['load_request_id']
                or receipt['game_pid'] != binding['game_pid']
                or policy['lobby_load']['game_pid'] != binding['game_pid']
                or policy['lobby_load']['role'] != binding['local_role']):
            raise ValueError('local enemy observation requires this native new-game role')

    def current(self, now):
        from readonly_save_control import read_active_guard, read_connected_lobby

        guard = read_active_guard(self.data, protected=True, local_binding=self.binding)
        link, _ = read_connected_lobby(self.data)
        scope, request = self.policy['lobby_load'], self.policy['id']
        expected_link = {key: scope[key] for key in ('game_pid', 'role', 'session_id', 'membership')}
        hold = guard.get('load_hold')
        release = {key: self.receipt[key] for key in ('release_id', 'snapshot_epoch')}
        if (link != expected_link or guard.get('protection') != self.binding
                or guard.get('prepared_load') != {'scope': scope, 'new_game': self.policy['new_game']}
                or guard.get('guard_run_id') != scope['guard_run_id']
                or guard.get('load_request_id') != request or guard.get('policy_id') != request
                or guard.get('load_phase') != 'scene_loaded' or guard.get('load_error') != ''
                or guard.get('in_title') is not False or not _integer(guard.get('allowed_load_calls'), 0, 0)
                or not _integer(guard.get('denied_loads'), 0, 0) or not isinstance(hold, dict)
                or hold.get('schema') != 1 or hold.get('scope') != 'prepared_load_native_pause'
                or not _fresh(hold.get('observed_at'), now)
                or hold.get('phase') != 'released' or hold.get('native_phase') != 'released'
                or hold.get('pause_id') != request or hold.get('load_request_id') != request
                or hold.get('guard_run_id') != scope['guard_run_id']
                or hold.get('release') != {'id': release['release_id'], 'snapshot_epoch': release['snapshot_epoch']}):
            raise ValueError('local enemy observation no longer owns the released attempt')
        campaign = hold.get('campaign')
        expected = {key: scope[key] for key in ('game_pid', 'role', 'session_id', 'attempt_id')}
        expected['revision'] = scope['membership']['revision']
        expected.update(request_id=request, release_id=release['release_id'], snapshot_epoch=release['snapshot_epoch'])
        # Release scope identifies the original player/scene; current independent
        # observer evidence identifies the current native actor in this attempt.
        pose = _read_json(self.data/'re2_coop_observer.json', max_bytes=4096)
        context = pose.get('campaign_local_context') if isinstance(pose, dict) else None
        if (not isinstance(campaign, dict) or any(campaign.get(k) != v for k, v in expected.items()
                                                if k not in ('request_id', 'release_id'))
                or campaign.get('protection_run_id') != self.binding['run_id']
                or not isinstance(pose, dict) or pose.get('schema') != 1 or pose.get('source') != 're2'
                or pose.get('tdb') != 70 or pose.get('available') is not True
                or not _fresh(pose.get('observed_at'), now)
                or pose.get('campaign_attempt_id') != scope['attempt_id']
                or not valid_campaign_area(pose.get('campaign_area'))
                or pose['campaign_area']['scenario'] != campaign.get('scenario')
                or not isinstance(context, dict) or context.get('request_id') != request):
            raise ValueError('local enemy observation has no current native actor context')
        for field, key in (('local_player', 'player'), ('local_scene', 'scene')):
            value = context.get(key)
            if (not isinstance(value, str) or not 1 <= len(value) <= 20 or not value.isascii()
                    or not value.isdecimal() or not 0 < int(value) < 2**64):
                raise ValueError('invalid local native actor identity')
            expected[field] = value
        peer = _read_json(self.data/'re2_coop_native_peer.json', max_bytes=1024)
        if (not isinstance(peer, dict) or peer.get('schema') != 1 or not _fresh(peer.get('at'), now)
                or any(peer.get(key) != expected[key] for key in ('game_pid', 'role', 'revision', 'snapshot_epoch'))):
            raise ValueError('local enemy observation lost its current native peer epoch')
        return expected, pose['campaign_area']

    def for_load(self, request_id, reference, *, now=None, continuing=False):
        if self.owner_lost or request_id != self.policy['id'] or reference is not None:
            raise ValueError('saved-slot evidence cannot authorize local enemy observations')
        now = time.time() if now is None else now
        before = self.current(now)
        sample = self.read(now=now)
        if self.owner is not None and self.owner != sample['run_id']:
            self.owner_lost = True
            raise ValueError('native enemy observation owner changed')
        state = sample.get('state')
        if (sample['available'] is not True or not isinstance(state, dict)
                or state.get('campaign_binding') != before[0] or state.get('campaign_area') != before[1]
                or state['checkpoint']['scenario'] != before[1]['scenario']
                or self.current(now) != before):
            raise ValueError('native enemy observation belongs to another attempt or actor')
        self.owner = sample['run_id']
        return {'observer_sequence': sample['sequence'], 'observed_at': sample['observed_at'], 'state': state}


class LocalEnemyFeed(EnemyLiveFeed):
    def __init__(self, data, policy, receipt, binding):
        super().__init__(data, policy['id'], None, campaign=True, death_evidence=True)
        self.reader = LocalEnemyReader(data, policy, receipt, binding)

    def checkpoint_changed(self, checkpoint):
        # No saved checkpoint authorizes this profile. Native header changes
        # during area visits/autosaves are observations, never write grants.
        self.checkpoint = checkpoint
        return False


class ObservationFile:
    def __init__(self, data, policy, receipt):
        self.path = Path(data)/'re2_coop_local_enemy_observation.json'
        self.attempt = policy['lobby_load']['attempt_id']
        self.session = policy['lobby_load']['session_id']
        self.pid, self.role = policy['lobby_load']['game_pid'], policy['lobby_load']['role']
        self.origin = 'local_host' if policy['lobby_load']['role'] == 'H' else 'received_host'
        self.release = dict(receipt)
        self.sequence = 0
        self.publish(unavailable_view('starting'))

    def publish(self, view, feed=None):
        now = int(time.time())
        if view['available']:
            try:
                evidence = feed.reader.for_load(feed.request_id, None, now=now, continuing=True)
                if evidence['state']['campaign_area'] != view.get('campaign_area'):
                    raise ValueError('local enemy area changed during transfer')
                active = {row['id']: row for row in evidence['state']['entries'] if row['live'].get('active')}
                view = {**view, 'enemies': {identity: host for identity, host in view['enemies'].items()
                        if identity in active and active[identity]['kind_id'] == host['kind_id']
                        and active[identity]['live']['inherit_id'] == host['inherit_id']}}
            except (OSError, ValueError, KeyError, TypeError, RecursionError):
                view = unavailable_view('local_source_unavailable')
        self.sequence += 1
        try:
            write_json(self.path, {'schema': 1, 'source': 'steam_enemy_observation', 'profile': PROFILE,
                                  'game_pid': self.pid, 'role': self.role,
                                  'origin': self.origin,
                                  'session_id': self.session, 'attempt_id': self.attempt,
                                  'release': self.release, 'sequence': self.sequence, 'received_at': now,
                                  'native_authority': False, 'applied': False, 'view': view})
        except OSError:
            pass  # Optional read-only output cannot revoke campaign release.
