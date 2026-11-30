from copy import deepcopy
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import Mock, patch

from lobby_sync import LobbyGuest, LobbyHost
from protocol.v1 import ProtocolError, decode, encode
from steam_pose_bridge import PoseGuest, PoseHost


def sharing_error(code=5):
    error = PermissionError(13, 'PRIVATE_USER_PATH', 'PRIVATE_ACCOUNT')
    error.winerror = code
    return error


def bound_lobby(revision=1):
    host = LobbyHost('a'*32, 'host', 'guest')
    host.connect()
    message = host.snapshot()
    message['data']['revision'] = revision
    from sync_model import state_digest
    message['digest'] = state_digest(message['data'])
    return message


def publish_bound(files, message=None, connected=True, role=b'H', **options):
    options = {'steam_lobby': 'owned', 'steam_membership': {'session_id': 'b'*32, 'revision': 7}, **options}
    files.publish(bound_lobby() if message is None else message, connected, role, **options)


class LobbySyncTests(unittest.TestCase):
    def test_locked_ui_snapshot_preserves_successful_state_and_retries_current_state(self):
        from lobby_sync import LobbyFiles

        with TemporaryDirectory() as temp:
            files = LobbyFiles(Path(temp), game_pid=12)
            files.on_error = Mock()
            publish_bound(files, bound_lobby(1))
            previous, deadline = deepcopy(files.last_status), files.next_write
            original_bytes = files.status_path.read_bytes()
            denied = sharing_error()
            with patch('lobby_sync.write_json', side_effect=denied) as write:
                for _ in range(2):
                    publish_bound(files, bound_lobby(2), prepared_start={'id': 'attempt'}, defer_snapshot_errors=True)
                self.assertEqual(write.call_count, 2, 'regular ticks must continue trying')
            self.assertEqual(files.last_status, previous)
            self.assertEqual(files.next_write, deadline)
            self.assertEqual(files.status_path.read_bytes(), original_bytes)
            self.assertNotIn('prepared_start', files.last_status)
            files.on_error.assert_called_once()
            self.assertNotIn('PRIVATE', repr(files.on_error.call_args.args[0]))
            self.assertIsNone(files.error)
            publish_bound(files, bound_lobby(3), prepared_start={'id': 'current'})
            stored = json.loads(files.status_path.read_bytes())
            self.assertEqual(stored['lobby']['data']['revision'], 3)
            self.assertEqual(stored['prepared_start']['id'], 'current')
            self.assertEqual(files.last_status['prepared_start'], {'id': 'current'})
            files.revoke_prepared_start()
            with patch('lobby_sync.write_json', side_effect=denied):
                publish_bound(files, bound_lobby(4), defer_snapshot_errors=True)
            self.assertEqual(files.on_error.call_count, 2, 'recovery must reset outage deduplication')

    def test_ui_snapshot_tolerates_only_recognized_access_errors_and_reporter_failure(self):
        from lobby_sync import LobbyFiles

        with TemporaryDirectory() as temp:
            files = LobbyFiles(Path(temp), game_pid=12)
            publish_bound(files)
            previous, deadline = deepcopy(files.last_status), files.next_write
            files.on_error = Mock(side_effect=RuntimeError('PRIVATE_DIAGNOSTIC'))
            for code in (5, 32, 33):
                denied = sharing_error(code)
                with patch('lobby_sync.write_json', side_effect=denied):
                    publish_bound(files, bound_lobby(2), defer_snapshot_errors=True)
                self.assertEqual(files.last_status, previous)
                self.assertEqual(files.next_write, deadline)
            files.on_error.assert_called_once()
            for failure in (FileNotFoundError(2, 'wrong path'), IsADirectoryError(21, 'directory'),
                            OSError(28, 'disk full'), PermissionError(1, 'not a sharing error')):
                with self.subTest(failure=type(failure).__name__), patch('lobby_sync.write_json', side_effect=failure):
                    with self.assertRaises(type(failure)):
                        publish_bound(files, bound_lobby(2), defer_snapshot_errors=True)

    def test_prepared_start_revocation_remains_strict_when_snapshot_file_is_locked(self):
        from lobby_sync import LobbyFiles

        with TemporaryDirectory() as temp:
            files = LobbyFiles(Path(temp), game_pid=12)
            publish_bound(files, prepared_start={'id': 'strict'})
            previous = deepcopy(files.last_status)
            with patch('lobby_sync.write_json', side_effect=PermissionError(13, 'locked')):
                with self.assertRaises(PermissionError):
                    files.revoke_prepared_start()
            self.assertEqual(files.last_status, previous)
            self.assertEqual(json.loads(files.status_path.read_bytes())['prepared_start'], {'id': 'strict'})

    def test_ui_publish_cannot_hide_withdrawal_or_replacement_of_a_published_start(self):
        from lobby_sync import LobbyFiles

        with TemporaryDirectory() as temp:
            files = LobbyFiles(Path(temp), game_pid=12)
            publish_bound(files, prepared_start={'id': 'strict', 'before': 200})
            previous = deepcopy(files.last_status)
            for connected, options in ((True, {}), (False, {'prepared_start': {'id': 'strict', 'before': 200}}),
                    (True, {'prepared_start': {'id': 'strict', 'before': 200}}),
                    (True, {'prepared_start': {'id': 'other', 'before': 200}}),
                    (True, {'bridge_stopped': True, 'prepared_start': {'id': 'strict', 'before': 200}})):
                with self.subTest(connected=connected, options=options), patch(
                        'lobby_sync.write_json', side_effect=sharing_error()):
                    with self.assertRaises(PermissionError):
                        publish_bound(files, bound_lobby(2), connected=connected, defer_snapshot_errors=True, **options)
                self.assertEqual(files.last_status, previous)

    def test_ui_snapshot_bootstrap_and_native_binding_changes_remain_strict(self):
        from lobby_sync import LobbyFiles

        with TemporaryDirectory() as temp:
            files = LobbyFiles(Path(temp), game_pid=12)
            with patch('lobby_sync.write_json', side_effect=sharing_error()):
                with self.assertRaises(PermissionError):
                    files.publish(None, True, b'H', defer_snapshot_errors=True)
            membership = {'session_id': 'b'*32, 'revision': 7}
            publish_bound(files)
            for message, role, member in (({**bound_lobby(), 'session_id': 'c'*32}, b'H', membership),
                    (bound_lobby(), b'G', membership),
                    (bound_lobby(), b'H', {**membership, 'revision': 8})):
                with self.subTest(role=role, member=member), patch(
                        'lobby_sync.write_json', side_effect=sharing_error()):
                    with self.assertRaises(PermissionError):
                        publish_bound(files, message, role=role, steam_membership=member, defer_snapshot_errors=True)

    def test_ui_deferral_requires_explicit_opt_in_and_excludes_checkpoint_grants(self):
        from lobby_sync import LobbyFiles

        with TemporaryDirectory() as temp:
            files = LobbyFiles(Path(temp), game_pid=12)
            publish_bound(files)
            for options in ({}, {'defer_snapshot_errors': False},
                    {'defer_snapshot_errors': True, 'prepared_start': {'id': 'legacy', 'before': 200}}):
                message = bound_lobby()
                message['data']['load_check'] = {'checkpoint_version': 1}
                with self.subTest(options=options), patch('lobby_sync.write_json', side_effect=sharing_error()):
                    with self.assertRaises(PermissionError):
                        publish_bound(files, message, **options)

    def test_ui_deferral_rejects_an_incomplete_successful_binding(self):
        from lobby_sync import LobbyFiles

        with TemporaryDirectory() as temp:
            files = LobbyFiles(Path(temp))
            files.publish(None, True, b'H')
            with patch('lobby_sync.write_json', side_effect=sharing_error()):
                with self.assertRaises(PermissionError):
                    files.publish({'revision': 2}, True, b'H', defer_snapshot_errors=True)

    def test_guest_ui_snapshot_cannot_hide_nested_lobby_disconnect(self):
        from lobby_sync import LobbyFiles

        with TemporaryDirectory() as temp:
            files = LobbyFiles(Path(temp), game_pid=12)
            publish_bound(files, role=b'G', steam_lobby='joined')
            disconnected = bound_lobby()
            disconnected['data']['connected'] = False
            with patch('lobby_sync.write_json', side_effect=sharing_error()):
                with self.assertRaises(PermissionError):
                    publish_bound(files, disconnected, role=b'G', steam_lobby='joined', defer_snapshot_errors=True)

    def test_ui_deferral_cannot_keep_a_revoked_but_still_admitted_native_start(self):
        from lobby_sync import LobbyFiles

        with TemporaryDirectory() as temp:
            files = LobbyFiles(Path(temp), game_pid=12)
            for phase, reason in (('starting', None), ('failed', 'start_window_expired')):
                message = bound_lobby()
                message['data'].update(ready={'host': True, 'guest': True},
                    load_check={'attempt_id': 'b'*32, 'phase': phase, 'reason': reason})
                publish_bound(files, message, prepared_start={'id': 'armed', 'before': 200})
                files.revoke_prepared_start()
                changed = deepcopy(message)
                changed['data']['ready']['guest'] = False
                with self.subTest(phase=phase), patch('lobby_sync.write_json', side_effect=sharing_error()):
                    with self.assertRaises(PermissionError):
                        publish_bound(files, changed, defer_snapshot_errors=True)

    def test_failed_status_serialization_preserves_previous_file_and_removes_staging(self):
        from lobby_sync import write_json

        with TemporaryDirectory() as temp:
            path = Path(temp) / 'status.json'
            write_json(path, {'connected': True})
            with self.assertRaises(ValueError):
                write_json(path, {'sample': [1, float('nan')]})
            self.assertEqual(json.loads(path.read_bytes()), {'connected': True})
            self.assertEqual(list(path.parent.iterdir()), [path])

    def test_file_error_in_lobby_status_omits_private_userdata_path(self):
        from lobby_sync import LobbyFiles

        with TemporaryDirectory() as temp:
            files = LobbyFiles(Path(temp))
            files.action_failed(FileNotFoundError(2, "not found", r"X:\Steam\userdata\12345678\save.bin"))
            files.publish(None, False, b"H")
            error = json.loads(files.status_path.read_bytes())["error"]
            self.assertIn("2", error)
            self.assertNotIn("12345678", error)
            self.assertNotIn("save.bin", error)

    def test_local_bridge_reports_only_a_valid_packaged_commit(self):
        from lobby_sync import LobbyFiles

        with TemporaryDirectory() as temp:
            root = Path(temp)
            metadata = root / "build-info.json"
            with patch("lobby_sync.__file__", str(root / "lobby_sync.py")):
                for source, expected in ((None, None), ({"source_commit": "bad"}, None),
                                         ({"source_commit": "f" * 40}, "f" * 40)):
                    if source is not None:
                        metadata.write_text(json.dumps(source), encoding="utf-8")
                    files = LobbyFiles(root)
                    files.publish(None, False, b"H")
                    self.assertEqual(json.loads(files.status_path.read_bytes()).get("source_commit"), expected)
                metadata.rename(root / "bundle-manifest.json")
                self.assertEqual(LobbyFiles(root).source_commit, "f" * 40)

    def test_new_handshake_invalidates_ready_even_if_host_did_not_time_out(self):
        host = PoseHost("leon", "claire", lobby_config={"save_slot": "slot-1"})
        guest = PoseGuest("leon", "claire")
        request = guest.hello()
        guest.receive(host.receive(request, now=100))
        guest.receive(host.lobby.snapshot())
        delayed = guest.lobby.ready_message(True)
        host.receive(delayed, now=100)
        revision = host.lobby.lobby.revision
        host.receive(request, now=100)
        self.assertEqual(host.lobby.lobby.revision, revision)
        self.assertTrue(host.lobby.lobby.ready["claire"])
        guest.reset_link()
        guest.receive(host.receive(guest.hello(), now=100))
        self.assertGreater(host.lobby.lobby.revision, revision)
        host.receive(delayed, now=100)
        self.assertFalse(any(host.lobby.lobby.ready.values()))

    def test_replayed_hello_cannot_replace_the_ready_guest_after_rejoin(self):
        host = PoseHost("leon", "claire", lobby_config={"save_slot": "slot-1"})
        guest = PoseGuest("leon", "claire")
        first = guest.hello()
        guest.receive(host.receive(first, now=100))
        guest.reset_link()
        current = guest.hello()
        guest.receive(host.receive(current, now=101))
        guest.receive(host.lobby.snapshot())
        host.receive(guest.lobby.ready_message(True), now=101)
        ready_state = host.lobby.snapshot()
        for _ in range(2):
            self.assertIsNone(host.receive(first, now=102))
            self.assertEqual(host.lobby.snapshot(), ready_state)
            self.assertEqual(host.lobby_request_id, current["request_id"])
        self.assertEqual(host.receive(current, now=103)["request_id"], current["request_id"])
        self.assertEqual(host.lobby.snapshot(), ready_state)

    def test_host_choices_readiness_and_rejoin_share_one_revision(self):
        host = LobbyHost("session", "leon", "claire", save_slot="slot-1")
        guest = LobbyGuest("leon", "claire")
        host.connect()
        initial = host.snapshot()
        self.assertTrue(guest.receive(initial, "session"))
        ready = decode(encode(guest.ready_message(True), steam_pose=True), steam_pose=True)
        host.set_ready("claire", ready["value"], ready["revision"])
        host.set_ready("leon", True, host.lobby.revision)
        host.configure("slot-2", {"difficulty": "standard"}, host.lobby.revision)
        changed = host.snapshot()
        self.assertFalse(any(changed["data"]["ready"].values()))
        self.assertTrue(guest.receive(changed, "session"))
        with self.assertRaises(ValueError):
            host.set_ready("claire", ready["value"], ready["revision"])
        host.disconnect()
        host.connect()
        with self.assertRaises(ValueError):
            host.set_ready("claire", True, changed["data"]["revision"])
        self.assertTrue(guest.receive(host.snapshot(), "session"))

    def test_replica_rejects_corruption_rollback_and_other_session(self):
        host = LobbyHost("session", "leon", "claire")
        host.connect()
        guest = LobbyGuest("leon", "claire")
        first = host.snapshot()
        host.configure("slot-1", {}, host.lobby.revision)
        current = host.snapshot()
        self.assertTrue(guest.receive(current, "session"))
        self.assertFalse(guest.receive(first, "session"))
        bad = deepcopy(current)
        bad["data"]["save_slot"] = "slot-forged"
        self.assertFalse(guest.receive(bad, "session"))
        self.assertFalse(guest.receive(current, "other-session"))
        self.assertEqual(guest.message, current)

    def test_lobby_frames_are_steam_only_and_bounded(self):
        host = LobbyHost("session", "leon", "claire")
        host.connect()
        frame = host.snapshot()
        self.assertEqual(decode(encode(frame, steam_pose=True), steam_pose=True), frame)
        with self.assertRaises(ProtocolError):
            encode(frame)
        frame["data"]["ready"]["intruder"] = True
        with self.assertRaises(ProtocolError):
            encode(frame, steam_pose=True)
        before = host.snapshot()
        with self.assertRaises(ValueError):
            host.configure("slot-2", {"oversized": "x" * 1024}, host.lobby.revision)
        self.assertEqual(host.snapshot(), before)
