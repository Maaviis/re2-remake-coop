import unittest
from tools.measure_pose_pipeline import simulate


class PipelineMeasurementTests(unittest.TestCase):
    def test_native_poll_removes_receive_gate_without_losing_hash_chain_events(self):
        before = simulate(duration_ms=3000, one_way_ms=40)
        after = simulate(duration_ms=3000, one_way_ms=40, transport_ms=1000 / 60)
        self.assertLess(after['steam_receive_gate_ms']['p95'], before['steam_receive_gate_ms']['p95'])
        self.assertLess(after['snapshot_age_at_bridge_ms']['p95'], before['snapshot_age_at_bridge_ms']['p95'])
        self.assertEqual(after['unrecovered_loss'], 0)
        self.assertGreater(after['injected_duplicate_stale_discards'], 0)

    def test_reliable_reader_stall_is_visible_as_queue_and_age(self):
        normal = simulate(transport_ms=1000 / 60)
        stalled = simulate(transport_ms=1000 / 60, stall_ms=1000, retransmit_every=10)
        self.assertGreater(stalled['snapshot_age_at_bridge_ms']['max'], normal['snapshot_age_at_bridge_ms']['max'])
        self.assertGreater(stalled['queue_max']['native'], normal['queue_max']['native'])
        self.assertLessEqual(stalled['queue_max']['native'], 32)
        self.assertLessEqual(stalled['queue_max']['python_batch'], 4)
        self.assertEqual(stalled['unrecovered_loss'], 0)
        self.assertGreater(stalled['modeled_lost_first_transmissions'], 0)
