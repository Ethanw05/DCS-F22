"""Requirement-derived control/geometry/collection workflows through actual AG Lua.

New independent common ports only. Native packets/leases and target handoff have
their own rebuilt cases; these cases test complete pilot workflow transitions.
"""
import math
import unittest

from host import Host
from test_ground_radar_packets import ground_host, selected


def tick(h, now=10, dt=0, powered=True, ready=True, fresh=True):
    h.state.time = now
    if fresh:
        mode = h.env.ground.model.mode
        sequence = h.get('F22_AG_NATIVE_SEQUENCE') or 0
        h.seed(dict(F22_AG_GMT_LAST_TIME=now, F22_AG_NATIVE_SEQUENCE=sequence+2,
            F22_AG_NATIVE_MAP=int(mode == 1), F22_AG_NATIVE_SEA=int(mode in (4, 5))))
    return h.env.ground.update(h.env.ground, h.env.pose, now, dt, powered, ready)


def command(h, name, value=1, now=10, powered=True):
    return h.env.ground.command(h.env.ground, name, value, powered, now)


def rf(h, now, jobs, work, sequence, generation=1):
    h.seed(dict(F22_AESA_READY=1, F22_AESA_SEQUENCE=sequence,
        F22_AESA_GENERATION=generation, F22_AESA_TIME=now,
        F22_AESA_SURFACE_DISCOVERY_SEQUENCE=jobs, F22_AESA_SURFACE_DISCOVERY_WORK=work))


