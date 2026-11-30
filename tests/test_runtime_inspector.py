import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from tools.runtime_inspector import snapshot


class InspectorTests(unittest.TestCase):
    def setUp(self):
        self.data = Path(self.enterContext(TemporaryDirectory()))

    def write(self, name, value):
        (self.data / f"re2_coop_{name}.json").write_text(json.dumps({"schema": 1, **value}))

    def read(self):
        return snapshot(self.data, 100)["sources"]

    def test_independent_sources_and_expired_partner_pose(self):
        self.write("lobby", {"written_at": 100, "role": "H", "connected": True,
                             "lobby": {"data": {"revision": 7, "host_id": "private"}}})
        self.write("guest_pose", {"written_at": 100, "observed_at": 90, "connected": True,
                                  "pose": {"position": [1, 2, 3]}})
        view = self.read()
        self.assertEqual(view["partner_pose"]["observation"], "expired")
        self.assertNotIn("position", view["partner_pose"])
        self.assertEqual(view["lobby"]["revision"], 7)
        self.assertNotIn("private", json.dumps(view))
        self.assertEqual(view["renderer"], {"state": "missing"})

    def test_malformed_future_and_expired_files(self):
        self.write("observer", {"observed_at": 80, "position": [7, 8, 9]})
        self.write("save_guard", {"at": 102})
        (self.data/"re2_coop_lobby.json").write_bytes(b'{"broken":')
        (self.data/"re2_coop_guest_pose.json").write_bytes(b' ' * 65537)
        view = self.read()
        self.assertEqual(view["local_pose"], {"state": "stale", "age_s": 20})
        self.assertEqual(view["campaign"]["state"], "future")
        self.assertEqual(view["lobby"]["state"], "invalid")
        self.assertEqual(view["partner_pose"]["state"], "invalid")

    def test_visible_preview_is_separate_from_campaign_partner(self):
        self.write("dev_inspector", {"at": 99, "status": "sampled",
                   "preview": {"present": True, "mesh_id": "pl0001", "clip": 160, "frame": 2.5},
                   "partner": {"present": False}, "player": {"mesh_id": "C:/private"}})
        self.write("guest_pose", {"written_at": 100, "observed_at": 98, "connected": True,
                                  "pose": {"position": [1, 0, 2], "motion": {"bank": 3, "id": 4}}})
        view = self.read()
        self.assertEqual(view["renderer"]["preview"]["mesh_id"], "pl0001")
        self.assertFalse(view["renderer"]["partner"]["present"])
        self.assertNotIn("private", json.dumps(view))
        self.assertEqual(view["partner_pose"]["observed_age_s"], 2)
        self.assertEqual(view["partner_pose"]["motion"]["id"], 4)

    def test_camera_root_head_comparison_accepts_only_finite_unit_quaternions(self):
        self.write('dev_inspector', {'at': 100, 'status': 'sampled',
            'camera_rotation': [1, 0, 0, 0], 'received_head_bound': True,
            'received_head_rotation': [0, 0, 0, -1],
            'player': {'present': True, 'root_rotation': [0, 0, 0, 1],
                       'head_rotation': [0, 0, 0, 1]},
            'partner': {'head_rotation': [0, 0, 0, 1]},
            'preview': {'frame': 5, 'head_rotation': [float('nan'), 0, 0, 1],
                        'root_rotation': [0, 0, 0, 2], 'head_rotation_read_error': True}})
        view = self.read()['renderer']
        self.assertEqual(view['camera_rotation'], [1, 0, 0, 0])
        self.assertEqual(view['comparison_deg']['camera_to_player_root'], 180)
        self.assertEqual(view['comparison_deg']['partner_head_to_received'], 0)
        self.assertNotIn('head_rotation', view['preview'])
        self.assertNotIn('root_rotation', view['preview'])
        self.assertEqual(view['preview']['frame'], 5)
        self.assertTrue(view['preview']['head_rotation_read_error'])

    def test_unbound_received_head_is_not_compared(self):
        self.write('dev_inspector', {'at': 100, 'status': 'sampled',
            'received_head_bound': False, 'received_head_rotation': [0, 0, 0, 1],
            'partner': {'head_rotation': [0, 0, 0, 1]}})
        view = self.read()['renderer']
        self.assertNotIn('received_head_rotation', view)
        self.assertNotIn('partner_head_to_received', view['comparison_deg'])

    def test_native_survivors_expose_owner_specific_vital_and_fsm_only(self):
        self.write('dev_inspector', {'at': 100, 'status': 'sampled', 'survivors': {
            'player_matches_renderer': True, 'player': {'pad_kind': 3, 'vital': 0, 'address': 'private'},
            'instances': [{'role': 2, 'survivor_type': 42, 'vital': 2, 'current_player': False,
                           'fsm_layers': [{'bank_type': 8, 'target': 2, 'path': 'private'}]}]}})
        inventory = self.read()['renderer']['survivors']
        self.assertEqual(inventory['player'], {'pad_kind': 3, 'vital': 0})
        self.assertEqual(inventory['instances'][0]['fsm_layers'], [{'bank_type': 8, 'target': 2}])
        self.assertNotIn('private', json.dumps(inventory))

    def test_native_survivors_project_area_and_reject_mistyped_or_pointer_sized_fields(self):
        self.write('dev_inspector', {'at': 100, 'status': 'sampled', 'survivors': {
            'area': {'scenario': 0, 'map': 12, 'area': 4, 'private_id': 'private'},
            'player_matches_renderer': 1, 'registry_count': True,
            'player': {'active_banks': 2**48, 'vital': False, 'fsm_owned': 12, 'pad_kind': 3}}})
        self.assertEqual(self.read()['renderer']['survivors'],
                         {'area': {'scenario': 0, 'map': 12, 'area': 4}, 'player': {'pad_kind': 3}})

    def test_registered_actors_and_saved_contexts_keep_only_bounded_observations(self):
        context = {'survivor_type': 42, 'event_mode': False, 'event_id': 9, 'map': 12}
        self.write('dev_inspector', {'at': 100, 'status': 'sampled', 'survivors': {
            'instances': [{'registered_actor_matches_object': False}],
            'actor_slots': [{'survivor_type': 42, 'present': False, 'address': 'private'}] * 10,
            'actor_contexts': {'active': {'count': 9, 'complete': False, 'truncated': True,
                              'entries': [dict(context, path='private')] * 9},
                               'stash': {'read_error': True}, 'saved': {'count': 2**48, 'complete': None}},
        }})
        data = self.read()['renderer']['survivors']
        self.assertEqual(data['instances'], [{'registered_actor_matches_object': False}])
        self.assertEqual(data['actor_slots'], [{'survivor_type': 42, 'present': False}] * 8)
        self.assertEqual(data['actor_contexts'], {'active': {'count': 9, 'complete': False, 'truncated': True,
                                                            'entries': [context] * 8},
                                                 'stash': {'read_error': True}, 'saved': {}})
