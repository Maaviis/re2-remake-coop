import copy
import unittest

from guest_pose import _pose
from observer import player_proposal
from steam_pose_bridge import _valid_pose


class HeldPoseTests(unittest.TestCase):
    def setUp(self):
        self.part = dict(joint='l_weapon', p=[0, 0, 0], q=[0, 0, 0, 1], s=[1, 1, 1], lit=True)
        self.sample = dict(run_id='one', sequence=1, observed_at=1000, tdb=70,
                           position=[0, 0, 0], rotation=[0, 0, 0, 1],
                           campaign_attempt_id='1'*32, campaign_area=dict(scenario=0, map=1, area=2),
                           equipment=dict(flashlight=self.part))

    def test_flashlight_travels_in_both_roles_and_holster_clears_it(self):
        for role in ('host', 'guest'):
            value = player_proposal(role, self.sample)['value']
            self.assertTrue(_valid_pose(value, 1000))
            self.assertEqual(_pose(value)['equipment'], self.sample['equipment'])
            value.pop('equipment')
            self.assertNotIn('equipment', _pose(value))
            value.pop('campaign_area')
            value['equipment'] = self.sample['equipment']
            self.assertFalse(_valid_pose(value, 1000))

    def test_only_known_slots_and_bounded_attachment_values(self):
        value = player_proposal('guest', self.sample)['value']
        for field, bad in [('q', [0,0,0,0]), ('s', [1,1,9]), ('p', [True,0,0]),
                           ('joint','head'), ('lit',1), ('resource','custom.mesh')]:
            bad_value = copy.deepcopy(value)
            bad_value['equipment']['flashlight'][field] = bad
            self.assertFalse(_valid_pose(bad_value, 1000), field)
        weapon = dict(self.part)
        weapon.pop('lit')
        self.assertTrue(_valid_pose(dict(value, equipment={'weapon': weapon}), 1000))
        self.assertFalse(_valid_pose(dict(value, equipment={'other': weapon}), 1000))
