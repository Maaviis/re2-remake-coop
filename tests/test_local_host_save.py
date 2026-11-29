from queue import Queue
from threading import Event, Thread
import json
import os
import time
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import Mock, patch
from campaign_setup import LocalHostSaveSession
from load_preflight import LocalNewGameSource
from sync_model import state_digest
from lobby_control import submit
from lobby_sync import write_json
from save_catalog import SaveCatalog
from steam_pose_bridge import run_automatic_bridge
from tests.test_new_game_bridges import DirectPeer
from tests.test_guest_equipment_store import ammo
from guest_equipment_store import GuestEquipmentStore

class LocalSaveStartTests(unittest.TestCase):
    def test_both_roles_start_without_save_directory(self):
        selection = {"scenario":"LEON_A","difficulty":"NORMAL"}
        for role,status in (("H","owned"),("G","joined")):
            with self.subTest(role=role), TemporaryDirectory() as tmp:
                data = Path(tmp)
                pipe = Mock(spec=["game_pid","membership_revision","lobby_status"])
                pipe.game_pid = 32
                pipe.membership_revision.return_value = 9
                pipe.lobby_status.return_value = status
                scope = {"game_pid":32,"role":role,"membership":{"session_id":"b"*32,"revision":9},"session_id":"a"*32}
                guard = dict(new_game_supported=True, in_title=True, busy=False, load_menu_busy=False,
                             title_open=True, allowed_load_calls=0, denied_loads=0)
                with (patch("readonly_save_control.read_connected_lobby", return_value=(scope,{})),
                      patch("readonly_save_control.read_active_guard", return_value=guard),
                      patch("campaign_start.campaign_stage") as stage):
                    source, callback = LocalHostSaveSession(data,pipe,Event()).enable_new(9)
                self.assertIsInstance(source,LocalNewGameSource)
                self.assertEqual(source.resolve_new_game(selection),state_digest({"new_game":selection}))
                self.assertIs(callback,stage.return_value)
                self.assertEqual(source.campaign_binding["local_role"],role)
                self.assertFalse(list(data.glob("coop-save-*")))

    def test_host_remembers_guest_equipment_without_campaign_directory(self):
        with TemporaryDirectory() as tmp:
            data = Path(tmp).resolve()
            campaign = "1" * 32
            store = GuestEquipmentStore(None, campaign, local_data=data)
            lease, first = store.join("1234", ammo(10))
            self.assertEqual(first, ammo(10))
            store.save("1234", lease, ammo(9))
            reopened = GuestEquipmentStore(None, campaign, local_data=data)
            self.assertEqual(reopened.join("1234", ammo(10))[1], ammo(9))
            self.assertTrue(all(path.is_file() for path in data.iterdir()))

    def test_local_bridge_starts_with_an_unremovable_old_scene_file(self):
        class StoppingPeer(DirectPeer):
            def receive(self):
                stop.set()
                return super().receive()

        data = Path(self.enterContext(TemporaryDirectory()))
        stale = data / 're2_coop_cutscene_peer.json'
        stale.mkdir()
        stop = Event()
        peer = StoppingPeer(b'H', 100, None, Queue(), Queue(), data)
        setup = LocalHostSaveSession(data, peer, stop)

        run_automatic_bridge(data, peer, 'host', 'guest', stop=stop, local_saves=True,
                             prepare_new_campaign=setup.enable_new)

        self.assertTrue(stop.is_set())
        self.assertTrue(stale.is_dir())

    def test_connected_bridges_stage_new_game_without_a_save_profile(self):
        self._connected_local_campaign(host_skip=False)

    @unittest.skipUnless(os.name == "nt", "requires a Windows handle without delete sharing")
    def test_first_host_start_survives_a_locked_lobby_status_file(self):
        blocked, published, losses = [], [], []

        def publish(path, value):
            if path.name != "re2_coop_lobby.json":
                return write_json(path, value)
            if value.get("last_link_loss"):
                losses.append(value["last_link_loss"])
            if path.parent.name != "H" or not value.get("prepared_start"):
                return write_json(path, value)
            grant = (value["lobby"]["data"]["load_check"]["attempt_id"], value["prepared_start"]["id"])
            if not blocked:
                # Opening the live destination this way denies Windows delete sharing.
                # Keep it open through the bridge's real atomic replace attempts.
                with path.open("rb") as reader:
                    self.assertNotIn("prepared_start", json.load(reader))
                    try:
                        write_json(path, value)
                    except PermissionError as exc:
                        self.assertIn(exc.winerror, (5, 32, 33))
                        blocked.append(grant)
                        raise
                    self.fail("the held destination allowed the first start publication")
            write_json(path, value)
            if not published:
                published.append(grant)

        with patch("lobby_sync.write_json", new=publish):
            self._connected_local_campaign(host_skip=False)

        self.assertEqual(len(blocked), 1)
        self.assertEqual(published, blocked, "the same start grant must be published after unlocking")
        self.assertEqual(losses, [], "the status file collision must not disconnect either peer")

    def test_opt_in_transfers_both_host_ends_during_local_native_intro(self):
        self._connected_local_campaign(host_skip=True)

    def _connected_local_campaign(self, host_skip):
        class LocalPeer(DirectPeer):
            def forbidden(self, *args):
                raise AssertionError("local new game accessed the old storage path")
            prepare_new_game = revoke_new_game = current_campaign = forbidden
            save_directory = cloud_status = preparation_window_active = forbidden

            def send(self, message):
                if message['type'] in ('cutscene_poll', 'cutscene_reply'):
                    raise AssertionError(f"{self.role!r} used scene control in a local-save campaign")
                if message['type'].startswith('host_skip_') and not host_skip:
                    raise AssertionError("default native playback transmitted a skip")
                super().send(message)

        root = Path(self.enterContext(TemporaryDirectory()))
        wire = [Queue(), Queue()]
        stop, failures, threads = Event(), Queue(), []
        peers = []
        selection = {"scenario": "LEON_A", "difficulty": "NORMAL"}
        for i, role in enumerate((b"H", b"G")):
            data = root / role.decode()
            data.mkdir()
            peers.append(LocalPeer(role, 100+i, None, wire[i], wire[1-i], data))
            if host_skip:
                write_json(data / 're2_coop_host_skip_config.json', {'schema': 1, 'enabled': True})
            write_json(data / 're2_coop_cutscene_peer.json', {
                'schema': 1, 'game_pid': 90+i, 'role': (b'G' if i == 0 else b'H').decode(),
                'attempt_id': 'd'*32, 'local_run_id': 'c'*32, 'at': int(time.time()),
                'peer': {'event': 'evt_20011', 'occurrence': 1, 'phase': 'ended',
                         'vote': 1, 'decision': 'host_skipped'},
            })

        def run(peer):
            setup = LocalHostSaveSession(peer.data, peer, stop)
            run_automatic_bridge(peer.data, peer, "host", "guest", stop=stop, local_saves=True,
                                 save_catalog=SaveCatalog(peer.data / "re2_coop_save_catalog.json"),
                                 prepare_new_campaign=setup.enable_new)

        def engine(peer):
            while not stop.wait(.05):
                try:
                    grant = json.loads((peer.data / "re2_coop_local_session.json").read_bytes())
                except (OSError, ValueError):
                    continue
                binding = {k: grant[k] for k in ("run_id", "game_pid", "local_role")}
                now = int(time.time())
                guard = dict(schema=1, active=True, hooks=26, at=now, protection_active=True,
                             protection=binding, local_role=binding["local_role"], runtime_protection=False,
                             guard_run_id=peer.role.decode(), command_id="", command_error="", load_request_id="",
                             new_game_supported=True, allowed_load_calls=0, denied_loads=0, writes={},
                             in_title=True, has_player=False, title_open=True, busy=False, load_menu_busy=False)
                try:
                    policy = json.loads((peer.data / "re2_coop_save_policy.json").read_bytes())
                except (OSError, ValueError):
                    pass
                else:
                    guard["staged_load"] = {"id":policy["id"], "requested_at":policy["at"]}
                    if peer.native_start.is_set():
                        guard.update(command_id=policy['id'], policy_id=policy['id'], load_request_id=policy['id'],
                                     prepared_load={'new_game': policy['new_game'], 'scope': policy['lobby_load']},
                                     load_phase='loading', load_error='', in_title=False,
                                     load_hold={'phase': 'waiting_for_scene', 'load_request_id': policy['id']})
                write_json(peer.data / "re2_coop_save_guard.json", guard)

        def supervise(function, peer):
            try:
                function(peer)
            except Exception as exc:
                failures.put(exc)
                stop.set()

        def wait(peer, predicate):
            limit = time.monotonic() + 10
            last = None
            while time.monotonic() < limit:
                if not failures.empty():
                    raise failures.get()
                try:
                    last = json.loads((peer.data / "re2_coop_lobby.json").read_bytes())
                except (OSError, ValueError):
                    pass
                if last and predicate(last):
                    return last
                time.sleep(.02)
            self.fail(f"Timed out waiting for {peer.role}: {last}")

        self.enterContext(patch("lobby_sync._packaged_commit", return_value="a"*40))
        self.enterContext(patch("readonly_save_control.SteamPipe", side_effect=lambda pid: peers[pid-100]))
        self.enterContext(patch("campaign_start._confirm_loaded_campaign"))
        for key in ("RETRY_INTERVAL", "LOBBY_INTERVAL", "CHECK_INTERVAL"):
            self.enterContext(patch("steam_pose_bridge."+key, .1))
        try:
            for peer in peers:
                for function in (run, engine):
                    worker = Thread(target=supervise, args=(function,peer))
                    threads.append(worker)
                    worker.start()
            host, guest = peers
            for peer in peers:
                wait(peer, lambda s:s.get("local_saves") and s.get("connected"))
                self.assertFalse((peer.data / 're2_coop_cutscene_peer.json').exists())
            submit(host.data, "prepare-new-campaign", True)
            for peer in peers:
                wait(peer, lambda s:s.get("new_game_supported"))
            submit(host.data, "select-new-game", selection)
            for peer in peers:
                wait(peer, lambda s:s["lobby"]["data"].get("new_game")==selection)
            submit(host.data, "ready", True)
            submit(guest.data, "ready-campaign", True)
            wait(host, lambda s:s.get("campaign_start_ready"))
            submit(host.data, "start-campaign", True)
            attempts = []
            for peer in peers:
                status = wait(peer, lambda s:s.get("prepared_start"))
                policy = json.loads((peer.data/"re2_coop_save_policy.json").read_bytes())
                self.assertEqual(status["prepared_start"]["id"], policy["id"])
                self.assertEqual(policy["protection"]["local_role"], peer.role.decode())
                self.assertEqual(policy["new_game"], selection)
                attempts.append(policy["lobby_load"]["attempt_id"])
            self.assertEqual(*attempts)
            for peer in peers:
                peer.native_start.set()
            if host_skip:
                ends = [{'event': 20011, 'occurrence': 1}, {'event': 10001, 'occurrence': 1}]
                policy = json.loads((host.data / 're2_coop_save_policy.json').read_bytes())
                write_json(host.data / 're2_coop_host_skip_local.json', {
                    'schema': 1, 'game_pid': 100, 'session_id': policy['lobby_load']['session_id'],
                    'attempt_id': attempts[0], 'stage': policy['id'], 'events': ends})
                received = guest.data / 're2_coop_host_skip_peer.json'
                wait(guest, lambda _: received.is_file() and json.loads(received.read_bytes())['events'] == ends)
            for peer in peers:
                wait(peer, lambda s: s['lobby']['data']['load_check'].get('reason') == 'start_window_expired')
                self.assertFalse((peer.data / 're2_coop_cutscene_peer.json').exists())
        finally:
            stop.set()
            for worker in threads:
                worker.join(4)
                self.assertFalse(worker.is_alive())
            if not failures.empty():
                raise failures.get()
