"""Pilot control cleanup: retain useful actions and remove hidden side effects."""
import unittest

from host import Host
from input_ports import input_host, profile
from navigation_ports import altitude_host
from weapon_ports import WeaponHost


def engine_host():
    h = Host()
    h.execute('''
        function get_cockpit_draw_argument_value(_) return 0 end
        function get_aircraft_draw_argument_value(_) return 0 end
        function set_aircraft_draw_argument_value(_, _) end
        function get_clickable_element_reference(_) return nil end
        function create_sound_host(...)
            return {create_sound=function(_, name)
                return {is_playing=function() return false end, stop=function() end,
                    play_once=function() end, play_continue=function() end,
                    update=function() end, set_pitch=function() end,
                    set_gain=function() end, set_lowpass=function() end}
            end}
        end
    ''')
    h.load('Systems/Engine_System.lua')
    h.env.post_initialize()
    return h


class ControlCleanup(unittest.TestCase):
    def test_profiles_keep_alternatives_and_define_switch_positions(self):
        h = input_host()
        for kind in ('joystick', 'keyboard'):
            rows = {row.down: row for row in profile(h, kind).keyCommands.values() if row.down}
            self.assertNotIn(10006, rows)
            self.assertNotIn(10027, rows)
            for command in (10024, 10910, 10722, 10731, 10732, 10830, 10831):
                self.assertIn(command, rows)
            for command in (10009, 10011, 10013):
                self.assertEqual(rows[command].value_down, 1)
                self.assertEqual(rows[command].value_up, 0)

    def test_bay_selection_preserves_radar_and_weapon_mode(self):
        h = Host()
        h.load('Systems/MFD_System.lua')
        for command, expected in ((10000, 1), (10001, 3), (10002, 2), (10003, 4)):
            for _ in range(3):
                h.env.SetCommand(command, 1)
                h.env.SetCommand(command, 0)
                self.assertEqual(h.get('BAY_STATION'), expected)
        for expected in (1, 2, 3, 4, 1):
            h.env.SetCommand(10004, 1)
            h.env.SetCommand(10004, 0)
            self.assertEqual(h.get('BAY_STATION'), expected)
        self.assertEqual(len(h.state.actions), 0)

    def test_power_switches_follow_position_and_toggles_remain_available(self):
        h = engine_host()
        for command, toggle, parameter in (
            (10009, 10010, 'F22_BATTERY_REQUEST'),
            (10011, 10012, 'F22_L_GEN_REQUEST'),
            (10013, 10014, 'F22_R_GEN_REQUEST'),
        ):
            for value in (1, 1, 0, 0, 1):
                h.env.SetCommand(command, value)
                h.update()
                self.assertEqual(h.get(parameter), value)
                h.state.actions = h.lua.table()
            for invalid in (None, '1', float('nan'), float('inf'), -1, .5):
                h.env.SetCommand(command, invalid)
                h.update()
                self.assertEqual(h.get(parameter), 1)
                h.state.actions = h.lua.table()
            for expected in (0, 1):
                h.env.SetCommand(toggle, 1)
                h.update()
                self.assertEqual(h.get(parameter), expected)
                h.state.actions = h.lua.table()
        self.assertEqual(h.get('MAIN_POWER'), 0)

    def test_retained_air_override_ignores_unpowered_presses(self):
        h = WeaponHost()
        self.assertIsNone(h.state.commands[10006])
        for expected in (1, 0):
            h.command(10024, 1)
            h.tick()
            self.assertEqual(h.get('AIR_ORIDE'), expected)
        h.seed({'MAIN_POWER': 0})
        h.tick()
        h.command(10024, 1)
        h.tick()
        self.assertEqual(h.get('AIR_ORIDE'), 0)

    def test_retained_ufd_swap_changes_once_per_press(self):
        h, _ = altitude_host()
        h.load('Systems/Avionics.lua')
        h.update()
        self.assertIsNone(h.state.commands[10027])
        original = h.get('R_ADI_OPACITY')
        for _ in range(2):
            h.env.SetCommand(10910, 1)
            h.update()
            self.assertNotEqual(h.get('R_ADI_OPACITY'), original)
        h.env.SetCommand(10910, 0)
        h.env.SetCommand(10910, 1)
        h.update()
        self.assertEqual(h.get('R_ADI_OPACITY'), original)


if __name__ == '__main__':
    unittest.main()
