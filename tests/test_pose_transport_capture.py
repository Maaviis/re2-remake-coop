import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import Mock

from tools.capture_pose_transport import discover_pid, read_metrics


class TransportCaptureTests(unittest.TestCase):
    def test_only_whitelisted_finite_metrics_are_saved(self):
        pipe = Mock()
        pipe.request.return_value = json.dumps({"schema": 1, "connected": True, "rtt_ms": 42,
            "steam_queue_ms": -1, "snapshot_age_ms": float('nan'), "private_id": "secret"}).encode()
        result = read_metrics(pipe)
        self.assertEqual(result['rtt_ms'], 42)
        self.assertIsNone(result['steam_queue_ms'])
        self.assertIsNone(result['snapshot_age_ms'])
        self.assertNotIn('secret', json.dumps(result))
        pipe.request.assert_called_once_with(b'T')
        pipe.receive.assert_not_called()
        pipe.send.assert_not_called()

    def test_old_or_unavailable_plugin_is_explicit_and_never_resets_stream(self):
        for response in (b'E', b'N', b'invalid', b'[]'):
            pipe = Mock()
            pipe.request.return_value = response
            self.assertEqual(read_metrics(pipe)['status'], 'unsupported_or_peer_unavailable')
            pipe.receive.assert_not_called()
            pipe.send.assert_not_called()

    def test_pid_requires_current_native_status(self):
        with TemporaryDirectory() as temp:
            data = Path(temp)
            path = data / 're2_coop_native_peer.json'
            path.write_text(json.dumps({'schema': 1, 'game_pid': 9, 'at': 100}))
            self.assertEqual(discover_pid(data, now=101), 9)
            with self.assertRaises(ValueError):
                discover_pid(data, now=106)
            path.write_text('[]')
            with self.assertRaises(ValueError):
                discover_pid(data, now=101)
