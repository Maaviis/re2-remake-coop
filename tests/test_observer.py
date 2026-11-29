from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
import json
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from observer import forward_sample, read_sample
from sync_model import Host, Replica
from wire import Server, receive, send


ROOT = Path(__file__).resolve().parents[1] / "bridge"
SAMPLE = {"schema": 1, "source": "re2", "run_id": "game-run-1", "tdb": 70,
          "sequence": 3, "position": [1.0, 2.0, 3.0], "rotation": [0.0, 0.0, 0.0, 1.0]}


@contextmanager
def running_server(protocol_version=0):
    with Server(("127.0.0.1", 0), protocol_version=protocol_version) as server:
        thread = threading.Thread(target=server.serve_forever, kwargs={"poll_interval": 0.02})
        thread.start()
        try:
            yield server
        finally:
            server.shutdown()
            thread.join(timeout=2)


class ObserverTests(unittest.TestCase):
    def test_motion_list_is_preserved_from_observation_to_host(self):
        from observer import valid_motion

        # Synthetic protocol fixture; this is not evidence of an in-game resource.
        motion = {"bank": 1000, "id": 230, "name": "pl00_0230_KFF_Jog_LCycle_Loop",
                  "frame": 30.0, "end_frame": 80.0, "bank_type": 0x80000004,
                  "list": "sectionroot/animation/player/pl10/motion/test_guest_run.motlist"}
        self.assertTrue(valid_motion(motion))
        with patch.object(Path, "read_text", return_value=json.dumps({**SAMPLE, "motion": motion})):
            parsed = read_sample("observer.json")
        self.assertEqual(parsed["motion"], motion)
        with running_server(1) as server:
            forward_sample(server.server_address[1], "leon", parsed, protocol_version=1)
            self.assertEqual(server.host_state.state["players"]["leon"]["motion"], motion)

    def test_motion_list_only_accepts_canonical_player_resources_up_to_240_characters(self):
        from observer import valid_motion

        motion = {"bank": 1000, "id": 230, "name": "jog", "frame": 0,
                  "end_frame": 80, "bank_type": 0xffffffff}
        prefix = "sectionroot/animation/player/"
        bounded = prefix + "pl00/" + "a" * 198 + ".motlist"
        self.assertEqual(len(bounded), 240)
        for path in (prefix + "pl00/jog.motlist", prefix + "pl10/body/jog_01.motlist",
                     prefix + "common/a/b/c_1.motlist", bounded):
            with self.subTest(path=path):
                self.assertTrue(valid_motion({**motion, "list": path}))
        for path in (bounded + "a", prefix + "pl00/" + "a" * 199 + ".motlist",
                     None, True, 1, [], "", prefix + "pl20/jog.motlist",
                     prefix + "pl00/.motlist", prefix + "pl00/jog.motlist.85",
                     prefix + "pl00/jog.MOTLIST", prefix + "pl00/Jog.motlist",
                     prefix + "pl00/../jog.motlist", prefix + "pl00//jog.motlist",
                     prefix + "pl00/a./jog.motlist", prefix + "pl00/a-b/jog.motlist",
                     prefix + "pl00/jög.motlist", prefix + "pl00/jog.motlist\n",
                     "/" + prefix + "pl00/jog.motlist", "C:/" + prefix + "pl00/jog.motlist",
                     "natives/stm/" + prefix + "pl00/jog.motlist",
                     "stm/" + prefix + "pl00/jog.motlist",
                     prefix + "pl00\\jog.motlist", prefix + "pl00/jog:1.motlist"):
            with self.subTest(path=path):
                self.assertFalse(valid_motion({**motion, "list": path}))

    def test_motion_list_requires_valid_bank_type_and_keeps_existing_metadata_guards(self):
        from observer import valid_motion

        motion = {"bank": 1000, "id": 230, "name": "jog", "frame": 0, "end_frame": 80,
                  "list": "sectionroot/animation/player/pl00/jog.motlist"}
        self.assertFalse(valid_motion(motion))
        for bank_type in (None, True, -1, 0x100000000, 4.5, "4"):
            self.assertFalse(valid_motion({**motion, "bank_type": bank_type}))
        scoped = {**motion, "bank_type": 0}
        for invalid in ({"extra": 1}, {"bank": True}, {"id": -1}, {"name": "bad\nname"},
                        {"frame": float("nan")}, {"end_frame": float("inf")}, {"frame": 81}):
            with self.subTest(invalid=invalid):
                self.assertFalse(valid_motion({**scoped, **invalid}))

    def test_head_rotation_requires_campaign_scope_and_a_finite_unit_quaternion(self):
        sample = {**SAMPLE, "available": True, "observed_at": 100, "campaign_attempt_id": "a" * 32,
                  "campaign_area": {"scenario": 1, "map": 112, "area": 5}, "head_rotation": [0, .6, 0, .8]}
        with patch.object(Path, "read_text", return_value=json.dumps(sample)):
            self.assertEqual(read_sample("observer.json")["head_rotation"], [0, .6, 0, .8])
        for rotation in ([0, 0, 0, 0], [0, 0, 0, 2], [0, True, 0, 1], [0, 0, 1],
                         [0, float("nan"), 0, 1], [0, float("inf"), 0, 1]):
            with self.subTest(rotation=rotation), patch.object(Path, "read_text",
                    return_value=json.dumps({**sample, "head_rotation": rotation})):
                with self.assertRaisesRegex(ValueError, "head rotation"):
                    read_sample("observer.json")
        sample.pop("campaign_area")
        with patch.object(Path, "read_text", return_value=json.dumps(sample)):
            with self.assertRaisesRegex(ValueError, "head rotation"):
                read_sample("observer.json")

    def test_campaign_scope_is_validated_only_on_a_present_pose(self):
        sample = {**SAMPLE, "available": True, "observed_at": 100, "campaign_attempt_id": "a" * 32}
        with patch.object(Path, "read_text", return_value=json.dumps(sample)):
            self.assertEqual(read_sample("observer.json"), sample)
        for invalid in ({"campaign_attempt_id": "a" * 33}, {"campaign_attempt_id": None},
                        {"available": False, "position": None, "rotation": None}):
            with self.subTest(invalid=invalid), patch.object(Path, "read_text",
                                                             return_value=json.dumps({**sample, **invalid})):
                with self.assertRaisesRegex(ValueError, "invalid campaign attempt"):
                    read_sample("observer.json")

    def test_campaign_area_requires_a_scoped_pose_and_exact_native_ids(self):
        sample = {**SAMPLE, "available": True, "observed_at": 100, "campaign_attempt_id": "a" * 32,
                  "campaign_area": {"scenario": 1, "map": 112, "area": 5}}
        with patch.object(Path, "read_text", return_value=json.dumps(sample)):
            self.assertEqual(read_sample("observer.json"), sample)
        for area in ({"scenario": 4, "map": 112, "area": 5}, {"scenario": 1, "map": -1, "area": 5},
                     {"scenario": 1, "map": 112, "area": True}, {"scenario": 1, "map": 112, "area": 5, "extra": 0}):
            with patch.object(Path, "read_text", return_value=json.dumps({**sample, "campaign_area": area})):
                with self.assertRaisesRegex(ValueError, "invalid campaign area"):
                    read_sample("observer.json")
        sample.pop("campaign_attempt_id")
        with patch.object(Path, "read_text", return_value=json.dumps(sample)):
            with self.assertRaisesRegex(ValueError, "invalid campaign area"):
                read_sample("observer.json")

    def test_valid_motion_reaches_the_host_and_rejects_invalid_metadata(self):
        motion = {"bank": 1, "id": 160, "name": "pl00_0160_OFF_Gazing_Idle_F_Loop",
                  "frame": 10.5, "end_frame": 1100.0}
        sample = {**SAMPLE, "motion": motion}
        with patch.object(Path, "read_text", return_value=json.dumps(sample)):
            parsed = read_sample("observer.json")
        with running_server(1) as server:
            forward_sample(server.server_address[1], "leon", parsed, protocol_version=1)
            self.assertEqual(server.host_state.state["players"]["leon"]["motion"], motion)
        for invalid in ({**motion, "frame": float("nan")},
                        {**motion, "name": "bad\nname"},
                        {**motion, "bank": True},
                        {**motion, "frame": 1101}):
            with (self.subTest(invalid=invalid),
                  patch.object(Path, "read_text", return_value=json.dumps({**SAMPLE, "motion": invalid})),
                  self.assertRaisesRegex(ValueError, "invalid motion")):
                read_sample("observer.json")

    def test_scoped_motion_bank_type_survives_forwarding_as_an_unsigned_integer(self):
        motion = {"bank": 1000, "id": 160, "name": "pl00_0160_OLF_Gazing_Idle_F_Loop",
                  "frame": 10.5, "end_frame": 2560.0, "bank_type": 0x80000004}
        sample = {**SAMPLE, "available": True, "observed_at": int(time.time()),
                  "campaign_attempt_id": "a" * 32, "motion": motion}
        with patch.object(Path, "read_text", return_value=json.dumps(sample)):
            parsed = read_sample("observer.json")
        with running_server(1) as server:
            forward_sample(server.server_address[1], "leon", parsed, protocol_version=1)
            self.assertEqual(server.host_state.state["players"]["leon"]["motion"], motion)
        for invalid in (None, True, -1, 0x100000000, 4.5, "4"):
            invalid_sample = {**sample, "motion": {**motion, "bank_type": invalid}}
            with (self.subTest(invalid=invalid),
                  patch.object(Path, "read_text", return_value=json.dumps(invalid_sample)),
                  self.assertRaisesRegex(ValueError, "invalid motion")):
                read_sample("observer.json")

    def test_rejects_invalid_presence_metadata(self):
        for extra in ({"available": True, "observed_at": 10**400},
                      {"available": True, "observed_at": True}, {"available": True},
                      {"observed_at": 100}, {"available": False, "observed_at": 100}):
            with (self.subTest(extra=extra),
                  patch.object(Path, "read_text", return_value=json.dumps({**SAMPLE, **extra})),
                  self.assertRaisesRegex(ValueError, "observer presence|contains a pose")):
                read_sample("observer.json")

    def test_unavailable_observation_reaches_a_connected_guest(self):
        with running_server(1) as server, tempfile.TemporaryDirectory() as work:
            path = Path(work) / "observer.json"
            now = int(time.time())
            initial = {**SAMPLE, "available": True, "observed_at": now}
            path.write_text(json.dumps(initial), encoding="utf-8")
            port = server.server_address[1]
            forward_sample(port, "claire", read_sample(path), protocol_version=1)
            replica = Replica()
            replica.restore(server.host_state.snapshot())
            self.assertEqual(replica.state["players"]["claire"]["observed_at"], now)
            path.write_text(json.dumps({
                "schema": 1, "source": "re2", "run_id": SAMPLE["run_id"], "tdb": 70,
                "sequence": 4, "available": False, "observed_at": now,
            }), encoding="utf-8")
            event = forward_sample(port, "claire", read_sample(path), protocol_version=1)
            self.assertTrue(replica.apply(event))
            self.assertIsNone(replica.state["players"]["claire"]["position"])
            self.assertEqual(replica.snapshot(), server.host_state.snapshot())

    def test_matching_event_received_after_deadline_is_not_acknowledged(self):
        host, replica = Host(), Replica()
        replica.restore(host.snapshot())
        value = {"position": SAMPLE["position"], "rotation": SAMPLE["rotation"], "tdb": 70,
                 "observer_sequence": SAMPLE["sequence"], "observer_run_id": SAMPLE["run_id"]}
        event = host.emit("player", "claire", value)
        with (patch("observer.socket.create_connection"),
              patch("observer.join_replica", return_value=replica),
              patch("observer.receive", return_value={"type": "event", "data": event}),
              patch("observer.time.monotonic", side_effect=[0, 0, 6])):
            with self.assertRaisesRegex(TimeoutError, "did not acknowledge"):
                forward_sample(0, "claire", SAMPLE)

    def test_waits_for_its_own_verified_event_after_unrelated_broadcast(self):
        for version in (0, 1):
            with self.subTest(version=version):
                self._exercise_interleaved_reply(version)

    def _exercise_interleaved_reply(self, version):
        host = Host()
        peer, client_socket = socket.socketpair()
        with peer, client_socket, ThreadPoolExecutor(max_workers=1) as executor:
            peer.settimeout(2)
            client_socket.settimeout(2)

            def serve():
                with peer.makefile("rwb") as stream:
                    if version:
                        send(stream, {"type": "hello"}, protocol_version=version)
                        self.assertEqual(receive(stream, protocol_version=version)["type"], "hello")
                    send(stream, {"type": "snapshot", "data": host.snapshot()},
                         protocol_version=version)
                    request = receive(stream, protocol_version=version)
                    unrelated = host.emit("player", "leon", request["value"])
                    older = host.emit("player", "claire", {**request["value"], "observer_sequence": 2})
                    numeric_alias = host.emit("player", "claire", {
                        **request["value"], "position": [1, 2, 3],
                    })
                    own = host.emit("player", "claire", request["value"])
                    for event in (unrelated, older, numeric_alias, own):
                        send(stream, {"type": "event", "data": event}, protocol_version=version)

            host_task = executor.submit(serve)
            with patch("observer.socket.create_connection", return_value=client_socket):
                acknowledged = forward_sample(0, "claire", SAMPLE, protocol_version=version)
            host_task.result(timeout=3)
            self.assertEqual(acknowledged["target"], "claire")
            self.assertEqual(acknowledged["sequence"], 4)

    def test_v1_file_sample_reaches_a_connected_guest_process(self):
        with running_server(1) as server, tempfile.TemporaryDirectory() as work:
            port = str(server.server_address[1])
            guest = subprocess.Popen(
                [sys.executable, str(ROOT / "wire.py"), "client", "--port", port,
                 "--listen", "--events", "2", "--protocol-version", "1"],
                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
            )
            try:
                # The guest emits READY only after receiving and verifying its initial snapshot.
                with ThreadPoolExecutor(max_workers=1) as executor:
                    ready = executor.submit(guest.stdout.readline)
                    try:
                        self.assertEqual(ready.result(timeout=5).strip(), "READY")
                    finally:
                        if not ready.done():
                            guest.terminate()

                sample_path = Path(work) / "re2_coop_observer.json"
                rotated = {**SAMPLE, "sequence": 4, "rotation": [0.0, 0.6, 0.0, 0.8]}
                for expected_sequence, sample in enumerate((SAMPLE, rotated), 1):
                    sample_path.write_text(json.dumps(sample), encoding="utf-8")
                    run = subprocess.run(
                        [sys.executable, str(ROOT / "observer.py"), "--file", str(sample_path),
                         "--port", port, "--player-id", "claire", "--protocol-version", "1", "--once"],
                        capture_output=True, text=True, timeout=8,
                    )
                    self.assertEqual(run.returncode, 0, run.stderr)
                    self.assertEqual(json.loads(run.stdout)["host_sequence"], expected_sequence)

                output, error = guest.communicate(timeout=5)
                self.assertEqual(guest.returncode, 0, error)
                snapshot = json.loads(output)
                self.assertEqual(snapshot, server.host_state.snapshot())
                self.assertEqual(snapshot["state"]["players"]["claire"]["position"], rotated["position"])
                self.assertEqual(snapshot["state"]["players"]["claire"]["rotation"], rotated["rotation"])
            finally:
                if guest.poll() is None:
                    guest.terminate()
                guest.communicate(timeout=5)

    def test_reframework_sample_reaches_host(self):
        sample = {"schema": 1, "source": "re2", "run_id": "game-run-1", "tdb": 70, "sequence": 3,
                  "position": [1.0, 2.0, 3.0], "rotation": [0.0, 0.0, 0.0, 1.0]}
        with patch.object(Path, "read_text", return_value=json.dumps(sample)):
            parsed = read_sample(Path("observer.json"))
        with running_server() as server:
            event = forward_sample(server.server_address[1], "claire", parsed)
            self.assertEqual(event["sequence"], 1)
            self.assertEqual(server.host_state.state["players"]["claire"]["position"],
                             [1.0, 2.0, 3.0])
            self.assertEqual(server.host_state.state["players"]["claire"]["observer_run_id"],
                             "game-run-1")
            turned = {**parsed, "sequence": 4, "rotation": [0.0, 0.6, 0.0, 0.8]}
            event = forward_sample(server.server_address[1], "claire", turned)
            self.assertEqual(event["sequence"], 2)
            player = server.host_state.state["players"]["claire"]
            self.assertEqual(player["position"], [1.0, 2.0, 3.0])
            self.assertEqual(player["rotation"], [0.0, 0.6, 0.0, 0.8])

    def test_invalid_position_is_rejected(self):
        sample = {"schema": 1, "source": "re2", "run_id": "game-run-1", "sequence": 1,
                  "position": [float("nan"), 0, 0], "rotation": [0, 0, 0, 1]}
        with patch.object(Path, "read_text", return_value=json.dumps(sample)):
            with self.assertRaisesRegex(ValueError, "invalid position"):
                read_sample(Path("observer.json"))

    def test_missing_run_id_is_rejected(self):
        sample = {"schema": 1, "source": "re2", "sequence": 1,
                  "position": [0, 0, 0], "rotation": [0, 0, 0, 1]}
        with patch.object(Path, "read_text", return_value=json.dumps(sample)):
            with self.assertRaisesRegex(ValueError, "run id required"):
                read_sample(Path("observer.json"))


if __name__ == "__main__":
    unittest.main()
