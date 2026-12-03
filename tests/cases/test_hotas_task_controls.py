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
    def test_mmcb_tap_cycles_tasks_and_hold_selects_aa_once(self):
        h = combat_host(1)
        for mode in (2, 7, 1, 2):
            h.env.SetCommand(10720, 16.375)
            self.assertNotEqual(h.get('HUD_MODE'), mode)
            h.env.SetCommand(10720, 16.25)
            self.assertEqual(h.get('HUD_MODE'), mode)
        press(h, 10732)  # A/G through its separate auxiliary function.
        hold(h, 10720, 100)
        self.assertEqual(h.get('HUD_MODE'), 2)
        hold(h, 10720, 100)
        self.assertEqual(h.get('HUD_MODE'), 2)
        self.assertFalse(any(e[1] == 10803 for e in events(h)))

    def test_mmcb_external_change_and_power_cancel_held_requests(self):
        for change in ('mode', 'power'):
            h = combat_host(1)
            h.env.SetCommand(10720, 16.375)
            if change == 'mode': h.seed({'HUD_MODE': 7})
            else: h.seed({'MAIN_POWER': 0})
            h.update()
            h.seed({'MAIN_POWER': 1})
            for _ in range(50): h.update()
            h.env.SetCommand(10720, 16.25)
            self.assertEqual(h.get('HUD_MODE'), 7 if change == 'mode' else 1)
            self.assertEqual(events(h), [])

    def test_dms_directions_focus_only_and_down_stays_on_tactical(self):
        h = combat_host(7)
        for command, focus in ((10704, 1), (10706, 2), (10706, 2),
                               (10707, 3), (10705, 4), (10741, 5)):
            press(h, command)
            self.assertEqual(h.get('F22_SOI'), focus)
            self.assertEqual(events(h), [])

    def test_tms_air_actions_execute_on_release_only(self):
        for command, expected in ((10700, 10662), (10701, 10618),
                                   (10702, 10661), (10703, 10665)):
            h = combat_host(3)
            h.env.SetCommand(command, 16.375)
            for _ in range(3): h.update()
            self.assertEqual(events(h), [])
            h.env.SetCommand(command, 16.25)
            self.assertEqual(events(h), [(14, expected, 1)])
            h.env.SetCommand(command, 16.25)
            self.assertEqual(len(events(h)), 1)

    def test_tms_holds_emit_one_hold_action_at_release_without_short_action(self):
        for command, expected in ((10700, 10663), (10701, 10603)):
            h = combat_host(3)
            h.env.SetCommand(command, 16.375)
            for _ in range(100):
                h.env.SetCommand(command, 16.375)
                h.update()
            self.assertEqual(events(h), [])
            h.env.SetCommand(command, 16.25)
            self.assertEqual(events(h), [(14, expected, 1)])
            h.env.SetCommand(command, 16.25)
            self.assertEqual(len(events(h)), 1)

    def test_tms_holds_cancel_on_focus_page_mode_power_or_selected_target_change(self):
        for change in ('focus', 'page', 'mode', 'power', 'target', 'acm'):
            h = combat_host(3)
            h.seed({'F22_RADAR_SELECTED_ID': 42})
            h.env.SetCommand(10700, 16.375)
            if change == 'focus': h.env.SetCommand(10742, 4)
            elif change == 'page': h.seed({'F22_PMFD_FORMAT': 8})
            elif change == 'mode': h.seed({'HUD_MODE': 7})
            elif change == 'power': h.seed({'MAIN_POWER': 0})
            elif change == 'target': h.seed({'F22_RADAR_SELECTED_ID': 84})
            else: h.seed({'F22_ACM_MODE': 1})
            h.update()
            h.seed({'MAIN_POWER': 1})
            for _ in range(60): h.update()
            h.env.SetCommand(10700, 16.25)
            self.assertEqual(events(h), [], change)

    def test_acm_directions_select_patterns_on_release_for_short_and_long_presses(self):
        for mode in (2, 3, 5):
            for command, expected in ((10700, 10605), (10701, 10622), (10702, 10604)):
                h = combat_host(mode)
                h.seed({'F22_ACM_MODE': 1})
                h.env.SetCommand(command, 16.375)
                self.assertEqual(events(h), [])
                h.env.SetCommand(command, 16.25)
                self.assertIn((14, expected, 1), events(h))
            h = combat_host(mode)
            h.seed({'F22_ACM_MODE': 1})
            hold(h, 10700, 40)
            self.assertIn((14, 10605, 1), events(h))

    def test_hud_acm_accepts_acquisition_patterns_without_commanding_stt(self):
        h = combat_host(3, 1)
        h.seed({'F22_ACM_MODE': 1})
        press(h, 10700)
        self.assertEqual(events(h), [(14, 10605, 1)])
        hold(h, 10700, 50)
        hold(h, 10701, 80)
        self.assertEqual(events(h), [(14, 10605, 1), (14, 10605, 1), (14, 10622, 1)])

    def test_pinky_airborne_clears_target_without_return_search_or_station_step(self):
        for mode in (1, 2, 3, 5, 7):
            h = combat_host(mode, 4)  # Global action, even with a passive format focused.
            hold(h, 10714, 70)
            commands = [e[1] for e in events(h)]
            self.assertEqual(commands, [10609, 10811, 10811] if mode == 7 else [10664])
            self.assertNotIn(10661, commands)
            self.assertNotIn(10804, commands)

    def test_pinky_ground_toggles_qualified_steering_immediately_once(self):
        h = combat_host(2)
        h.state.time = 10
        h.seed(dict(WoW=1, EFM_POWER_OWNER=1, EFM_PHYSICAL_VALID=1,
                    EFM_PHYSICAL_GENERATION=1, EFM_PHYSICAL_STAMP=10,
                    EFM_PHYSICAL_CLOCK_KIND=1, F22_AP_CLOCK=10,
                    EFM_NWS_SELECTED=0, EFM_GROUND_VALID=1, EFM_WEIGHT_ON_WHEELS=1))
        hold(h, 10714, 70)
        self.assertEqual(events(h), [(None, 11701, 1)])
        h.seed({'EFM_GROUND_VALID': 0})
        press(h, 10714)
        self.assertEqual(len(events(h)), 1)

    def test_pinky_contact_transition_does_not_add_a_late_action(self):
        h = combat_host(2)
        h.env.SetCommand(10714, 16.375)
        before = events(h)
        h.seed({'WoW': 1})
        for _ in range(60): h.update()
        h.env.SetCommand(10714, 16.25)
        self.assertEqual(events(h), before)

    def test_ground_designation_survives_hold_and_commits_exactly_once(self):
        for command, begin, end in ((10700, 10637, 10633), (10733, 10634, 10635)):
            h = combat_host(7)
            h.env.SetCommand(command, 16.375)
            for _ in range(100): h.update()
            self.assertEqual(events(h), [(14, begin, 1)])
            h.env.SetCommand(command, 16.25)
            self.assertEqual(events(h), [(14, begin, 1), (14, end, 1)])
            h.env.SetCommand(command, 16.25)
            self.assertEqual(len(events(h)), 2)

    def test_ground_hold_cancels_on_page_mode_focus_power_or_return_search(self):
        for change in ('page', 'mode', 'focus', 'power', 'return'):
            h = combat_host(7)
            h.env.SetCommand(10700, 16.375)
            if change == 'page': h.seed({'F22_PMFD_FORMAT': 8})
            elif change == 'mode': h.seed({'HUD_MODE': 2})
            elif change == 'focus': h.env.SetCommand(10742, 3)
            elif change == 'power': h.seed({'MAIN_POWER': 0})
            else: press(h, 10702)
            h.update()
            h.env.SetCommand(10700, 16.25)
            expected = [(14, 10637, 1), (14, 10636, 1)]
            if change == 'return': expected.append((14, 10661, 1))
            self.assertEqual(events(h), expected, change)

    def test_ground_iff_uses_dedicated_intent_and_target_step_does_not_change_scan(self):
        h = combat_host(7)
        for command in (10703, 10701):
            press(h, command); hold(h, command, 60)
        self.assertEqual(events(h), [(14, 10665, 1), (14, 10625, 1)])

    def test_release_trigger_and_paddle_reach_existing_owners(self):
        for mode in (2, 7):
            for command, forwarded in ((10716, 10801), (10717, 10802), (10718, 10803)):
                h = combat_host(mode)
                press(h, command)
                self.assertEqual(events(h), [(4, forwarded, 1), (4, forwarded, 0)])
        h = combat_host()
        hold(h, 10715, 60)
        self.assertEqual(events(h), [(None, 11603, 1)])

    def test_paddle_disconnect_survives_loss_of_main_power(self):
        h = combat_host()
        h.seed({'MAIN_POWER': 0})
        hold(h, 10715, 5)
        self.assertEqual(events(h), [(None, 11603, 1)])
        h.seed({'MAIN_POWER': 1})
        hold(h, 10715, 5)
        self.assertEqual(events(h), [(None, 11603, 1), (None, 11603, 1)])

    def test_weapon_direction_is_absolute_and_depress_steps_owned_station(self):
        h = joined_weapon_host()
        for expected in (5, 3):
            press(h, 10730)
            self.assertEqual(h.get('F22_WEAPON_STATION'), 3 if expected == 5 else 5)
            press(h, 10756)
            self.assertEqual(h.get('F22_WEAPON_STATION'), expected)
            self.assertEqual(h.env.native_station, expected)
        self.assertEqual(h.env.launches, 0)

    def test_gun_selection_retains_existing_close_combat_entry(self):
        h = hat_host()
        press(h, 10728); h.env.radar_update()
        self.assertEqual(h.get('HUD_MODE'), 5)
        self.assertEqual(h.get('F22_ACM_MODE'), 3)


if __name__ == '__main__':
    unittest.main()
