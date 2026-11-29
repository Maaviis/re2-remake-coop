import json
from copy import deepcopy
import time
from datetime import datetime
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import Mock, patch

from coop_diagnostics import SessionDiagnostics
from protocol import v1
from steam_pose_bridge import SteamPipe


class DiagnosticTests(unittest.TestCase):
    def setUp(self):
        root = Path(self.enterContext(TemporaryDirectory()))
        self.scope = ('a' * 32, 'b' * 32)
        self.host, self.guest = [SessionDiagnostics(root / role / 'reframework/data', 12, role, 'd' * 40)
                                 for role in ('H', 'G')]
        self.pipe = Mock()
        for side in (self.host, self.guest):
            side.data.mkdir(parents=True)
            side.engine.write_text('old session\n')
            side.bind(self.scope)

    def read_host(self):
        return [json.loads(s) for s in self.host.path.read_text(encoding='utf-8').splitlines()]

    def test_real_log_lines_retry_ack_and_scope(self):
        stamp = datetime.now().strftime('%Y-%m-%d %H:%M:%S.%f')[:-3]
        with self.guest.engine.open('a') as log:
            for entry in ('[info] RE2_COOP_CUTSCENE menu evt_10001/1/1/accept',
                          '[warning] [Plugin] RE2_COOP_NATIVE_SAVE_GUARD campaign_lost=campaign_binding_cleared',
                          '[error] RE2_COOP_GUEST_EQUIPMENT C:/Users/secret-name/steam',
                          '[info] other mod with secret-name'):
                print(f'[{stamp}] [REFramework] {entry}', file=log)
        self.guest.tick(self.pipe, self.scope, {}, None, 1)
        packet = self.pipe.send.call_args.args[0]
        self.assertEqual(v1.decode(v1.encode(packet, steam_pose=True), steam_pose=True), packet)
        self.assertNotIn('secret-name', str(packet))
        self.host.tick(self.pipe, self.scope, {}, {**packet, 'request_id': 'c' * 32}, 1)
        self.assertFalse(any(row['role'] == 'Gast' for row in self.read_host()))
        self.host.tick(self.pipe, self.scope, {}, packet, 2)
        # Lost acknowledgment replays exactly this batch; the host writes it only once.
        self.guest.tick(self.pipe, self.scope, {}, None, 4)
        self.assertEqual(self.pipe.send.call_args.args[0], packet)
        self.host.tick(self.pipe, self.scope, {}, packet, 4)
        ack = self.pipe.send.call_args.args[0]
        self.guest.tick(self.pipe, self.scope, {}, ack, 4.1)
        self.assertIsNone(self.guest.flight)
        lines = self.read_host()
        self.assertEqual(sum('menu evt_10001' in r['detail'] and r['role'] == 'Gast' for r in lines), 1)
        self.assertTrue(any('campaign_binding_cleared' in r['detail'] for r in lines))
        self.assertTrue(any(r['role'] == 'Host' for r in lines))
        self.guest.note('ERROR', 'previous guest error')
        self.guest.tick(self.pipe, ('c' * 32, '3' * 32), {}, None, 5)
        self.assertNotIn('previous guest error', str(self.pipe.send.call_args.args[0]))
        self.assertFalse((self.guest.data/'re2_coop_logs').exists())

    def test_private_exception_and_failed_write(self):
        try:
            raise OSError(2, 'private path /secret-name')
        except OSError as exc:
            self.guest.error(exc)
        self.guest.tick(self.pipe, self.scope, {}, None, 1)
        packet = self.pipe.send.call_args.args[0]
        self.assertIn('system_code=2', str(packet))
        self.assertNotIn('secret-name', str(packet))
        self.pipe.reset_mock()
        with patch.object(self.host, '_write', side_effect=PermissionError):
            self.host.tick(self.pipe, self.scope, {}, packet, 1)
        self.pipe.send.assert_not_called()
        self.host.tick(self.pipe, self.scope, {}, packet, 2)
        self.assertEqual(self.pipe.send.call_args.args[0]['type'], 'coop_log_ack')
        for bad in ([[1, 'ERR', 'two\nlines']], [[1, 'ERR', 'x' * 221]], packet['records'] * 10):
            with self.assertRaises(v1.ProtocolError):
                v1.encode({**packet, 'records': bad}, steam_pose=True)

    def test_held_light_forwards_only_known_guest_light_statuses(self):
        stamp = datetime.now().strftime('%Y-%m-%d %H:%M:%S.%f')[:-3]
        statuses = ['source active', 'source ies_binding_mismatch',
                    'receiver configure_Cone_failed', 'receiver readback_failed']
        with self.guest.engine.open('a') as log:
            for detail in [*statuses, 'source private_identifier',
                           'receiver configure_Cone_failed C:/Users/private_name/re2',
                           'receiver configure_PrivateHistory_failed']:
                print(f'[{stamp}] [REFramework] [info] RE2_COOP_HELD_LIGHT {detail}', file=log)
        self.guest.tick(self.pipe, self.scope, {}, None, 1)
        packet = self.pipe.send.call_args.args[0]
        wire_packet = v1.encode(packet, steam_pose=True)
        self.host.tick(self.pipe, self.scope, {}, v1.decode(wire_packet, steam_pose=True), 1)
        details = [row['detail'] for row in self.read_host()
                   if row['role'] == 'Gast' and row['component'] == 'HELD_LIGHT']
        self.assertEqual(details, [f'info {status}' for status in statuses])
        for private in (b'private_identifier', b'private_name', b'PrivateHistory'):
            self.assertNotIn(private, wire_packet)

    def test_host_timeline_receives_native_skip_result_with_scene_and_occurrence(self):
        stamp = datetime.now().strftime('%Y-%m-%d %H:%M:%S.%f')[:-3]
        guest_statuses = ['guest native request 20011/1',
                          'guest cleanup 20011/1 native_skipped=true',
                          'guest cleanup 10001/2 native_skipped=false']
        with self.host.engine.open('a') as log:
            print(f'[{stamp}] [REFramework] [info] RE2_COOP_CUTSCENE host native end 20011/1', file=log)
        with self.guest.engine.open('a') as log:
            for detail in [*guest_statuses, 'guest native request 12345/1', 'guest native request 10001/0',
                           'guest cleanup 20011/1 native_skipped=true C:/Users/private_name/re2']:
                print(f'[{stamp}] [REFramework] [info] RE2_COOP_CUTSCENE {detail}', file=log)
        self.guest.tick(self.pipe, self.scope, {}, None, 1)
        wire_packet = v1.encode(self.pipe.send.call_args.args[0], steam_pose=True)
        self.host.tick(self.pipe, self.scope, {}, v1.decode(wire_packet, steam_pose=True), 1)
        details = [(row['role'], row['detail']) for row in self.read_host() if row['component'] == 'CUTSCENE']
        self.assertCountEqual(details, [
            ('Host', 'info host native end 20011/1'),
            *(('Gast', f'info {status}') for status in guest_statuses),
        ])
        self.assertNotIn(b'private_name', wire_packet)

    def test_diagnostic_send_error_preserves_buffered_gameplay(self):
        pipe = SteamPipe(42)
        pipe.epoch = b'epoch001'
        pipe._pending_poses.append(b'queued')
        with patch.object(pipe, 'request', side_effect=TimeoutError), self.assertRaises(TimeoutError):
            pipe.send(dict(version=1, type='coop_log_ack', session_id=self.scope[0], request_id=self.scope[1], batch=1))
        self.assertEqual(pipe.receive(), b'queued')

    def enemy_status(self):
        self.attempt = 'e' * 32
        self.load = 'f' * 32
        self.now = int(time.time())
        self.status = {'lobby': {'session_id': self.scope[0], 'data': {
            'load_check': {'attempt_id': self.attempt}}}}
        self.release = dict(schema=1, game_pid=12, role='G', load_request_id=self.load,
                            attempt_id=self.attempt, transitions=[{'at': self.now, 'phase': 'paired'},
                                {'at': self.now, 'phase': 'peer_release_received'}])
        self.observation = dict(schema=1, game_pid=12, role='G', source='steam_enemy_observation',
            profile='native_local_enemy_observation_v1', origin='received_host', session_id=self.scope[0],
            attempt_id=self.attempt, release={'game_pid': 12, 'load_request_id': self.load},
            sequence=1, received_at=self.now, native_authority=False, applied=False,
            private='PRIVATE_ACCOUNT_PATH', view=dict(schema=1, scope='active_enemy_controller_observations',
                available=True, reason='ok', continuous=True, observer_sequence=1, observed_at=self.now,
                campaign_area={'scenario': 0, 'map': 347, 'area': 0},
                local_actor='PRIVATE_POINTER', account_id='PRIVATE_ACCOUNT',
                enemies={'12345678-1234-1234-1234-123456789abc': {
                    'kind_id': 0, 'inherit_id': 1, 'hp': 2, 'default_hp': 100,
                    'is_live': True, 'is_dead': False}}, death_observations={}))
        self.write_enemy()

    def write_enemy(self):
        for name, value in [('campaign_release_status', self.release),
                            ('local_enemy_observation', self.observation)]:
            (self.guest.data / f're2_coop_{name}.json').write_text(json.dumps(value))

    def test_enemy_observation_packet_retry_ack_changes_and_scope(self):
        self.enemy_status()
        self.guest.tick(self.pipe, self.scope, self.status, None, 1)
        packet = self.pipe.send.call_args.args[0]
        wire = v1.encode(packet, steam_pose=True)
        self.assertNotIn(b'PRIVATE', wire)
        self.assertNotIn(b'12345678-1234', wire)
        self.assertTrue(any(r[1] == 'ENEMY_OBSERVATION' for r in packet['records']))
        self.host.tick(self.pipe, self.scope, {}, v1.decode(wire, steam_pose=True), 1)
        self.guest.tick(self.pipe, self.scope, self.status, None, 3)
        self.assertEqual(self.pipe.send.call_args.args[0], packet)
        self.host.tick(self.pipe, self.scope, {}, packet, 3)
        self.guest.tick(self.pipe, self.scope, self.status, self.pipe.send.call_args.args[0], 3.1)
        self.guest.tick(self.pipe, self.scope, self.status, None, 4)
        self.assertIsNone(self.guest.flight, 'same status must not create a new batch')
        self.observation['sequence'] += 1
        self.observation['view']['campaign_area']['area'] = 1
        self.observation['view']['enemies']['12345678-1234-1234-1234-123456789abd'] = deepcopy(
            next(iter(self.observation['view']['enemies'].values())))
        self.write_enemy()
        self.guest.tick(self.pipe, self.scope, self.status, None, 5)
        changed = self.pipe.send.call_args.args[0]
        self.host.tick(self.pipe, self.scope, {}, changed, 5)
        rows = [r for r in self.read_host() if r['component'] == 'ENEMY_OBSERVATION']
        self.assertEqual(len(rows), 2)
        self.assertIn('enemies=2', rows[-1]['detail'])
        self.assertIn('area=0/347/1', rows[-1]['detail'])
        self.assertIn('native_authority=false applied=false', rows[-1]['detail'])
        self.guest.tick(self.pipe, ('c'*32, 'd'*32), self.status, None, 6)
        self.assertFalse(any(r[1] == 'ENEMY_OBSERVATION' for r in self.guest.flight))

    def test_enemy_observation_rejects_wrong_receipts_and_untrusted_status(self):
        self.enemy_status()
        cases = [(self.observation, key, value) for key, value in (
            ('game_pid', 13), ('role', 'H'), ('origin', 'local_host'), ('schema', True),
            ('profile', 'legacy'), ('received_at', self.now-10), ('received_at', self.now+10),
            ('received_at', True), ('session_id', 'c'*32), ('attempt_id', 'c'*32),
            ('native_authority', True), ('applied', True), ('sequence', 0))]
        cases += [(self.release, 'schema', True), (self.release, 'game_pid', 13),
                  (self.release, 'role', 'H'), (self.release, 'attempt_id', 'c'*32),
                  (self.release, 'load_request_id', 'c'*32),
                  (self.release, 'transitions', []),
                  (self.release, 'transitions', [{'at': self.now+1, 'phase': 'paired'}]),
                  (self.release, 'transitions', [{'at': self.now, 'phase': 'waiting_for_native_pause'}]),
                  (self.observation['view'], 'observed_at', 0),
                  (self.observation['view'], 'available', 'yes'),
                  (self.observation['view'], 'enemies', {'bad_identity': {'hp': 'PRIVATE'}}),
                  (self.observation['view'], 'campaign_area', {'map': 'PRIVATE'}),
                  (self.observation['view'], 'reason', 'PRIVATE_REASON')]
        for target, key, value in cases:
            with self.subTest(key=key, value=value):
                self.guest.pending.clear()
                self.guest.enemy_cursor = self.guest.last_enemy = None
                old = target[key]; target[key] = value; self.write_enemy()
                try:
                    self.guest._changes(self.status)
                    self.assertFalse(any(r[1] == 'ENEMY_OBSERVATION' for r in self.guest.pending))
                finally:
                    target[key] = old

    def test_enemy_observation_ignores_malformed_and_old_receipts_after_bind(self):
        self.enemy_status()
        original_status = deepcopy(self.status)
        self.status['lobby']['data']['load_check']['attempt_id'] = 'c'*32
        self.guest._changes(self.status)
        self.assertFalse(any(r[1] == 'ENEMY_OBSERVATION' for r in self.guest.pending))
        self.status = original_status
        path = self.guest.data / 're2_coop_local_enemy_observation.json'
        duplicate_schema = json.dumps(self.observation).replace('"schema": 1', '"schema": 1, "schema": 1', 1)
        for payload in ('{', 'null', '[]', duplicate_schema, '{"private":"' + 'x'*262144 + '"}'):
            path.write_text(payload)
            self.guest._changes(self.status)
            self.assertFalse(any(r[1] == 'ENEMY_OBSERVATION' for r in self.guest.pending))
        self.observation['received_at'] = int(self.guest.opened)-2
        self.write_enemy()
        self.guest._changes(self.status)
        self.assertFalse(any(r[1] == 'ENEMY_OBSERVATION' for r in self.guest.pending))

    def test_enemy_observation_replayed_sequence_cannot_publish_changed_counts(self):
        self.enemy_status()
        self.observation['sequence'] = 3
        self.write_enemy()
        self.guest._changes(self.status)
        self.guest.pending.clear()
        self.observation['sequence'] = 2
        self.observation['view']['enemies'] = {}
        self.write_enemy()
        self.guest._changes(self.status)
        self.assertFalse(any(r[1] == 'ENEMY_OBSERVATION' for r in self.guest.pending))
        self.observation['sequence'] = 3
        self.write_enemy()
        self.guest._changes(self.status)
        self.assertFalse(any(r[1] == 'ENEMY_OBSERVATION' for r in self.guest.pending))

    def test_guest_enemy_observation_does_not_require_synchronized_host_clock(self):
        self.enemy_status()
        for sequence, offset in enumerate((-4, 4), start=1):
            with self.subTest(host_clock_offset=offset):
                self.observation['sequence'] = sequence
                self.observation['view']['observed_at'] = self.now + offset
                self.write_enemy()
                self.guest.last_enemy = None
                self.guest.pending.clear()
                self.guest._changes(self.status)
                rows = [r for r in self.guest.pending if r[1] == 'ENEMY_OBSERVATION']
                self.assertEqual(len(rows), 1)
                self.assertIn('source_age=unknown', rows[0][2])

    def test_optional_enemy_status_reads_never_retry_or_sleep_on_permission_error(self):
        self.enemy_status()
        original = deepcopy(self.status)
        with patch.object(Path, 'open', side_effect=PermissionError) as opened, patch('time.sleep') as sleep:
            self.guest._enemy_changes(self.status)
        self.assertEqual(opened.call_count, 1, 'failed release read must skip optional observation read')
        sleep.assert_not_called()
        original_open = Path.open
        def optional_locked(path, *args, **kwargs):
            if path.name == 're2_coop_local_enemy_observation.json':
                raise PermissionError
            return original_open(path, *args, **kwargs)
        with patch.object(Path, 'open', autospec=True, side_effect=optional_locked) as opened, patch('time.sleep') as sleep:
            self.guest._enemy_changes(self.status)
        self.assertEqual(opened.call_count, 2, 'each optional file gets only one attempt')
        sleep.assert_not_called()
        self.assertEqual(self.status, original)
        self.assertEqual(self.guest.scope, self.scope)

    def test_host_enemy_observation_still_rejects_old_and_future_local_source(self):
        self.enemy_status()
        self.observation.update(role='H', origin='local_host')
        self.release['role'] = 'H'
        for offset in (-4, 4):
            with self.subTest(local_source_offset=offset):
                self.observation['view']['observed_at'] = self.now + offset
                for name, value in [('campaign_release_status', self.release),
                                    ('local_enemy_observation', self.observation)]:
                    (self.host.data / f're2_coop_{name}.json').write_text(json.dumps(value))
                self.host._changes(self.status)
                self.assertFalse(any(r[1] == 'ENEMY_OBSERVATION' for r in self.host.pending))

    def test_enemy_observation_unavailable_and_failed_diagnostics_do_not_affect_gameplay(self):
        self.enemy_status()
        self.observation['view'].update(available=False, reason='stream_interrupted', observed_at=None,
                                       observer_sequence=None, campaign_area=None, enemies={}, continuous=False)
        self.write_enemy()
        self.guest.tick(self.pipe, self.scope, self.status, None, 1)
        packet = self.pipe.send.call_args.args[0]
        self.assertTrue(any('available=false' in r[2] for r in packet['records']))
        original = deepcopy(self.status)
        self.pipe.send.side_effect = OSError('PRIVATE_PATH')
        self.guest.tick(self.pipe, self.scope, self.status, None, 4)
        self.assertEqual(self.status, original)
        self.assertEqual(self.guest.scope, self.scope)
