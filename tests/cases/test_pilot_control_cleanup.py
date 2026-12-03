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
    def test_engine_page_displays_rejected_start_and_blanks_when_unpowered(self):
        from test_flight_owners import engine_samples
        from test_radar_pilot_presentation import page_host, visible
        h, _ = page_host()
        engine_samples(h)
        h.seed({'EFM_R_ENGINE_PHASE': 0, 'EFM_R_START_REJECTION': 1,
                'EFM_R_FUEL_VALVE': 0, 'EFM_R_FUEL_SELECTED': 0})
        h.execute("status=dofile(LockOn_Options.script_path..'Systems/Engine_Status.lua').new(get_param_handle);status.update()")
        self.assertEqual(h.get('F22_ENGINE_R_STATUS'), 'R NO FUEL')
        h.load('MFD_COMMON/eng_page.lua')('LMFD_ENG_PAGE')
        records = {r.name: r for r in h.state.elements.values() if r.added and r.name}
        name = 'LMFD_ENG_PAGE_ENGINE_R_STATUS'
        record = records[name]
        self.assertEqual(record.element_params[3], 'F22_ENGINE_R_STATUS')
        h.seed({'MFD_OPACITY': .2, 'LMFD_ENG_PAGE': 1})
        self.assertTrue(visible(h, records, name))
        h.seed({'MFD_OPACITY': 0})
        self.assertFalse(visible(h, records, name))
        h.seed({'MFD_OPACITY': .2, 'LMFD_ENG_PAGE': 0})
        self.assertFalse(visible(h, records, name))

    def test_engine_detent_allows_explicit_retry_without_automatic_replay(self):
        for detent, start, stop in ((10028, 311, 313), (10029, 312, 314)):
            h = engine_host()
            h.state.actions = h.lua.table()
            # A refused native start must not swallow a later ON request.
            h.env.SetCommand(detent, 1)
            h.update()
            h.env.SetCommand(detent, 1)
            commands = [row.command for row in h.state.actions.values()]
            self.assertEqual(commands.count(start), 2)
            before = commands.count(start)
            for _ in range(20):
                h.update()
            self.assertEqual(sum(row.command == start for row in h.state.actions.values()), before)
            h.env.SetCommand(detent, 0)
            h.env.SetCommand(detent, 0)
            self.assertEqual(sum(row.command == stop for row in h.state.actions.values()), 1)

    def test_engine_mouse_press_retries_but_release_never_stops_engine(self):
        for click, start, stop in ((3009, 311, 313), (3010, 312, 314)):
            h = engine_host()
            h.state.actions = h.lua.table()
            for _ in range(2):
                h.env.SetCommand(click, 1)
                h.env.SetCommand(click, 0)
            commands = [row.command for row in h.state.actions.values()]
            self.assertEqual(commands.count(start), 2)
            self.assertNotIn(stop, commands)

    def test_encoded_cockpit_switches_set_requests_without_generator_output(self):
        h = engine_host()
        for command, parameter in ((3001, 'F22_BATTERY_REQUEST'),
                                   (3003, 'F22_L_GEN_REQUEST'), (3004, 'F22_R_GEN_REQUEST')):
            for state in (1, 0, 1):
                h.env.SetCommand(command, 3.25 + state / 8)
                h.update()
                self.assertEqual(h.get(parameter), state)
        self.assertEqual(h.get('L_GEN_POWER'), 0)
        self.assertEqual(h.get('R_GEN_POWER'), 0)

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
            h.env.SetCommand(h.env.device_commands.Button_9, 1)
            h.update()
            self.assertNotEqual(h.get('R_ADI_OPACITY'), original)
        h.env.SetCommand(h.env.device_commands.Button_9, 0)
        h.env.SetCommand(h.env.device_commands.Button_9, 1)
        h.update()
        self.assertEqual(h.get('R_ADI_OPACITY'), original)
        for command in (10910, 10911, 10912):
            h.env.SetCommand(command, 1); h.update()
            h.env.SetCommand(command, 0); h.update()
            self.assertEqual(h.get('R_ADI_OPACITY'), original)
        self.assertIsNone(h.state.commands[10910])


if __name__ == '__main__':
    unittest.main()
