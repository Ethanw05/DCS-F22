"""Actual SDB solution/display owners and native HUD declarations; no flight claim."""
import math
import unittest

from host import Host
from nav_position_ports import navigation_packet
from test_sdb_integration import SdbCockpit
from test_hud_ground_designation import hud, shown, marker, nav_designate, radar_designate


def solution_host(north=30000, east=600):
    cockpit = SdbCockpit()
    h = cockpit.h
    cockpit.waypoint(north, east)
    h.seed(dict(HUD_POWER=1, EFM_HUD_VALID=1, EFM_HUD_VN=250, EFM_HUD_VU=0,
                EFM_HUD_VE=0, F22_AG_BOMB_ASYNC_SUPPORTED=2))
    h.load('Systems/AG_Ballistic_Computer.lua')
    h.env.post_initialize()
    h.update()
    return cockpit


def native_response(cockpit):
    h = cockpit.h
    request = h.get('F22_AG_BOMB_REQUEST_SEQUENCE')
    stamp = h.get('F22_AG_BOMB_REQUEST_TIME')
    h.state.time += .05
    cockpit.mark_update()
    cockpit.weapon_update()
    h.seed(dict(F22_AG_BOMB_RESPONSE_SEQUENCE=request, F22_AG_BOMB_RESULT_TIME=h.state.time,
                F22_AG_BOMB_NATIVE_VALID=1, F22_AG_BOMB_RESPONSE_SCHEMA=2,
                F22_AG_BOMB_RESPONSE_STATION=4, F22_AG_BOMB_RESPONSE_TYPE3=36,
                F22_AG_BOMB_RESPONSE_TYPE4=902, F22_AG_BOMB_RESPONSE_REQUEST_TIME=stamp,
                F22_AG_BOMB_IMPACT_N=5000, F22_AG_BOMB_IMPACT_U=100,
                F22_AG_BOMB_IMPACT_E=0, F22_AG_BOMB_FALL_TIME=35))
    h.update()


def visible_text(h, nodes):
    return [n['value'] for n in nodes.values() if n['value'] and shown(h, nodes, n['name'])]