class GroundRadarWorkflow(unittest.TestCase):
    def test_mode_specific_range_caps_and_terrain_modes(self):
        h = ground_host(); self.assertTrue(tick(h))
        for name, mode, maximum in (('rws', 1, 160), ('tws', 2, 40),
                ('sea', 4, 80), ('ta', 6, 10), ('agr', 7, 5)):
            command(h, name)
            for _ in range(10): command(h, 'range_up')
            tick(h)
            self.assertEqual(h.get('F22_AG_MODE'), mode)
            self.assertEqual(h.get('F22_AG_RADAR_RANGE_NM'), maximum)
            for _ in range(10): command(h, 'range_down')
            tick(h)
            self.assertEqual(h.get('F22_AG_RADAR_RANGE_NM'), 5)
            if mode in (6, 7):
                command(h, 'exp1'); tick(h)
                self.assertEqual(h.get('F22_AG_EXP_PENDING'), 0)
                self.assertEqual(h.get('F22_AG_CURSOR_SHOW'), 0)
        self.assertEqual(h.get('F22_AG_VIDEO_ENABLE'), 0)
        self.assertEqual(h.get('F22_AG_MAP_VIDEO_SHOW'), 0)

    def test_data_gain_declutter_beam_and_reset_are_independent_of_rf_credit(self):
        h = ground_host(); tick(h)
        command(h, 'declutter'); tick(h)
        self.assertEqual(h.get('F22_AG_DECLUTTER'), 0)
        command(h, 'data'); command(h, 'declutter')
        for _ in range(20): command(h, 'gain_up')
        tick(h)
        self.assertEqual(h.get('F22_AG_DATA'), 1)
        self.assertEqual(h.get('F22_AG_DECLUTTER'), 1)
        self.assertEqual(h.get('F22_AG_GAIN_INDEX'), 9)
        for _ in range(20): command(h, 'gain_down')
        command(h, 'beam'); tick(h)
        self.assertEqual(h.get('F22_AG_GAIN_INDEX'), 1)
        self.assertEqual(h.get('F22_AG_VIDEO_FAN'), 0)
        self.assertEqual(h.get('F22_AG_VIDEO_COLLECTION'), 0)
        erase = h.get('F22_AG_VIDEO_ERASE_SEQUENCE')
        command(h, 'reset'); tick(h)
        self.assertEqual(h.get('F22_AG_GAIN_INDEX'), 5)
        self.assertEqual(h.get('F22_AG_VIDEO_FAN'), 1)
        self.assertEqual(h.get('F22_AG_DECLUTTER'), 0)
        self.assertGreater(h.get('F22_AG_VIDEO_ERASE_SEQUENCE'), erase)

    def test_plan_projection_and_inverse_are_heading_registered_world_metres(self):
        h = Host(); model = h.load('Systems/AG_Radar_Computer.lua').new()
        modes = h.load('Systems/AG_Radar_Modes.lua')
        terrain = h.execute('return {GetHeight=function(n,e)return .001*n+.002*e end}')
        model.range_nm = 20
        for heading in (0, .5, math.radians(179), math.radians(-179)):
            pose = h.lua.table_from(dict(north=1200, east=-700, altitude=3000, heading=heading))
            model.cursor_az, model.cursor_fraction = .2, .6
            point = model.point(model, pose, terrain)
            distance = 20*1852*.6
            self.assertAlmostEqual(point.north, 1200+distance*math.cos(heading+.2), delta=1e-6)
            self.assertAlmostEqual(point.east, -700+distance*math.sin(heading+.2), delta=1e-6)
            self.assertAlmostEqual(point.altitude, .001*point.north+.002*point.east, delta=1e-8)
            x, y = model.project(model, point, pose)
            self.assertAlmostEqual(x, 1.65*.6*math.sin(.2), delta=1e-10)
            self.assertAlmostEqual(y, -.76+1.52*.6*math.cos(.2), delta=1e-10)
            for level in (1, 2, 3):
                view = modes.exp_geometry(pose, point, level)
                self.assertTrue(view.qualified)
                for px, py in ((0, 0), (.4, -.2), (-.4, .3)):
                    expanded = modes.point(view, px, py, terrain)
                    actual = modes.project(expanded, view)
                    self.assertAlmostEqual(actual[0], px, delta=1e-10)
                    self.assertAlmostEqual(actual[1], py, delta=1e-10)

    def test_scan_plan_obeys_physical_cone_and_reports_cursor_coverage(self):
        h = Host(); model = h.load('Systems/AG_Radar_Computer.lua').new()
        for width in (20, 45, 90, 120):
            model.width = width
            for cursor in (-70, -55, 0, 55, 70):
                plan = model.scan_plan(model, math.radians(cursor))
                self.assertLessEqual(abs(plan.az)+plan.half_az, math.pi/3+1e-12)
                expected = abs(math.radians(cursor)-plan.az) <= plan.half_az+1e-9
                self.assertEqual(plan.cursor_covered, expected)

    def test_terrain_failure_rejects_ordinary_and_expanded_points_and_recovers(self):
        h = Host(); model = h.load('Systems/AG_Radar_Computer.lua').new()
        modes = h.load('Systems/AG_Radar_Modes.lua')
        pose = h.lua.table_from(dict(north=0, east=0, altitude=1000, heading=0))
        patch = h.lua.table_from(dict(north=10000, east=0, altitude=0))
        expanded = modes.exp_geometry(pose, patch, 2)
        for body in ('return 0/0', 'return math.huge', 'return -math.huge', "return 'bad'", "error('terrain unavailable')"):
            terrain = h.execute('return {GetHeight=function() '+body+' end}')
            model.exp_view = None
            self.assertIsNone(model.point(model, pose, terrain), body)
            model.exp_view = expanded
            self.assertIsNone(model.point(model, pose, terrain), body)
        healthy = h.execute('return {GetHeight=function()return 12 end}')
        self.assertEqual(model.point(model, pose, healthy).altitude, 12)

    def test_expansion_selection_fast_limits_and_expanded_cursor_recenter(self):
        h = ground_host(); tick(h)
        command(h, 'exp1'); tick(h)
        self.assertEqual(h.get('F22_AG_EXP_PENDING'), 1)
        self.assertEqual(h.get('F22_AG_EXPANSION'), 0)
        self.assertEqual(h.get('F22_AG_CORRAL_SHOW'), 1)
        command(h, 'designate'); tick(h)
        self.assertEqual(h.get('F22_AG_EXPANSION'), 1)
        self.assertEqual(h.get('F22_AG_EXP_PENDING'), 0)
        self.assertEqual(h.get('F22_AG_TRACK_VALID'), 0)
        self.assertEqual(h.get('F22_AG_TRACK_REQUEST_ACTIVE'), 0)
        self.assertEqual(h.get('F22_AG_VIDEO_STABILIZED'), 0)
        current_range = h.get('F22_AG_RADAR_RANGE_NM')
        command(h, 'range_up'); command(h, 'azimuth'); command(h, 'fast'); tick(h)
        self.assertEqual(h.get('F22_AG_RADAR_RANGE_NM'), current_range)
        self.assertEqual(h.get('F22_AG_FAST'), 1)
        self.assertEqual(h.get('F22_AG_VIDEO_COLLECTION'), 0)
        command(h, 'cursor_right'); command(h, 'cursor_up'); tick(h)
        self.assertNotEqual(h.env.ground.model.exp_x, 0)
        self.assertNotEqual(h.env.ground.model.exp_y, 0)
        command(h, 'recenter'); tick(h)
        self.assertEqual(h.env.ground.model.exp_x, 0)
        self.assertEqual(h.env.ground.model.exp_y, 0)
        command(h, 'exp2'); tick(h)
        self.assertEqual(h.get('F22_AG_EXPANSION'), 2)
        self.assertEqual(h.get('F22_AG_VIDEO_STABILIZED'), 1)
        command(h, 'exp3'); tick(h)
        fan = h.get('F22_AG_VIDEO_FAN')
        command(h, 'beam'); tick(h)
        self.assertEqual(h.get('F22_AG_VIDEO_FAN'), fan)
        command(h, 'exp3'); tick(h)
        self.assertEqual(h.get('F22_AG_EXPANSION'), 0)

    def test_preview_is_a_matching_release_owned_coordinate_cue(self):
        h = ground_host(); tick(h); command(h, 'tws'); tick(h)
        command(h, 'designate_begin'); tick(h)
        self.assertEqual(h.get('F22_AG_CURSOR_PREVIEW'), 1)
        self.assertEqual(h.get('F22_AG_TRACK_REQUEST_ACTIVE'), 0)
        retained_north = h.env.ground.pose.north
        h.env.pose.north = 500
        tick(h, 10.1)
        command(h, 'designate_end', now=10.1); tick(h, 10.1)
        self.assertEqual(h.get('F22_AG_CURSOR_PREVIEW'), 0)
        self.assertEqual(h.get('F22_AG_VIDEO_HOLD'), 0)
        self.assertEqual(h.get('F22_AG_TRACK_REQUEST_ACTIVE'), 1)
        self.assertAlmostEqual(h.get('F22_AG_TRACK_REQUEST_NORTH'), retained_north+20*1852*.5, delta=1e-6)
        self.assertEqual(h.get('F22_AG_TRACK_VALID'), 0)
        self.assertEqual(h.get('F22_AG_TRACK_REQUEST_ID'), 0)

    def test_preview_cancel_power_loss_and_release_cannot_replay_consent(self):
        for failure in ('cancel', 'power'):
            h = ground_host(); tick(h); command(h, 'tws'); tick(h)
            command(h, 'designate_begin'); tick(h)
            if failure == 'cancel': command(h, 'preview_cancel')
            else: tick(h, powered=False)
            tick(h)
            command(h, 'designate_end'); tick(h)
            self.assertEqual(h.get('F22_AG_CURSOR_PREVIEW'), 0)
            self.assertEqual(h.get('F22_AG_TRACK_REQUEST_ACTIVE'), 0)
            command(h, 'designate_begin'); command(h, 'designate_end'); tick(h)
            self.assertEqual(h.get('F22_AG_TRACK_REQUEST_ACTIVE'), 1)

    def test_removed_manual_freeze_command_keeps_display_and_rf_live(self):
        h = ground_host(); tick(h)
        origin = h.get('F22_AG_VIDEO_NORTH')
        command(h, 'vertical_span'); tick(h)
        self.assertEqual(h.get('F22_AG_VIDEO_FROZEN'), 0)
        h.env.pose.north = 1000
        rf(h, 10.1, 1, .25, 4)
        tick(h, 10.1)
        self.assertGreater(h.get('F22_AG_VIDEO_NORTH'), origin)
        self.assertEqual(h.get('F22_AG_VIDEO_COLLECTION'), .25)
        self.assertEqual(h.get('F22_AG_RADAR_EMITTING'), 1)

    def test_silent_active_requires_one_completed_volume_and_discards_late_credit(self):
        h = ground_host(); tick(h)
        command(h, 'silent'); tick(h)
        self.assertEqual(h.get('F22_AG_SILENT'), 1)
        self.assertEqual(h.get('F22_AG_RADAR_EMITTING'), 0)
        self.assertEqual(h.get('F22_AG_VIDEO_FROZEN'), 1)
        for index in range(3): tick(h, 10.1+index*.1)
        self.assertEqual(h.get('F22_AG_VIDEO_COLLECTION'), 0)
        command(h, 'active', now=10.3); tick(h, 10.3)
        self.assertEqual(h.get('F22_AG_ACTIVE'), 1)
        rf(h, 10.4, 1, .4, 4); tick(h, 10.4)
        self.assertEqual(h.get('F22_AG_ACTIVE'), 1)
        rf(h, 10.5, 2, .75, 6); tick(h, 10.5)
        self.assertEqual(h.get('F22_AG_ACTIVE'), 1)
        rf(h, 10.6, 3, 1.25, 8); tick(h, 10.6)
        self.assertEqual(h.get('F22_AG_ACTIVE'), 0)
        self.assertEqual(h.get('F22_AG_VIDEO_COLLECTION'), 1)
        self.assertEqual(h.get('F22_AG_RADAR_EMITTING'), 0)
        self.assertEqual(h.get('F22_AG_VIDEO_FROZEN'), 1)
        rf(h, 10.7, 4, 1.5, 10); tick(h, 10.7)
        self.assertEqual(h.get('F22_AG_VIDEO_COLLECTION'), 1)
        command(h, 'active', now=10.7); tick(h, 10.7)
        rf(h, 10.8, 5, 2, 12); tick(h, 10.8)
        self.assertEqual(h.get('F22_AG_VIDEO_COLLECTION'), 1.5)
        self.assertEqual(h.get('F22_AG_ACTIVE'), 1)
        self.assertEqual(h.get('F22_AG_TRACK_VALID'), 0)

    def test_image_reference_identity_blocks_request_until_current_geometry(self):
        h = ground_host(); tick(h)
        h.seed(dict(F22_AG_VIDEO_REFERENCE_SCHEMA=2, F22_AG_VIDEO_REFERENCE_VALID=1,
            F22_AG_VIDEO_REFERENCE_MODE=1, F22_AG_VIDEO_REFERENCE_RANGE_NM=40,
            F22_AG_VIDEO_REFERENCE_EXPANSION=0, F22_AG_VIDEO_REFERENCE_EPOCH=0,
            F22_AG_VIDEO_REFERENCE_NORTH=1000, F22_AG_VIDEO_REFERENCE_ALTITUDE=1000,
            F22_AG_VIDEO_REFERENCE_EAST=2000, F22_AG_VIDEO_REFERENCE_HEADING=.3))
        tick(h)
        command(h, 'acquire'); tick(h)
        self.assertEqual(h.get('F22_AG_TRACK_REQUEST_ACTIVE'), 0)
        h.seed({'F22_AG_VIDEO_REFERENCE_RANGE_NM': 20})
        tick(h, 10.1)
        command(h, 'acquire', now=10.1); tick(h, 10.1)
        self.assertEqual(h.get('F22_AG_TRACK_REQUEST_ACTIVE'), 1)
        self.assertAlmostEqual(h.get('F22_AG_TRACK_REQUEST_NORTH'), 1000+20*1852*.5*math.cos(.3), delta=1e-6)
        self.assertAlmostEqual(h.get('F22_AG_TRACK_REQUEST_EAST'), 2000+20*1852*.5*math.sin(.3), delta=1e-6)

    def test_object_track_survives_search_family_change_but_ranging_cancels(self):
        h = ground_host(); tick(h); command(h, 'acquire'); selected(h, stamp=10); tick(h, 10.1)
        self.assertEqual(h.get('F22_AG_TRACK_VALID'), 1)
        request = h.get('F22_AG_TRACK_REQUEST_SEQUENCE')
        command(h, 'tws', now=10.1); tick(h, 10.2)
        self.assertEqual(h.get('F22_AG_TRACK_ID'), 71)
        self.assertEqual(h.get('F22_AG_TRACK_REQUEST_SEQUENCE'), request)
        self.assertEqual(h.get('F22_AG_MODE'), 3)
        command(h, 'agr', now=10.2); tick(h, 10.2)
        self.assertEqual(h.get('F22_AG_TRACK_REQUEST_ACTIVE'), 0)
        self.assertEqual(h.get('F22_AG_TRACK_VALID'), 0)
        self.assertEqual(h.get('F22_AG_MODE'), 7)

    def test_undesignate_retires_expansion_request_and_correlated_designation(self):
        h = ground_host(); tick(h); command(h, 'acquire'); selected(h); tick(h)
        self.assertEqual(h.get('F22_AG_DESIGNATION_VALID'), 1)
        sequence = h.get('F22_AG_DESIGNATION_SEQUENCE')
        command(h, 'exp2'); tick(h)
        self.assertEqual(h.get('F22_AG_EXPANSION'), 2)
        command(h, 'undesignate'); tick(h)
        self.assertEqual(h.get('F22_AG_TRACK_REQUEST_ACTIVE'), 0)
        self.assertEqual(h.get('F22_AG_TRACK_VALID'), 0)
        self.assertEqual(h.get('F22_AG_DESIGNATION_VALID'), 0)
        self.assertEqual(h.get('F22_AG_EXPANSION'), 0)
        self.assertGreater(h.get('F22_AG_DESIGNATION_SEQUENCE'), sequence)

    def test_checked_mark_is_projected_after_commit_and_raw_coordinates_are_unavailable(self):
        h = ground_host(); tick(h)
        h.seed(dict(HUD_AG_TARGET_VALID=1, HUD_AG_MARK_NORTH=2000, HUD_AG_MARK_ALT=0, HUD_AG_MARK_EAST=1000))
        tick(h)
        self.assertEqual(h.get('F22_AG_MAP_TARGET_VALID'), 0)
        h.seed(dict(F22_AG_TARGET_PACKET_SEQUENCE=2, F22_AG_TARGET_PACKET_SCHEMA=1,
            F22_AG_TARGET_PACKET_EPOCH=1, F22_AG_TARGET_PACKET_TIME=10,
            F22_AG_TARGET_SEQUENCE=1, F22_AG_TARGET_SOURCE=1,
            F22_AG_TARGET_OBSERVATION_KNOWN=0, F22_AG_TARGET_OBSERVATION_TIME=-100,
            F22_AG_TARGET_OBSERVATION_SEQUENCE=0, F22_AG_TARGET_SOURCE_EPOCH=0,
            F22_AG_TARGET_SOURCE_REQUEST=0, F22_AG_TARGET_SOURCE_TYPE=0, F22_AG_TARGET_SOURCE_LIVE=0,
            F22_NAV_TARGET_ACK_SEQUENCE=0, F22_NAV_TARGET_ACK_TARGET_SEQUENCE=0, F22_NAV_TARGET_RESULT=0))
        tick(h)
        self.assertEqual(h.get('F22_AG_MAP_TARGET_VALID'), 1)
        self.assertAlmostEqual(h.get('F22_AG_MAP_TARGET_X'), 1000/(20*1852)*1.65, delta=1e-10)
        self.assertAlmostEqual(h.get('F22_AG_MAP_TARGET_Y'), -.76+(2000-30)/(20*1852)*1.52, delta=1e-10)
        h.seed({'F22_AG_TARGET_PACKET_SEQUENCE': 3}); tick(h)
        self.assertEqual(h.get('F22_AG_MAP_TARGET_VALID'), 0)
        self.assertEqual(h.get('F22_AG_MAP_TARGET_X'), 0)
        h.seed({'F22_AG_TARGET_PACKET_SEQUENCE': 4, 'F22_AG_TARGET_PACKET_TIME': 10.1}); tick(h, 10.1)
        self.assertEqual(h.get('F22_AG_MAP_TARGET_VALID'), 1)
        h.seed({'HUD_AG_MARK_NORTH': 20*1852*5}); tick(h, 10.1)
        self.assertEqual(h.get('F22_AG_MAP_TARGET_VALID'), 0)


if __name__ == '__main__':
    unittest.main()
