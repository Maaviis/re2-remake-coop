from copy import deepcopy
from contextlib import contextmanager, nullcontext
import io
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import Mock, patch
from threading import Event

from local_enemy_observation import LocalEnemyFeed, ObservationFile
from enemy_witness import EnemyStateFile
from tests.test_enemy_witness import guid, report
from lobby_sync import write_json


class LocalEnemyObservationTests(unittest.TestCase):
    def setUp(self):
        self.data = Path(self.enterContext(TemporaryDirectory()))
        self.enterContext(patch('time.time', return_value=100))
        self.scope = {'game_pid': 42, 'role': 'G', 'session_id': 'a'*32,
                      'attempt_id': 'b'*32, 'revision': 4, 'guard_run_id': 'engine',
                      'membership': {'session_id': 'c'*32, 'revision': 2}, 'save_digest': 'd'*64}
        self.binding = {'game_pid': 42, 'run_id': 'e'*32, 'local_role': 'G'}
        self.policy = {'id': 'f'*32, 'new_game': {'scenario': 'LEON_A', 'difficulty': 'NORMAL'},
                       'lobby_load': self.scope, 'schema': 4, 'protection': self.binding}
        self.receipt = {'release_id': '1'*32, 'snapshot_epoch': '1234567890abcdef',
                        'game_pid': 42, 'load_request_id': self.policy['id']}
        self.area = {'scenario': 0, 'map': 347, 'area': 0}
        self.native_binding = {key: self.scope[key] for key in
                               ('game_pid', 'role', 'session_id', 'attempt_id', 'revision')}
        self.native_binding.update(request_id=self.policy['id'], release_id=self.receipt['release_id'],
                                   snapshot_epoch=self.receipt['snapshot_epoch'], local_player='12', local_scene='21')
        self.native_binding['revision'] = 2  # Native release/peer use membership, selection remains 4.
        campaign = {**self.native_binding, 'protection_run_id': self.binding['run_id'], 'scenario': 0}
        self.guard = {'protection': self.binding, 'guard_run_id': 'engine', 'load_request_id': self.policy['id'],
                      'policy_id': self.policy['id'], 'load_phase': 'scene_loaded', 'load_error': '',
                      'in_title': False, 'allowed_load_calls': 0, 'denied_loads': 0,
                      'prepared_load': {'scope': self.scope, 'new_game': self.policy['new_game']},
                      'load_hold': {'schema': 1, 'scope': 'prepared_load_native_pause',
                                    'phase': 'released', 'native_phase': 'released', 'observed_at': 100,
                                    'pause_id': self.policy['id'], 'load_request_id': self.policy['id'],
                                    'guard_run_id': 'engine', 'campaign': campaign,
                                    'release': {'id': self.receipt['release_id'],
                                                'snapshot_epoch': self.receipt['snapshot_epoch']}}}
        self.enterContext(patch('readonly_save_control.read_active_guard', side_effect=lambda *a, **k: deepcopy(self.guard)))
        self.enterContext(patch('readonly_save_control.read_connected_lobby',
                                return_value=({k: self.scope[k] for k in ('game_pid', 'role', 'session_id', 'membership')}, {})))
        self.native = report()
        self.native['state']['checkpoint']['scenario'] = 0
        self.native['state'].update(campaign_area=self.area, campaign_visit='visit-1',
                                    campaign_death_callbacks={}, campaign_binding=self.native_binding)
        self.pose = {'schema': 1, 'source': 're2', 'tdb': 70, 'available': True, 'observed_at': 100,
                     'campaign_attempt_id': self.scope['attempt_id'], 'campaign_area': self.area,
                     'campaign_local_context': {'request_id': self.policy['id'], 'player': '12', 'scene': '21'}}
        self.peer = {'schema': 1, 'at': 100, 'game_pid': 42, 'role': 'G', 'revision': 2,
                     'snapshot_epoch': self.receipt['snapshot_epoch']}
        self.write()
        self.feed = LocalEnemyFeed(self.data, self.policy, self.receipt, self.binding)

    def write(self):
        write_json(self.data/'re2_coop_campaign_enemy_state.json', self.native)
        write_json(self.data/'re2_coop_observer.json', self.pose)
        write_json(self.data/'re2_coop_native_peer.json', self.peer)

    def test_new_game_zero_saved_loads_observes_without_slot_or_writer_receipt(self):
        view = self.feed.poll(now=100)
        self.assertTrue(view['available'])
        output = ObservationFile(self.data, self.policy, self.receipt)
        output.publish(view, self.feed)
        stored = json.loads(output.path.read_text())
        self.assertEqual((stored['game_pid'], stored['role']), (42, 'G'))
        self.assertFalse(stored['native_authority'])
        self.assertFalse(stored['applied'])
        self.assertNotIn('load', stored)
        self.assertFalse((self.data/'re2_coop_guest_enemies.json').exists())
        self.assertEqual(stored['view']['enemies'], view['enemies'])

    def test_selection_revision_cannot_replace_native_membership_revision(self):
        self.native_binding['revision'] = self.peer['revision'] = 4
        self.write()
        self.assertFalse(self.feed.poll(now=100)['available'])

    def test_unsaved_native_new_game_header_is_observable_only_with_local_binding(self):
        # Actual native Tankstelle header, before the first save exists.
        checkpoint = self.native['state']['checkpoint']
        checkpoint.update(game_guid='b3972bd6-900f-4965-a8b7-92051894239f',
                          save_guid='00000000-0000-0000-0000-000000000000', scenario=0, location=19)
        self.write()
        self.assertTrue(self.feed.poll(now=100)['available'])
        with self.assertRaises(ValueError):
            EnemyStateFile(self.data, campaign=True).read(now=100)
        self.native_binding['release_id'] = '9'*32
        self.native['sequence'] += 1
        self.write()
        self.assertFalse(self.feed.poll(now=100)['available'])

    def test_zero_enemy_identity_remains_invalid_in_local_profile(self):
        self.native['state']['entries'][0]['id'] = '00000000-0000-0000-0000-000000000000'
        self.write()
        self.assertFalse(self.feed.poll(now=100)['available'])

    def test_guest_output_keeps_host_values_only_for_current_local_identity(self):
        view = deepcopy(self.feed.poll(now=100))
        host_enemy = {**view['enemies'][guid(1)], 'hp': 37}
        view['enemies'] = {guid(1): host_enemy, guid(99): {**host_enemy, 'hp': 88}}
        output = ObservationFile(self.data, self.policy, self.receipt)
        output.publish(view, self.feed)
        stored = json.loads(output.path.read_text())
        self.assertEqual(stored['origin'], 'received_host')
        self.assertEqual(stored['view']['enemies'], {guid(1): host_enemy})
        self.assertNotIn('campaign_binding', stored['view'])
        view['enemies'][guid(1)]['inherit_id'] = 9
        output.publish(view, self.feed)
        self.assertEqual(json.loads(output.path.read_text())['view']['enemies'], {})

    def test_competing_worker_cannot_overwrite_current_output(self):
        from campaign_start import _follow_local_enemy_observations
        path = self.data/'re2_coop_local_enemy_observation.json'
        path.write_bytes(b'current owner output')
        with (patch('pose_bridge.lock_data_directory', side_effect=ValueError('combat busy')),
              patch('sys.stderr', io.StringIO())):
            _follow_local_enemy_observations(self.data, b'G', self.policy, self.receipt,
                                            self.binding, Event(), lambda _pipe: None)
        self.assertEqual(path.read_bytes(), b'current owner output')

    def test_worker_writes_start_and_terminal_only_while_owning_combat_lock(self):
        from campaign_start import _follow_local_enemy_observations
        locked, violations, writes = False, [], []
        @contextmanager
        def ownership(*args, **kwargs):
            nonlocal locked
            locked = True
            try: yield
            finally: locked = False
        def write(path, value):
            if not locked: violations.append(value['view']['reason'])
            writes.append(value)
        with (patch('pose_bridge.lock_data_directory', ownership),
              patch('steam_pose_bridge.SteamPipe', side_effect=OSError('pipe lost')),
              patch('local_enemy_observation.write_json', side_effect=write),
              patch('sys.stderr', io.StringIO())):
            _follow_local_enemy_observations(self.data, b'G', self.policy, self.receipt,
                                            self.binding, Event(), lambda _pipe: None)
        self.assertEqual([row['view']['reason'] for row in writes], ['starting', 'stream_interrupted'])
        self.assertEqual(violations, [])

    def test_host_worker_publishes_current_local_view_after_exchange(self):
        from campaign_start import _follow_local_enemy_observations
        self.scope['role'] = self.binding['local_role'] = self.native_binding['role'] = self.peer['role'] = 'H'
        self.guard['load_hold']['campaign']['role'] = 'H'
        self.write()
        samples = []
        def exchange(pipe, role, session, attempt, feed, updates, **options):
            feed.poll(now=100)
            callback = options.get('on_exchange')
            if callback: callback()
            samples.append(json.loads((self.data/'re2_coop_local_enemy_observation.json').read_text()))
        with (patch('pose_bridge.lock_data_directory', return_value=nullcontext()),
              patch('readonly_save_control.read_connected_lobby', return_value=(
                    {k: self.scope[k] for k in ('game_pid', 'role', 'session_id', 'membership')}, {})),
              patch('steam_pose_bridge.SteamPipe', return_value=Mock(role=b'H', epoch=b'epoch-01')),
              patch('steam_snapshot_transfer.follow_enemy_live', side_effect=exchange)):
            _follow_local_enemy_observations(self.data, b'H', self.policy, self.receipt,
                                            self.binding, Event(), lambda _pipe: None)
        self.assertTrue(samples[0]['view']['available'])
        self.assertEqual(samples[0]['origin'], 'local_host')

    def test_stale_cross_attempt_epoch_area_and_owner_are_rejected(self):
        for target, field, value in ((self.peer, 'snapshot_epoch', 'fedcba0987654321'),
                (self.peer, 'at', 96), (self.pose, 'observed_at', 96),
                (self.pose, 'campaign_attempt_id', '9'*32),
                (self.native_binding, 'local_player', '13'),
                (self.native_binding, 'local_scene', '22'),
                (self.native_binding, 'release_id', '9'*32),
                (self.native_binding, 'attempt_id', '9'*32)):
            with self.subTest(field=field):
                old = target[field]; target[field] = value; self.write()
                fresh = LocalEnemyFeed(self.data, self.policy, self.receipt, self.binding)
                self.assertFalse(fresh.poll(now=100)['available'])
                target[field] = old
        self.pose['campaign_area'] = {**self.area, 'area': 1}; self.write()
        self.assertFalse(self.feed.poll(now=100)['available'])

    def test_lost_source_needs_new_sequence_and_replaced_vm_is_rejected(self):
        self.assertTrue(self.feed.poll(now=100)['available'])
        path = self.data/'re2_coop_campaign_enemy_state.json'
        path.write_text('{')
        self.assertFalse(self.feed.poll(now=100)['available'])
        self.write()
        self.assertIsNone(self.feed.poll(now=100))
        self.assertFalse(self.feed.latest['available'])
        self.native['sequence'] += 1; self.write()
        self.assertTrue(self.feed.poll(now=100)['available'])
        self.native['run_id'] = 'another-vm'; self.native['sequence'] += 1; self.write()
        self.assertFalse(self.feed.poll(now=100)['available'])
        self.native['run_id'] = self.feed.reader.owner; self.native['sequence'] += 1; self.write()
        self.feed.poll(now=100)
        self.assertFalse(self.feed.latest['available'], 'a replaced owner cannot restore an older VM lease')

    def test_fresh_unavailable_replacement_permanently_retires_prior_vm(self):
        first = self.feed.poll(now=100)
        original = deepcopy(self.native)
        self.native.update(run_id='replacement-vm', sequence=1, available=False,
                           reason='enemy_read_failed', state=None)
        self.write()
        replacement = self.feed.poll(now=100)
        self.native = original
        self.native['sequence'] += 1
        self.write()
        self.feed.poll(now=100)
        self.assertEqual([first['available'], replacement['available'], self.feed.latest['available']],
                         [True, False, False])
        self.assertTrue(self.feed.reader.owner_lost)

    def test_area_visit_change_requires_matching_current_actor_context(self):
        self.assertTrue(self.feed.poll(now=100)['available'])
        self.native['sequence'] += 1
        self.native['state']['campaign_area'] = {**self.area, 'area': 1}
        self.native['state']['campaign_visit'] = 'visit-2'
        self.native['state']['checkpoint']['location'] += 1
        self.pose['campaign_area'] = self.native['state']['campaign_area']; self.write()
        self.assertTrue(self.feed.poll(now=100)['available'])
        self.assertEqual(self.feed.campaign_visit, 'visit-2')

    def test_publication_rechecks_local_proof_after_transport_and_invalidates_on_io_loss(self):
        view = self.feed.poll(now=100)
        output = ObservationFile(self.data, self.policy, self.receipt)
        self.peer['at'] = 96; self.write()
        output.publish(view, self.feed)
        self.assertFalse(json.loads(output.path.read_text())['view']['available'])
        with patch('local_enemy_observation.write_json', side_effect=OSError('optional output unavailable')):
            output.publish(view, self.feed)

    def test_current_guard_attempt_and_release_cannot_be_replaced(self):
        for path, value in ((('load_request_id',), '2'*32), (('guard_run_id',), 'replaced'),
                (('allowed_load_calls',), 1), (('allowed_load_calls',), False),
                (('load_hold', 'phase'), 'interrupted'), (('load_hold', 'observed_at'), 96),
                (('load_hold', 'release', 'id'), '2'*32),
                (('load_hold', 'campaign', 'attempt_id'), '2'*32),
                (('prepared_load', 'scope', 'membership', 'revision'), 3)):
            with self.subTest(path=path):
                original_policy = deepcopy(self.policy)
                target = self.guard
                for key in path[:-1]: target = target[key]
                old = target[path[-1]]; target[path[-1]] = value
                fresh = LocalEnemyFeed(self.data, original_policy, self.receipt, self.binding)
                self.assertFalse(fresh.poll(now=100)['available'])
                target[path[-1]] = old

    def test_optional_pipe_failure_invalidates_output_without_changing_release(self):
        from campaign_start import _follow_local_enemy_observations
        original_guard = deepcopy(self.guard)
        pipe = Mock(role=b'G', epoch=b'epoch-01')
        seen = []
        def exchange(_pipe, role, session, attempt, feed, updates, **options):
            seen.append((role, session, attempt, options))
            options['publish'](feed.poll(now=100), feed)
            self.assertTrue(json.loads((self.data/'re2_coop_local_enemy_observation.json').read_text())['view']['available'])
            raise OSError('optional observation transport lost')
        with (patch('pose_bridge.lock_data_directory', return_value=nullcontext()),
              patch('steam_pose_bridge.SteamPipe', return_value=pipe),
              patch('steam_snapshot_transfer.follow_enemy_live', side_effect=exchange),
              patch('sys.stderr', io.StringIO())):
            _follow_local_enemy_observations(self.data, b'G', self.policy, self.receipt,
                                            self.binding, Event(), lambda _pipe: None)
        self.assertEqual(self.guard, original_guard)
        self.assertEqual(len(seen), 1)
        self.assertTrue(seen[0][3]['observation_only'])
        self.assertNotIn('hits', seen[0][3])
        self.assertFalse(json.loads((self.data/'re2_coop_local_enemy_observation.json').read_text())['view']['available'])
        self.assertFalse((self.data/'re2_coop_guest_enemies.json').exists())
