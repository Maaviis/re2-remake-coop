"""Wire and file boundaries for the opt-in native host skip."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from lobby_sync import write_json
from protocol import v1


class HostSkipTests(unittest.TestCase):
    def setUp(self):
        self.scope = dict(session_id="a" * 32, request_id="b" * 32, attempt_id="c" * 32,
                          package_commit="d" * 40)
        self.truck = {"event": 20011, "occurrence": 1}
        self.car = {"event": 10001, "occurrence": 1}

    def test_only_host_can_publish_a_scoped_end_and_guest_can_ack(self):
        packet = dict(version=1, type="host_skip_end", role="H", **self.scope, **self.truck)
        self.assertEqual(v1.decode(v1.encode(packet, steam_pose=True), steam_pose=True), packet)
        for patch in ({"role": "G"}, {"attempt_id": "old"}, {"event": 0}, {"occurrence": True},
                      {"type": "host_skip_ack"}):
            with self.subTest(patch=patch), self.assertRaises(v1.ProtocolError):
                v1.encode({**packet, **patch}, steam_pose=True)
        v1.encode({**packet, "role": "G", "type": "host_skip_ack"}, steam_pose=True)

    def test_two_ends_survive_loss_slow_guest_and_duplicate_delivery(self):
        from host_skip_link import HostSkipLink
        root = Path(self.enterContext(TemporaryDirectory()))
        host, guest = [HostSkipLink(root / role, pid, role.encode()) for pid, role in ((1, "H"), (2, "G"))]
        for link in (host, guest):
            link.data.mkdir()
            link.bind(self.scope, True, stage="e" * 32)
        write_json(host.local_file, dict(schema=1, session_id=self.scope["session_id"],
                   attempt_id=self.scope["attempt_id"], stage="e" * 32, game_pid=1,
                   events=[self.truck, self.car]))
        class Wire:
            def __init__(self):
                self.sent = []
            def send(self, message):
                self.sent.append(v1.decode(v1.encode(message, steam_pose=True), steam_pose=True))
        h, g = Wire(), Wire()
        host.tick(h, None, 0, 100)
        self.assertEqual(h.sent[-1]["event"], 20011)
        host.tick(h, None, 2, 102)
        self.assertEqual(h.sent[-1], h.sent[0])
        guest.tick(g, {**h.sent[-1], "attempt_id": "f" * 32}, 2, 102)
        self.assertEqual(g.sent, [])
        guest.tick(g, h.sent[0], 3, 103)
        ack = g.sent[-1]
        self.assertEqual(ack["type"], "host_skip_ack")
        guest.tick(g, h.sent[0], 4, 104)
        self.assertEqual(g.sent[-1], ack)
        host.tick(h, g.sent[-1], 5, 105)
        self.assertEqual(h.sent[-1]["event"], 10001)
        guest.tick(g, h.sent[-1], 6, 106)
        host.tick(h, g.sent[-1], 7, 107)
        import json
        self.assertEqual(json.loads(guest.peer_file.read_bytes())["events"], [self.truck, self.car])
        count = len(h.sent)
        host.tick(h, None, 10, 110)
        self.assertEqual(len(h.sent), count)
        guest.bind({**self.scope, "attempt_id": "f" * 32}, True, stage="9" * 32)
        guest.tick(g, h.sent[-1], 12, 112)
        self.assertNotIn(self.truck, (json.loads(guest.peer_file.read_bytes()).get("events") or [])
                         if guest.peer_file.exists() else [])

    def test_optional_epoch_error_preserves_reliable_queue_and_never_publishes_stale_end(self):
        from host_skip_link import HostSkipLink
        from steam_pose_bridge import SteamPipe
        data = Path(self.enterContext(TemporaryDirectory()))
        guest = HostSkipLink(data, 2, b"G")
        guest.bind(self.scope, True, stage="e" * 32)
        packet = dict(version=1, type="host_skip_end", role="H", **self.scope, **self.truck)
        pipe = SteamPipe(2, batch_reads=True)
        with patch.object(pipe, "request", side_effect=[b"BGepoch001\x00\x03one\x00\x03two", b"E", b"N"]):
            self.assertEqual(pipe.receive(), b"one")
            guest.tick(pipe, packet, 2, 102)
            self.assertFalse(guest.peer_file.exists())
            guest.tick(pipe, None, 3, 103)
            self.assertFalse(guest.peer_file.exists())
            self.assertEqual(pipe.receive(), b"two")
            self.assertIsNone(pipe.receive())
            self.assertIsNone(pipe.epoch)
