import json
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Event
import unittest
from unittest.mock import Mock, patch

from campaign_start import _confirm_loaded_campaign, campaign_stage
from load_preflight import read_staged_load
from lobby_sync import write_json
from readonly_save_control import arm
from sync_model import state_digest


class LocalCampaignStageTests(unittest.TestCase):
    def setUp(self):
        self.data = Path(self.enterContext(TemporaryDirectory()))
        self.enterContext(patch('time.time', return_value=100))
        self.selection = {'scenario': 'LEON_A', 'difficulty': 'NORMAL'}
        self.binding = {'game_pid': 42, 'run_id': 'a' * 32, 'local_role': 'G'}
        self.membership = {'session_id': 'c' * 32, 'revision': 2}
        self.session = {**self.binding, 'revision': 2, 'session_id': 'd' * 32, 'schema': 1}
        self.check = {'revision': 4, 'attempt_id': 'b' * 32, 'admission': 1, 'campaign_start': True,
                      'phase': 'prepared', 'reason': '', 'save_digest': state_digest({'new_game': self.selection})}
        body = {'host_id': 'leon', 'guest_id': 'claire', 'revision': 4, 'connected': True,
                'ready': {'leon': True, 'claire': True}, 'settings': {}, 'save_slot': None,
                'new_game': self.selection, 'load_check': self.check}
        self.message = {'version': 1, 'type': 'lobby_state', 'sequence': 1, 'session_id': self.session['session_id'],
                        'data': body, 'digest': state_digest(body)}
        self.lobby = {'schema': 1, 'written_at': 100, 'connected': True, 'game_pid': 42,
                      'role': 'G', 'steam_lobby': 'joined', 'steam_membership': self.membership, 'lobby': self.message}
        self.guard = {'schema': 1, 'at': 100, 'active': True, 'hooks': 26, 'allowed_load_calls': 0,
                      'denied_loads': 0, 'guard_run_id': 'engine', 'command_id': '', 'command_error': '',
                      'load_request_id': '', 'protection_active': True, 'protection': self.binding,
                      'in_title': True, 'busy': False, 'title_open': True, 'load_menu_busy': False,
                      'new_game_supported': True}
        write_json(self.data / 're2_coop_local_session.json', self.session)
        write_json(self.data / 're2_coop_save_guard.json', self.guard)
        write_json(self.data / 're2_coop_lobby.json', self.lobby)
        self.pipe = Mock(spec=['game_pid', 'lobby_status', 'membership_revision', 'request', 'lobby_name'])
        self.pipe.game_pid = 42
        self.pipe.lobby_status.return_value = 'joined'
        self.pipe.membership_revision.return_value = 2
        self.pipe.request.return_value = b'peer-ready'
        self.enterContext(patch('readonly_save_control.SteamPipe', return_value=self.pipe))

    def stage(self):
        return arm(self.data, self.selection, None, load=True, require_receipt=True, local_binding=self.binding,
                   expected_game_pid=42, expected_role='G')

    def test_admission_requires_current_local_session_and_engine_receipt(self):
        request = self.stage()
        policy = json.loads((self.data / 're2_coop_save_policy.json').read_bytes())
        self.assertEqual((policy['schema'], policy['protection'], policy['new_game']), (4, self.binding, self.selection))
        self.guard['staged_load'] = {'id': request, 'requested_at': 100}
        write_json(self.data / 're2_coop_save_guard.json', self.guard)
        args = self.data, self.message, 'G', 42, self.membership
        self.assertEqual(read_staged_load(*args, local_binding=self.binding), request)
        self.assertIsNone(read_staged_load(*args))
        for update in ({'revision': 1}, {'session_id': 'e' * 32}, {'run_id': 'f' * 32}, {'local_role': 'H'},
                       {'game_pid': True}):
            with self.subTest(update=update):
                write_json(self.data / 're2_coop_local_session.json', {**self.session, **update})
                self.assertIsNone(read_staged_load(*args, local_binding=self.binding))
                with self.assertRaises(ValueError):
                    self.stage()
        write_json(self.data / 're2_coop_local_session.json', self.session)
        for update in ({'protection_active': False}, {'hooks': 25}, {'protection': None}, {'at': 96}):
            with self.subTest(update=update):
                write_json(self.data / 're2_coop_save_guard.json', {**self.guard, **update})
                self.assertIsNone(read_staged_load(*args, local_binding=self.binding))
                with self.assertRaises(ValueError):
                    self.stage()

    def test_local_role_cannot_stage_without_peer_or_stage_existing_saves(self):
        self.pipe.request.return_value = b'no-peer'
        with self.assertRaises(ValueError):
            self.stage()
        stage = campaign_stage(self.data, 42, None, None, Event(), expected_role='G', sync_enemies=True,
                               local_binding=self.binding, new_game_available=True, checkpoint_available=True)
        self.assertFalse(stage.supports_checkpoint)
        for args, kwargs in [(('scenario:4',), {}), ((), {'checkpoint': {'namespace': 'a'*32, 'digest': 'b'*64}})]:
            with self.subTest(args=args), self.assertRaises(ValueError):
                stage(*args, **kwargs)
        self.assertFalse((self.data / 're2_coop_save_policy.json').exists())

    def test_local_new_game_reaches_resume_under_its_owned_pause_and_world(self):
        request = self.stage()
        policy = json.loads((self.data / 're2_coop_save_policy.json').read_bytes())
        self.check.update(phase='starting', start={'G': request, 'H': '1'*32, 'guest_ack_sequence': 3})
        self.message['digest'] = state_digest(self.message['data'])
        write_json(self.data / 're2_coop_lobby.json', self.lobby)
        world = {'scenario': 0, 'difficulty': 1, 'map': 350, 'area': 0}
        hold = {'schema': 1, 'scope': 'prepared_load_native_pause', 'observed_at': 100,
                'phase': 'held', 'native_phase': 'held', 'available': True, 'reason': '',
                'load_request_id': request, 'pause_id': request, 'guard_run_id': 'engine'}
        self.guard.update(in_title=False, load_request_id=request, policy_id=request, load_phase='scene_loaded',
                          load_error='', load_started_at=98, load_hold=hold,
                          new_game_world={'request_id': request, 'observed_at': 100, **world},
                          prepared_load={'scope': policy['lobby_load'], 'new_game': self.selection})
        write_json(self.data / 're2_coop_save_guard.json', self.guard)
        stop = Event()
        # Simulate the remote peer's confirmation and end after the first heartbeat poll.
        def remote_confirmation(pipe, role, witness, session, attempt, *, resume, stop):
            resume()
            report = witness.confirm(witness.capture(session))
            return {**report, 'resume_authorized': True, 'release_id': 'e'*32}

        pipe = Mock(spec=['role', 'epoch', 'lobby_name', 'lobby_status', 'membership_revision', 'request', 'receive'],
                    role=b'G', epoch=b'epoch-01')
        pipe.lobby_status.return_value = 'joined'
        pipe.membership_revision.return_value = 2
        pipe.request.return_value = b'peer-ready'
        pipe.receive.side_effect = lambda: stop.set()
        watches = []
        def watch(*args, **options):
            watches.append(options)
        with (patch('steam_pose_bridge.SteamPipe', return_value=pipe),
              patch('steam_snapshot_transfer.confirm_prepared_checkpoint', remote_confirmation),
              patch('campaign_start._watch_campaign_release', side_effect=watch)):
            _confirm_loaded_campaign(self.data, 42, b'G', policy, None, stop, local_binding=self.binding)
        resume = json.loads((self.data / 're2_coop_campaign_resume.json').read_bytes())
        receipt = json.loads((self.data / 're2_coop_campaign_checkpoint.json').read_bytes())
        self.assertEqual(resume['new_game_world'], world)
        self.assertEqual(receipt['archive_namespace'], self.check['attempt_id'])
        self.assertEqual(receipt['protection'], self.binding)
        self.assertEqual(len(watches), 1)
        self.assertIsNone(watches[0]['start_combat'])
        self.assertTrue(callable(watches[0].get('start_observation')),
                        'native local new-game has no read-only enemy observation startup')

    def test_optional_observation_starts_only_after_paired_release_and_failure_does_not_rehold(self):
        from campaign_start import _watch_campaign_release
        stop, started, phases = Event(), [], []
        receipt = {'game_pid': 42, 'load_request_id': '1'*32, 'release_id': 'e'*32,
                   'snapshot_epoch': '1234567890abcdef'}
        hold = {'load_request_id': receipt['load_request_id'], 'pause_id': receipt['load_request_id'],
                'guard_run_id': 'engine', 'phase': 'released', 'native_phase': 'released',
                'release': {'id': receipt['release_id'], 'snapshot_epoch': receipt['snapshot_epoch']}}
        guard = {'protection': self.binding, 'load_hold': hold}
        reads = 0
        def current(*args, **kwargs):
            nonlocal reads
            reads += 1
            return {**guard, 'load_hold': {**hold, **({'campaign': {}} if reads > 1 else {})}}
        def poll(*args):
            if reads > 2: stop.set()
            return False
        link = Mock(poll=poll)
        def optional():
            started.append(reads)
            raise OSError('optional pipe unavailable')
        with patch('readonly_save_control.read_active_guard', side_effect=current):
            _watch_campaign_release(self.data, link, receipt, 'engine', None, stop,
                                    record=lambda phase, detail='': phases.append(phase),
                                    start_observation=optional, local_binding=self.binding)
        self.assertEqual(started, [2])
        self.assertIn('enemy_observation_unavailable', phases)
        self.assertNotIn('native_release_interrupted', phases)
