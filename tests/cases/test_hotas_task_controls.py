"""Adopted aircraft workflows through the real input and system owners."""
import unittest

from test_hotas_names import combat_host, events
from test_radar_hat import hat_host, press
from test_amraam_workflow import weapon_host


def hold(h, command, ticks):
    h.env.SetCommand(command, 16.375)
    for _ in range(ticks):
        h.env.SetCommand(command, 16.375)
        h.update()
    h.env.SetCommand(command, 16.25)


def joined_weapon_host():
    h = weapon_host()
    h.execute('''
weapon_command=SetCommand; weapon_update=update
payload[5]={count=2,CLSID='{AIM-120C}',weapon={level1=4,level2=4,level3=7,level4=106}}
payload[6]={count=1,CLSID='{6CEB49FC-DED8-4DED-B053-E1F033FF72D3}',
 weapon={level1=4,level2=4,level3=7,level4=22}}
function dispatch_action(device,command,value)
 if device==4 then weapon_command(command,value) end
end
''')
    h.seed(dict(F22_MFD_LAYOUT_READY=1, F22_PMFD_FORMAT=1))
    h.load('Systems/Combat_System.lua')
    h.env.post_initialize()
    h.update()
    return h


class HotasTaskControls(unittest.TestCase):
    def test_auxiliary_inputs_keep_existing_owner_and_release_edges(self):
        for command, device, forwarded, pulse in (
                (10734, 4, 10807, False), (10735, 4, 10808, False),
                (10736, 4, 10809, False), (10737, 4, 10813, False),
                (10738, 21, 10812, True), (10739, 21, 10810, True),
                (10740, 21, 10811, True), (10724, 4, 10008, False),
                (10713, 14, 10624, False)):
            h = combat_host(7)
            if device == 21: device = h.env.devices.AG_MARK_SYSTEM
            press(h, command)
            expected = [(device, forwarded, 1)]
            if pulse: expected.append((device, forwarded, 0))
            self.assertEqual(events(h), expected, command)
        for command, forwarded in ((10716, 10801), (10717, 10802), (10718, 10803)):
            h = combat_host(2)
            press(h, command)
            self.assertEqual(events(h), [(4, forwarded, 1), (4, forwarded, 0)])

    def test_retained_override_cycling_cage_and_coverage_have_distinct_actions(self):
        h = combat_host(1)
        for command, mode in ((10719, 5), (10720, 3), (10720, 5),
                              (10719, 1), (10731, 5), (10731, 1),
                              (10732, 7), (10732, 1)):
            press(h, command)
            self.assertEqual(h.get('HUD_MODE'), mode)
        for mode, device, forwarded in ((1, h.env.devices.HUD_FLIGHT_DATA, 11840), (2, 4, 10805)):
            h = combat_host(mode)
            press(h, 10723)
            self.assertEqual(events(h), [(device, forwarded, 1)])
        h = combat_host(2)
        press(h, 10722)
        hold(h, 10722, 30)
        press(h, 10715)
        self.assertEqual(events(h), [(14, 10616, 1), (14, 10623, 1), (None, 408, 1)])

    def test_weapon_selector_enters_aa_and_neutral_does_not_return_to_nav(self):
        for initial in (1, 7):
            for command, mode in ((10728, 5), (10729, 3), (10730, 2)):
                h = combat_host(initial, 4)
                h.env.SetCommand(command, 16.375)
                self.assertEqual(h.get('HUD_MODE'), mode)
                h.env.SetCommand(command, 16.25)
                self.assertEqual(h.get('HUD_MODE'), mode)
                self.assertEqual(h.get('F22_SOI'), 4)
                self.assertFalse(any(e[1] in (10803, 10609) for e in events(h)))

    def test_external_mode_change_is_observed_before_next_input(self):
        h = combat_host(2)
        h.seed({'HUD_MODE': 7})  # Another cockpit owner, before the next update.
        press(h, 10730)
        self.assertEqual(h.get('HUD_MODE'), 2)
        h.seed({'HUD_MODE': 3})
        press(h, 10730)
        press(h, 10729)
        self.assertEqual(h.get('HUD_MODE'), 3)

    def test_short_step_changes_station_without_rejecting_target(self):
        h = joined_weapon_host()
        before = h.get('F22_WEAPON_STATION')
        self.assertEqual(before, 3)
        press(h, 10714)
        self.assertEqual(h.get('F22_WEAPON_STATION'), 5)
        press(h, 10714)
        self.assertEqual(h.get('F22_WEAPON_STATION'), 3)
        self.assertEqual(h.get('HUD_MODE'), 2)
        self.assertEqual(h.env.launches, 0)

    def test_long_step_changes_missile_family_once_without_selecting_gun(self):
        h = joined_weapon_host()
        hold(h, 10714, 100)
        self.assertEqual(h.get('HUD_MODE'), 3)
        h.env.weapon_update()
        self.assertEqual(h.get('F22_WEAPON_STATION'), 6)
        hold(h, 10714, 26)
        self.assertEqual(h.get('HUD_MODE'), 2)
        h.env.weapon_update()
        self.assertIn(h.get('F22_WEAPON_STATION'), (3, 5))
        self.assertEqual(h.env.launches, 0)

    def test_step_does_not_designate_in_nav_or_fire_in_gun(self):
        for mode in (1, 5):
            h = combat_host(mode)
            press(h, 10714)
            hold(h, 10714, 30)
            self.assertEqual(events(h), [])

    def test_step_short_cycles_existing_ground_delivery_and_long_is_inert(self):
        h = combat_host(7)
        press(h, 10714)
        self.assertEqual(events(h), [(4, 10813, 1)])
        hold(h, 10714, 60)
        self.assertEqual(events(h), [(4, 10813, 1)])

    def test_weight_on_wheels_transition_cancels_delayed_weapon_step(self):
        h = combat_host(2)
        h.env.SetCommand(10714, 16.375)
        h.seed({'WoW': 1})
        for _ in range(50): h.update()
        h.env.SetCommand(10714, 16.25)
        self.assertEqual(events(h), [])

    def test_ground_step_reaches_the_physical_steering_owner_immediately(self):
        h = combat_host(2)
        h.state.time = 10
        h.seed(dict(WoW=1, EFM_POWER_OWNER=1, EFM_PHYSICAL_VALID=1,
                    EFM_PHYSICAL_GENERATION=1, EFM_PHYSICAL_STAMP=10,
                    EFM_PHYSICAL_CLOCK_KIND=1, F22_AP_CLOCK=10,
                    EFM_NWS_SELECTED=0, EFM_GROUND_VALID=1, EFM_WEIGHT_ON_WHEELS=1))
        h.env.SetCommand(10714, 16.375)
        self.assertEqual(events(h), [(None, 11701, 1)])
        for _ in range(50): h.update()
        h.env.SetCommand(10714, 16.25)
        self.assertEqual(events(h), [(None, 11701, 1)])

    def test_weapon_family_alone_does_not_turn_tms_into_acm(self):
        for mode in (2, 3, 5):
            h = combat_host(mode)
            press(h, 10700)
            self.assertIn((14, 10606, 1), events(h))
            self.assertNotIn((14, 10605, 1), events(h))
            h = combat_host(mode)
            h.seed({'F22_ACM_MODE': 1})
            press(h, 10700)
            self.assertIn((14, 10605, 1), events(h))

    def test_ground_designation_survives_normal_hold_and_commits_on_release(self):
        for command, begin, end in ((10700, 10637, 10633), (10733, 10634, 10635)):
            h = combat_host(7)
            h.env.SetCommand(command, 16.375)
            for _ in range(100): h.update()
            self.assertEqual(events(h), [(14, begin, 1)])
            h.env.SetCommand(command, 16.25)
            self.assertEqual(events(h), [(14, begin, 1), (14, end, 1)])
            h.env.SetCommand(command, 16.25)
            self.assertEqual(len(events(h)), 2)

    def test_ground_hold_cancels_on_page_mode_focus_or_power_without_late_commit(self):
        for change in ('page', 'mode', 'focus', 'power'):
            h = combat_host(7)
            h.env.SetCommand(10700, 16.375)
            if change == 'page': h.seed({'F22_PMFD_FORMAT': 8})
            elif change == 'mode': h.seed({'HUD_MODE': 2})
            elif change == 'focus': h.env.SetCommand(10742, 3)
            else: h.seed({'MAIN_POWER': 0})
            h.update()
            h.env.SetCommand(10700, 16.25)
            self.assertEqual(events(h), [(14, 10637, 1), (14, 10636, 1)], change)

    def test_page_change_before_next_update_cancels_ground_release(self):
        h = combat_host(7)
        h.env.SetCommand(10733, 16.375)
        h.seed({'F22_PMFD_FORMAT': 8})
        h.env.SetCommand(10733, 16.25)
        self.assertEqual(events(h), [(14, 10634, 1), (14, 10636, 1)])

    def test_dms_reaches_four_displays_and_auxiliary_focus_never_executes_sensor(self):
        h = combat_host(7)
        for command, focus in ((10704, 1), (10706, 2), (10706, 5),
                               (10707, 3), (10705, 4), (10741, 5)):
            press(h, command)
            self.assertEqual(h.get('F22_SOI'), focus)
            self.assertEqual(events(h), [])

    def test_iff_and_target_step_do_not_toggle_ground_scan_settings(self):
        h = combat_host(7)
        for command in (10703, 10701):
            press(h, command)
            hold(h, command, 60)
        self.assertEqual(events(h), [])

    def test_weapon_reselection_steps_actual_missile_without_firing(self):
        h = joined_weapon_host()
        press(h, 10714)
        self.assertEqual(h.get('F22_WEAPON_STATION'), 5)
        for expected in (3, 5, 3):
            press(h, 10730)
            self.assertEqual(h.get('F22_WEAPON_STATION'), expected)
            self.assertEqual(h.env.native_station, expected)
        self.assertEqual(h.env.launches, 0)

    def test_gun_selection_requests_acm_even_when_gun_already_selected(self):
        h = hat_host()
        for _ in range(2):
            press(h, 10728)
            h.env.radar_update()
            self.assertEqual(h.get('HUD_MODE'), 5)
            self.assertEqual(h.get('F22_ACM_MODE'), 3)

    def test_held_and_overlapping_selector_bindings_step_once_until_released(self):
        h = joined_weapon_host()
        for command in (10730, 10730, 15030, 15030):
            h.env.SetCommand(command, 16.375)
            h.update()
            self.assertEqual(h.get('F22_WEAPON_STATION'), 5)
        h.env.SetCommand(10730, 16.25)
        h.env.SetCommand(10730, 16.375)
        h.env.SetCommand(15030, 16.25)
        self.assertEqual(h.get('F22_WEAPON_STATION'), 5)
        h.env.SetCommand(10730, 16.25)
        press(h, 15030)
        self.assertEqual(h.get('F22_WEAPON_STATION'), 3)
        self.assertEqual(h.env.launches, 0)

    def test_task_change_preserves_actual_radar_range_and_display_focus(self):
        h = hat_host()
        # Lock/selection preservation is covered by the numerical-owner case
        # in test_hotas_workflows; this case checks the live Lua view routing.
        before = h.get('F22_RADAR_RANGE_NM')
        press(h, 10732)
        press(h, 10730)
        h.env.radar_update()
        self.assertEqual(h.get('HUD_MODE'), 2)
        self.assertEqual(h.get('F22_RADAR_RANGE_NM'), before)
        self.assertEqual(h.get('F22_SOI'), 2)


if __name__ == '__main__':
    unittest.main()
