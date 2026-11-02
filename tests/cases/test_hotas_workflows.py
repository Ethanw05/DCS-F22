"""Pilot intent across actual command, radar, ground-view and input owners."""
import unittest

from test_hotas_names import combat_host, events
from test_radar_hat import hat_host, press, ground_host


class HotasWorkflows(unittest.TestCase):
    def test_amraam_bvr_targets_instead_of_entering_acm(self):
        h = hat_host()
        press(h, 10730)
        h.env.SetCommand(10742, 2)
        for command in (10700, 10702, 10701):
            press(h, command)
            h.env.radar_update()
            self.assertEqual(h.get('HUD_MODE'), 2)
            self.assertEqual(h.get('F22_ACM_MODE'), 0)
        h.env.SetCommand(10701, 16.375)
        for _ in range(55): h.update()
        h.env.SetCommand(10701, 16.25)
        h.env.radar_update()
        self.assertEqual(h.get('F22_RADAR_MODE_CODE'), 3)

    def test_tms_designates_in_nav_and_bvr_and_iff_is_not_maddog(self):
        for mode in (1, 2):
            h = combat_host(mode)
            press(h, 10700)
            self.assertIn((14, 10606, 1), events(h))
            self.assertNotIn((14, 10605, 1), events(h))
            press(h, 10703)
            self.assertIn((14, 10619, 1), events(h))
            self.assertFalse(any(e[1] == 10814 for e in events(h)))
        h = combat_host(2)
        press(h, 10748)
        self.assertEqual(events(h), [(4, 10814, 1), (4, 10814, 0)])

    def test_dms_never_designates_ground_and_tms_releases_preview(self):
        h = combat_host(7)
        press(h, 10706)
        self.assertEqual(events(h), [])
        h.env.SetCommand(10742, 2)
        h.env.SetCommand(10700, 16.375)
        self.assertEqual(events(h), [(14, 10637, 1)])
        h.env.SetCommand(10700, 16.25)
        self.assertEqual(events(h)[-1], (14, 10633, 1))
        h.env.SetCommand(10700, 16.375)
        press(h, 10705)
        h.env.SetCommand(10700, 16.25)
        self.assertEqual(events(h)[-1], (14, 10636, 1))

    def test_focus_and_power_cancel_delayed_tms_actions(self):
        for change in ('focus', 'power', 'page', 'mode'):
            h = combat_host(2)
            h.env.SetCommand(10701, 16.375)
            if change == 'focus': h.env.SetCommand(10742, 4)
            elif change == 'page':
                h.seed({'F22_PMFD_FORMAT': 13}); h.update(); h.seed({'F22_PMFD_FORMAT': 1})
            elif change == 'mode':
                h.seed({'HUD_MODE': 7}); h.update()
            else:
                h.seed({'MAIN_POWER': 0}); h.update(); h.seed({'MAIN_POWER': 1})
            for _ in range(60): h.update()
            h.env.SetCommand(10701, 16.25)
            self.assertEqual(events(h), [])

    def test_zoom_keeps_range_selection_and_target_while_range_is_independent(self):
        h = hat_host()
        before = h.get('F22_RADAR_RANGE_NM')
        for _ in range(7): press(h, 10749)
        h.env.radar_update()
        self.assertEqual(h.get('F22_RADAR_ZOOM'), 32)
        self.assertEqual(h.get('F22_RADAR_RANGE_NM') * h.get('F22_RADAR_ZOOM'), before)
        press(h, 10750); h.env.radar_update()
        self.assertEqual(h.get('F22_RADAR_ZOOM'), 16)
        press(h, 10751); h.env.radar_update()
        self.assertEqual(h.get('F22_RADAR_ZOOM'), 1)
        press(h, 10726); h.env.radar_update()
        self.assertGreater(h.get('F22_RADAR_RANGE_NM'), before)
        self.assertEqual(h.get('F22_RADAR_ZOOM'), 1)
        # The actual numerical view owner must preserve designation and steering.
        c = h.load('Systems/Radar_Computer.lua').new()
        c.selected, c.locked, c.elevation = 123, True, 0.2
        for name in ('zoom_in', 'zoom_out', 'zoom_normal'):
            c.command(c, name)
            self.assertEqual((c.selected, c.locked, c.elevation), (123, True, 0.2))

    def test_nav_range_uses_nav_owner_and_passive_page_has_no_radar_fallthrough(self):
        h = combat_host(2, 3)  # NAV on left MFD.
        for command in (10749, 10750, 10726, 10727): press(h, command)
        self.assertEqual([e[1] for e in events(h)], [10833, 10834, 10834, 10833])
        h = combat_host(2, 4)  # EW page.
        for command in (10749, 10750, 10726, 10727): press(h, command)
        self.assertEqual(events(h), [])

    def test_ground_zoom_bounds_normal_and_pending_cancellation(self):
        h = ground_host()
        c = h.env.ground.controls
        c.expansion, c.pending = 2, 0
        h.env.ground.command(h.env.ground, 'zoom_normal', 1, True, 10)
        self.assertEqual((c.expansion, c.pending), (0, 0))
        c.pending = 3
        h.env.ground.command(h.env.ground, 'zoom_in', 1, True, 10)
        self.assertEqual(c.pending, 3)
        h.env.ground.command(h.env.ground, 'zoom_normal', 1, False, 10)
        self.assertEqual(c.pending, 3)
        h.env.ground.command(h.env.ground, 'zoom_normal', 1, True, 10)
        self.assertEqual((c.expansion, c.pending), (0, 0))


if __name__ == '__main__':
    unittest.main()
