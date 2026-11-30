import unittest

from guest_pose import _pose
from observer import player_proposal
from steam_pose_bridge import _valid_pose


class ObservedBodyTests(unittest.TestCase):
    def test_observed_body_travels_only_with_a_campaign_sample(self):
        sample = dict(run_id='one', sequence=1, observed_at=1000, tdb=70,
                      position=[0, 0, 0], rotation=[0, 0, 0, 1], body_model='pl0010',
                      campaign_attempt_id='1'*32, campaign_area=dict(scenario=0, map=1, area=2))
        value = player_proposal('host', sample)['value']
        self.assertTrue(_valid_pose(value, 1000))
        self.assertEqual(_pose(value)['body_model'], 'pl0010')
        for bad in ('../pl0010', 'pl1070.mdf2', 'PL0010', 'pl9999', True):
            self.assertFalse(_valid_pose(dict(value, body_model=bad), 1000))
        del value['campaign_attempt_id']
        del value['campaign_area']
        self.assertFalse(_valid_pose(value, 1000))
