"""User-selected WMS gestures through real combat, stores and weapon owners."""
import unittest

from test_hotas_names import combat_host, events
from test_hotas_task_controls import joined_weapon_host, hold
from test_radar_hat import press


def refresh_weapon(h):
    for _ in range(15):
        h.state.time += .02
        h.seed({'EFM_PHYSICAL_STAMP': h.state.time, 'F22_AP_CLOCK': h.state.time})
        h.env.weapon_update()
        h.update()


def ground_weapon_host():
    h = joined_weapon_host()
    h.execute('''
payload={
 [2]={count=4,CLSID='{F22_BRU61_4X_GBU39}',weapon={level1=4,level2=5,level3=36,level4=1001}},
 [4]={count=4,CLSID='{F22_BRU61_4X_GBU39}',weapon={level1=4,level2=5,level3=36,level4=1001}},
 [8]={count=1,CLSID='{GBU_32_V_2B}',weapon={level1=4,level2=5,level3=36,level4=1002}}}
''')
    press(h, 10755)
    refresh_weapon(h)
    return h


class WeaponSelector(unittest.TestCase):
    def test_directions_select_without_cycling_or_launching(self):
        h = combat_host(1)
        for command, mode in ((10728, 5), (10730, 2), (10729, 3), (10755, 7)):
            for _ in range(2):
                press(h, command)
                self.assertEqual(h.get('HUD_MODE'), mode)
        self.assertFalse(any(e[1] in (10803, 10816, 10971) for e in events(h)))

    def test_short_aa_depress_steps_only_same_munition_and_long_is_inert(self):
        h = joined_weapon_host()
        h.execute("payload[4]={count=1,CLSID='{AIM-120D}',weapon={level1=4,level2=4,level3=7,level4=110}}")
        for expected in (5, 3):
            h.env.SetCommand(10756, 16.375)
            self.assertNotEqual(h.env.native_station, expected)
            h.env.SetCommand(10756, 16.25)
            self.assertEqual(h.env.native_station, expected)
            hold(h, 10756, 100)
            self.assertEqual(h.env.native_station, expected)
        press(h, 10729)
        refresh_weapon(h)
        self.assertEqual(h.env.native_station, 6)
        press(h, 10756); hold(h, 10756, 100)
        self.assertEqual(h.env.native_station, 6)
        self.assertEqual(h.env.launches, 0)

    def test_ground_short_steps_racks_long_cycles_types_once_and_down_restores(self):
        h = ground_weapon_host()
        self.assertEqual(h.env.native_station, 2)
        press(h, 10756)
        self.assertEqual(h.env.native_station, 4)
        first_group = h.get('F22_SMS_SELECTED_INDEX')
        h.env.SetCommand(10756, 16.375)
        for _ in range(100): h.update()
        self.assertEqual(h.get('F22_SMS_SELECTED_INDEX'), first_group)
        h.env.SetCommand(10756, 16.25)
        self.assertNotEqual(h.get('F22_SMS_SELECTED_INDEX'), first_group)
        refresh_weapon(h)
        self.assertEqual(h.env.native_station, 8)
        second_group = h.get('F22_SMS_SELECTED_INDEX')
        press(h, 10730); refresh_weapon(h)
        press(h, 10755); refresh_weapon(h)
        self.assertEqual(h.get('F22_SMS_SELECTED_INDEX'), second_group)
        self.assertEqual(h.env.native_station, 8)
        press(h, 10755); refresh_weapon(h)
        self.assertEqual(h.env.native_station, 8)
        self.assertEqual(h.env.launches, 0)

    def test_hold_cancelled_by_mode_power_or_weapon_change(self):
        for field, value in (('HUD_MODE', 2), ('MAIN_POWER', 0),
                             ('F22_WEAPON_STATION', 4), ('F22_WEAPON_TYPE4', 1002),
                             ('F22_SMS_SELECTED_INDEX', 2)):
            h = combat_host(7)
            h.env.SetCommand(10756, 16.375)
            h.seed({field: value})
            h.update()
            h.seed({'MAIN_POWER': 1})
            for _ in range(60): h.update()
            h.env.SetCommand(10756, 16.25)
            self.assertEqual(events(h), [], field)

    def test_down_leaves_ground_gun_and_restores_saved_bomb_profile(self):
        h = ground_weapon_host()
        group = h.get('F22_SMS_SELECTED_INDEX')
        h.env.weapon_command(10807, 1)
        refresh_weapon(h)
        self.assertEqual(h.env.native_station, -1)
        press(h, 10755)
        refresh_weapon(h)
        self.assertEqual(h.get('F22_SMS_SELECTED_INDEX'), group)
        self.assertIn(h.env.native_station, (2, 4))
        self.assertEqual(h.get('F22_AG_GUIDED_SELECTED'), 1)
        self.assertEqual(h.env.launches, 0)

    def test_alias_overlap_repeated_down_and_unmatched_up_act_once(self):
        h = joined_weapon_host()
        for command in (10756, 15056, 10756): h.env.SetCommand(command, 16.375)
        h.env.SetCommand(10756, 16.25)
        self.assertEqual(h.env.native_station, 3)
        h.env.SetCommand(15056, 16.25)
        self.assertEqual(h.env.native_station, 5)
        for command in (10756, 15056): h.env.SetCommand(command, 16.25)
        self.assertEqual(h.env.native_station, 5)

    def test_depress_in_nav_or_gun_does_not_select_or_release(self):
        for mode in (1, 5):
            h = combat_host(mode)
            press(h, 10756); hold(h, 10756, 100)
            self.assertEqual(events(h), [])

    def test_power_loss_at_release_without_update_cancels_short_press(self):
        h = combat_host(7)
        h.env.SetCommand(10756, 16.375)
        h.seed({'MAIN_POWER': 0})
        h.env.SetCommand(10756, 16.25)
        self.assertEqual(events(h), [])

    def test_empty_matching_station_does_not_step_to_different_missile(self):
        h = joined_weapon_host()
        h.execute("payload[3].count=0;payload[5].count=0;payload[4]={count=1,CLSID='{AIM-120D}',weapon={level1=4,level2=4,level3=7,level4=110}}")
        press(h, 10756)
        self.assertEqual(h.env.native_station, -1)
        self.assertEqual(h.env.launches, 0)

    def test_native_failure_withdraws_station_authority(self):
        for failure in ('station_state', 'selection_state'):
            h = joined_weapon_host()
            h.execute(f"{failure}='throw'")
            press(h, 10756)
            self.assertEqual(h.get('F22_WEAPON_SELECTED_VALID'), 0)
            self.assertEqual(h.env.launches, 0)


if __name__ == '__main__':
    unittest.main()
