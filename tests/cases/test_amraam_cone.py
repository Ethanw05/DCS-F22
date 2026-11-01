"""Nominal stock VISUAL search angle projected through the production HUD."""
import math
import unittest

from test_amraam_workflow import hud_state
from test_hud_ground_designation import hud, marker, shown


class AmraamCone(unittest.TestCase):
    def test_native_ring_has_seven_and_a_half_degree_half_angle(self):
        h = marker()
        h.seed(hud_state(F22_MRM_VISUAL=1, F22_MRM_VISUAL_PROFILE=1))
        nodes = hud(h)
        center = nodes['HUD_AAM_VISUAL_REFERENCE']['init_pos']
        self.assertAlmostEqual(center[1], 0)
        self.assertAlmostEqual(center[2], 40)  # Existing collimator FRL compensation, mrad.
        segments = [n for n in nodes.values()
                    if str(n['parent_element']).startswith('HUD_AAM_VISUAL_PROFILE_')
                    and n['kind'] == 'ceMeshPoly' and shown(h, nodes, n['name'])]
        self.assertGreater(len(segments), 16)
        for node in segments:
            vertices = node['vertices']
            # Recover centerline ends from the two edges of the actual native mesh.
            for first, second in ((1, 4), (2, 3)):
                x = (vertices[first][1] + vertices[second][1]) / 2
                y = (vertices[first][2] + vertices[second][2]) / 2
                self.assertAlmostEqual(math.degrees(math.atan(math.hypot(x, y) / 1000)), 7.5)

    def test_ring_clears_flight_dials_and_only_appears_in_powered_visual_mode(self):
        h = marker()
        h.seed(hud_state(F22_MRM_VISUAL=1, F22_MRM_VISUAL_PROFILE=1))
        nodes = hud(h)
        self.assertTrue(shown(h, nodes, 'HUD_AAM_VISUAL_REFERENCE'))
        for node in nodes.values():
            if not str(node['parent_element']).startswith('HUD_AAM_VISUAL_PROFILE_') or node['kind'] != 'ceMeshPoly':
                continue
            vertices = list(node['vertices'].values())
            for sign in (-1, 1):
                xs = [sign * v[1] / 220 for v in vertices]
                ys = [(v[2] + 40) / 220 for v in vertices]
                self.assertFalse(max(xs) > .45 and min(xs) < .82
                                 and min(ys) < .21 and max(ys) > -.15)
        for field, value in (('F22_MRM_VISUAL', 0), ('HUD_POWER', 0), ('HUD_MODE', 3)):
            h.seed(hud_state(F22_MRM_VISUAL=1))
            h.seed({field: value})
            self.assertFalse(shown(h, nodes, 'HUD_AAM_VISUAL_REFERENCE'))

    def test_profiles_select_exactly_one_circle_and_wide_label(self):
        h = marker()
        h.seed(hud_state(F22_MRM_VISUAL=1))
        nodes = hud(h)
        for profile in (0, 1, 2):
            h.seed({'F22_MRM_VISUAL_PROFILE': profile})
            for supported in (1, 2):
                self.assertEqual(shown(h, nodes, 'HUD_AAM_VISUAL_PROFILE_' + str(supported)), profile == supported)
            self.assertEqual(shown(h, nodes, 'HUD_AAM_VISUAL_WIDE'), profile == 2)


if __name__ == '__main__':
    unittest.main()