class SdbHud(unittest.TestCase):
    def test_target_range_is_available_before_ballistic_result(self):
        h = solution_host().h
        self.assertEqual(h.get('F22_AG_SOLUTION_VALID'), 0)
        self.assertEqual(h.get('HUD_SDB_TARGET_VALID'), 1)
        self.assertAlmostEqual(h.get('HUD_SDB_RANGE_NM'), math.hypot(30000, 600)/1852)
        self.assertEqual(h.get('HUD_SDB_ENVELOPE_VALID'), 0)
        text = visible_text(h, hud(h))
        self.assertIn('WAIT DATA', text)
        self.assertNotIn('IN RANGE', text)

    def test_glide_range_replaces_ballistic_range_tof_and_ccrp_bar(self):
        cockpit = solution_host()
        native_response(cockpit)
        h = cockpit.h
        nodes = hud(h)
        self.assertEqual(h.get('HUD_SDB_ENVELOPE_VALID'), 1)
        self.assertEqual(h.get('F22_AG_AUTO_RELEASE'), 1)
        for name in ['HUD_AG_CCIP_PIPPER', 'HUD_AG_AUTO_ASL', 'HUD_AG_AUTO_RELEASE_CUE']:
            self.assertFalse(shown(h, nodes, name), name)
        for field in ['HUD_AG_CCIP_RANGE_NM', 'HUD_AG_CCIP_TOF_SEC', 'HUD_AG_CCRP_TIME_SEC']:
            for node in nodes.values():
                if node['formats'] and node['element_params'][1] == field:
                    self.assertFalse(shown(h, nodes, node['name']), field)
        self.assertNotIn('HUD_SDB_RANGE_POINTER', nodes)
        self.assertNotIn('HUD_SDB_MAX_TICK', nodes)
        self.assertNotIn('HUD_SDB_MIN_TICK', nodes)
        self.assertIn('SDB AUTO', visible_text(h, nodes))
        self.assertNotIn('IN RANGE', visible_text(h, nodes))
        self.assertNotIn('OUT OF RANGE', visible_text(h, nodes))
        self.assertAlmostEqual(h.get('HUD_SDB_MIN_NM'), h.get('F22_AG_LAR_MIN_M')/1852)
        self.assertAlmostEqual(h.get('HUD_SDB_MAX_NM'), h.get('F22_AG_LAR_MAX_M')/1852)
        self.assertGreater(h.get('HUD_SDB_RANGE_NM'), h.get('HUD_AG_CCIP_RANGE_NM'))

    def test_outside_envelope_is_explicit_without_hiding_target_range(self):
        for north, east in [(90000, 0), (500, 0), (30000, 40000)]:
            cockpit = solution_host(north, east)
            native_response(cockpit)
            h = cockpit.h
            self.assertEqual(h.get('HUD_SDB_ENVELOPE_VALID'), 1)
            self.assertEqual(h.get('F22_AG_AUTO_RELEASE'), 0)
            self.assertEqual(h.get('HUD_SDB_TARGET_VALID'), 1)
            text = visible_text(h, hud(h))
            self.assertIn('TURN TO TARGET' if east else 'OUT OF RANGE', text)
            self.assertNotIn('LAR READY', text)
            nodes = hud(h)
            for field in ['MIN', 'MAX']:
                rows = [n for n in nodes.values() if n['formats'] and
                        n['element_params'][1] == 'HUD_SDB_'+field+'_NM' and shown(h, nodes, n['name'])]
                self.assertEqual(len(rows), 1)
                self.assertAlmostEqual(h.get('HUD_SDB_'+field+'_NM'), h.get('F22_AG_LAR_'+field+'_M')/1852)
            self.assertNotIn('IN RANGE', text)

    def test_invalid_native_response_withdraws_launch_limits(self):
        cockpit = solution_host()
        native_response(cockpit)
        h = cockpit.h
        self.assertEqual(h.get('HUD_SDB_ENVELOPE_VALID'), 1)
        h.state.time += 2
        navigation_packet(h, u=6100)
        cockpit.mark_update()
        cockpit.weapon_update()
        h.seed({'F22_AG_BOMB_NATIVE_VALID': 0})
        h.update()
        self.assertEqual(h.get('HUD_SDB_TARGET_VALID'), 1)
        self.assertEqual(h.get('HUD_SDB_ENVELOPE_VALID'), 0)
        self.assertEqual(h.get('F22_AG_AUTO_RELEASE'), 0)
        h.seed({'MAIN_POWER': 0})
        h.update()
        self.assertEqual(h.get('HUD_SDB_TARGET_VALID'), 0)

    def test_held_release_shows_actual_gate_instead_of_generic_consent(self):
        cockpit = solution_host()
        native_response(cockpit)
        h = cockpit.h
        nodes = hud(h)
        h.seed({'F22_AG_RELEASE_CONSENT': 1})
        for reason, label in [(10, 'OPENING BAY'), (14, 'WAIT GUIDANCE'),
                              (12, 'OUTSIDE LAR'), (0, 'RELEASE ENABLED')]:
            h.seed({'F22_AG_RELEASE_INHIBIT_REASON': reason})
            text = visible_text(h, nodes)
            self.assertIn(label, text)
            self.assertNotIn('CONSENT', text)
            self.assertNotIn('RELEASING', text)
        h.seed({'F22_AG_AUTO_RELEASE': 0, 'F22_AG_LAR_REASON': 0})
        self.assertIn('LEVEL WINGS', visible_text(h, nodes))

    def test_selected_rack_coordinates_own_range_even_when_live_mark_changes(self):
        cockpit = solution_host()
        h = cockpit.h
        cockpit.weapon_command(10987, 1)
        h.seed({'F22_NAV_TARGET_REQUEST_SEQUENCE': 2, 'F22_NAV_TARGET_REQUEST_N': 10000,
                'F22_NAV_TARGET_REQUEST_E': 0})
        cockpit.mark_command(10843, 1)
        cockpit.mark_command(10843, 0)
        cockpit.mark_update()
        cockpit.weapon_update()
        h.update()
        self.assertAlmostEqual(h.get('HUD_SDB_RANGE_NM'), math.hypot(30000, 600)/1852)
        self.assertLess(h.get('HUD_AG_TGT_RANGE_NM'), 10)

    def test_sdb_page_is_exclusive_and_unguided_and_jdam_keep_their_cues(self):
        cockpit = solution_host()
        native_response(cockpit)
        h = cockpit.h
        nodes = hud(h)
        for profile, submode in [(0, 2), (0, 3), (1, 3), (2, 1)]:
            h.seed({'F22_AG_GUIDANCE_PROFILE': profile, 'HUD_AG_SUBMODE': submode})
            self.assertFalse(shown(h, nodes, 'HUD_SDB'))
            if submode == 3:
                self.assertEqual(shown(h, nodes, 'HUD_AG_AUTO_RELEASE_CUE'), profile == 0)

    def test_presentation_of_range_limits_does_not_grant_release(self):
        h = Host()
        module = h.load('Systems/SDB_HUD.lua')
        solution = h.load('Systems/SDB_Delivery.lua').guided(
            h.lua.table_from(dict(n=0, u=6100, e=0)),
            h.lua.table_from(dict(n=30000, u=100, e=0)), 250, 0, 0)
        put = lambda k, v: h.seed({k: v})
        module.envelope(put, solution, math.radians(35))
        self.assertEqual(h.get('HUD_SDB_ENVELOPE_VALID'), 1)
        self.assertIsNone(h.get('F22_AG_AUTO_RELEASE'))
        for field in ['range', 'minimum', 'maximum']:
            for value in [float('nan'), float('inf'), -1]:
                original = solution[field]
                module.clear(put)
                solution[field] = value
                module.envelope(put, solution, 0)
                self.assertEqual(h.get('HUD_SDB_ENVELOPE_VALID'), 0)
                solution[field] = original


