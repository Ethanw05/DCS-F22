"""Whole RWR device through the native fusion/display owner, with explicit host ports."""
import unittest

from test_ground_rf_range import receiver, ground


class NativeReceiver(unittest.TestCase):
    def setUp(self):
        self.host = receiver()

    def test_ground_fix_preserves_display_scale_and_never_grants_weapon_range(self):
        h = self.host
        ground(h)
        self.assertEqual(h.get('F22_TACTICAL_01_GEO_VALID'), 1)
        self.assertAlmostEqual(h.get('F22_TACTICAL_01_GEO_N'), 18520, delta=1)
        self.assertEqual(h.get('F22_DEF_OV_01_GEO'), 1)
        self.assertEqual(h.get('F22_DEF_OV_01_RANGED'), 0)
        y, tsd = h.get('F22_DEF_OV_01_Y'), h.get('F22_TSD_GEO_01_Y')
        h.seed(dict(F22_DEF_DISPLAY_RANGE_NM=20, F22_RADAR_RANGE_NM=20))
        ground(h)
        self.assertAlmostEqual(h.get('F22_DEF_OV_01_Y'), 2*y)
        self.assertAlmostEqual(h.get('F22_TSD_GEO_01_Y')+.4, 2*(tsd+.4))
        self.assertEqual(h.get('F22_TACTICAL_01_RANGE_VALID'), 0)
        self.assertEqual(h.get('F22_TACTICAL_01_WEAPON_AUTHORITY'), 0)

    def test_airborne_bearing_and_inspection_commands_reach_native_displays(self):
        h = self.host
        ground(h, general=1)
        self.assertEqual(h.get('F22_TSD_BEARING_TOTAL'), 1)
        self.assertEqual(h.get('F22_TSD_BEARING_SHOWN'), 1)
        self.assertAlmostEqual(h.get('F22_TSD_BEARING_01_X'), 0)
        self.assertAlmostEqual(h.get('F22_TSD_BEARING_01_Y'), -.2)
        self.assertEqual(h.get('F22_TSD_BEARING_01_COUNT'), 1)
        h.env.SetCommand(10908, 1)
        ground(h, general=1)
        self.assertEqual(h.get('F22_DEFENSIVE_DETAIL'), 1)


if __name__ == '__main__':
    unittest.main()