class GroundEdgePlacement(unittest.TestCase):
    def test_square_fits_actual_glass_in_every_direction(self):
        h = Host()
        glass = h.load('HUD/glass.lua')
        project = h.load('Systems/HUD_Designation_Projection.lua').new(glass, h.load('HUD/geometry.lua'))
        polygon = [(v[3]/(v[1]-.247411), (v[2]+.067882)/(v[1]-.247411))
                   for i, v in glass.vertices.items() if i >= 3]

        def inside(x, y):
            crossings = 0
            for a, b in zip(polygon, polygon[1:]+polygon[:1]):
                if (a[1] > y) != (b[1] > y):
                    if x < (b[0]-a[0])*(y-a[1])/(b[1]-a[1])+a[0]:
                        crossings += 1
            return crossings % 2 == 1

        for forward in [-1, .01]:
            for degrees in range(0, 360, 5):
                right, up = math.sin(math.radians(degrees)), math.cos(math.radians(degrees))
                cue = project(math.atan2(right, forward), math.atan2(up, math.hypot(forward, right)))
                self.assertFalse(cue.visible)
                # Square half-width 12.5 mrad plus stroke.
                offsets = [(x, y) for x in [-.013, .013] for y in [-.013, .013]]
                for x, y in offsets:
                    self.assertTrue(inside(cue.arrow_x+x, cue.arrow_y+y), (forward, degrees, x, y))

    def test_edge_uses_glass_extent_instead_of_old_central_rectangle(self):
        h = marker()
        nav_designate(h, 1000)
        self.assertLess(h.get('HUD_AG_EDGE_Y'), -.24)
        h = marker()
        radar_designate(h, 1000, 10000, 1000)
        self.assertGreater(h.get('HUD_AG_EDGE_X'), .13)
        h = marker()
        radar_designate(h, 1000, 0, 10000)
        self.assertGreater(h.get('HUD_AG_EDGE_Y'), .08)

    def test_plain_edge_square_has_no_direction_pointer_or_aft_label(self):
        for north, east in [(1000, 10000), (1000, -10000), (-1000, 10000)]:
            h = marker()
            radar_designate(h, north, east, 1000)
            nodes = hud(h)
            self.assertTrue(shown(h, nodes, 'HUD_GROUND_TARGET_EDGE'))
            self.assertNotIn('HUD_GROUND_TARGET_DIRECTION', nodes)
            self.assertNotIn('TGT AFT', visible_text(h, nodes))

    def test_lower_combiner_conformal_point_is_no_longer_prematurely_clamped(self):
        h = marker()
        nav_designate(h, 5000)
        self.assertEqual(h.get('HUD_AG_CUE_VALID'), 1)
        self.assertEqual(h.get('HUD_AG_EDGE_VALID'), 0)
        self.assertAlmostEqual(h.get('HUD_AG_TGT_Y_SLOPE'), -.2)


if __name__ == '__main__':
    unittest.main()
