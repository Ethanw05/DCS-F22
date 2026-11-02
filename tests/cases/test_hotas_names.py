"""Distinct DCS rows, unchanged action routing, and shared physical ownership."""
import unittest

from host import Host
from input_ports import input_host, profile
from test_radar_hat import hat_host, press
from test_amraam_workflow import weapon_host


HAT_NAMES = {
    10700: 'TMS Hat - FORWARD', 10701: 'TMS Hat - RIGHT',
    10702: 'TMS Hat - AFT', 10703: 'TMS Hat - LEFT',
    10704: 'DMS Hat - UP', 10705: 'DMS Hat - RIGHT',
    10706: 'DMS Hat - DOWN', 10707: 'DMS Hat - LEFT',
    10708: 'CMS Hat - FORWARD', 10709: 'CMS Hat - RIGHT',
    10710: 'CMS Hat - AFT', 10711: 'CMS Hat - LEFT',
    10733: 'Cursor Control - DEPRESS', 10726: 'S6 - FORWARD - Range Increase',
    10727: 'S6 - AFT - Range Decrease', 10749: 'S6 - RIGHT - Expand In',
    10750: 'S6 - LEFT - Expand Out', 10751: 'S6 - DEPRESS - Radar Normal View',
    10752: 'WMS - FORWARD (A/A)',
    10753: 'WMS - LEFT (A/G)', 10754: 'WMS - AFT (NAV)',
}


def combat_host(mode=2, focus=2):
    h = Host()
    h.seed(dict(MAIN_POWER=1, HUD_MODE=mode, F22_MFD_LAYOUT_READY=1,
        F22_PMFD_FORMAT=1, F22_LMFD_FORMAT=7, F22_RMFD_FORMAT=13))
    h.execute('''
events={}
function dispatch_action(device,command,value)
 events[#events+1]={device=device,command=command,value=value}
 if device==4 and command==10800 then get_param_handle('HUD_MODE'):set(value) end
end
''')
    h.load('Systems/Combat_System.lua')
    h.env.post_initialize()
    h.update()
    h.env.SetCommand(10742, focus)
    return h


def events(h):
    return [(e.device, e.command, e.value) for e in h.env.events.values()]


def action(command, mode, focus, held):
    h = combat_host(mode, focus)
    h.env.SetCommand(command, 16.375)
    for _ in range(60 if held else 3):
        h.env.SetCommand(command, 16.375)
        h.update()
    h.env.SetCommand(command, 16.25)
    h.update()
    return events(h), h.get('HUD_MODE'), h.get('F22_SOI')


class HotasNames(unittest.TestCase):
    def test_current_bindings_get_hat_names_and_function_rows_are_independent(self):
        h = input_host()
        for kind in ('keyboard', 'joystick'):
            p = profile(h, kind)
            rows = list(p.keyCommands.values())
            identities = [h.env.key_hash(row) for row in rows]
            self.assertEqual(len(identities), len(set(identities)), kind)
            by_command = {r.down: r for r in rows if r.cockpit_device_id == 16}
            for command, label in HAT_NAMES.items():
                physical, functional = by_command[command], by_command[command+4300]
                self.assertEqual(physical.name, label, (kind, command))
                self.assertNotIn('Hat -', functional.name)
                self.assertIsNone(functional.combos)
                self.assertEqual(functional.up, command+4300)
                self.assertEqual((functional.value_down, functional.value_up), (1, 0))
                self.assertNotEqual(h.env.key_hash(physical), h.env.key_hash(functional))
            self.assertEqual(by_command[10730].name, 'Select AIM-120')
            self.assertEqual(by_command[10729].name, 'Select AIM-9')
            self.assertEqual(by_command[10728].name, 'Select Gun')
            self.assertEqual(by_command[10721].name, 'Return to NAV')
            for retired in (15012, 15013, 15021, 15028, 15029, 15030, 15041,
                            15043, 15044, 15045, 15046, 15047):
                self.assertNotIn(retired, by_command)

    def test_every_combat_action_has_a_function_label_and_registered_alias(self):
        h = combat_host()
        controls = h.load('Systems/HOTAS_Controls.lua')
        commands = h.load('Systems/Combat_Commands.lua')
        self.assertEqual(set(commands.values()), set(controls.controls.keys()))
        self.assertEqual(set(controls.aliases.keys()), {c+4300 for c in HAT_NAMES})
        self.assertTrue(all(h.state.commands[c] for c in controls.aliases.keys()))

    def test_hat_and_functional_bindings_take_identical_contextual_paths(self):
        contexts = ((1, 1), (1, 2), (2, 1), (2, 2), (2, 4),
                    (3, 2), (5, 2), (7, 1), (7, 2), (7, 4))
        for command in HAT_NAMES:
            for mode, focus in contexts:
                for held in (False, True):
                    with self.subTest(command=command, mode=mode, focus=focus, held=held):
                        self.assertEqual(action(command, mode, focus, held),
                                         action(command+4300, mode, focus, held))

    def test_overlap_does_not_toggle_again_or_release_another_binding(self):
        h = combat_host()
        for command in (10708, 15008, 15008):
            h.env.SetCommand(command, 16.375)
        self.assertEqual(len(events(h)), 2)
        h.env.SetCommand(10708, 16.25)
        h.env.SetCommand(10708, 16.375)
        h.env.SetCommand(15008, 16.25)
        h.env.SetCommand(15008, 16.25)
        self.assertEqual(len(events(h)), 2)
        h.env.SetCommand(10708, 16.25)
        press(h, 15008)
        self.assertEqual(len(events(h)), 4)

    def test_alias_holds_cannot_restore_after_power_loss_or_invalid_input(self):
        h = combat_host()
        h.seed({'MAIN_POWER': 0})
        h.env.SetCommand(15053, 16.375)
        h.update()
        h.seed({'MAIN_POWER': 1})
        h.env.SetCommand(10753, 16.375)
        h.env.SetCommand(15053, 16.25)
        for value in (None, '1', float('nan'), float('inf'), -float('inf')):
            h.env.SetCommand(10753, value)
            h.env.SetCommand(15053, value)
        self.assertEqual(events(h), [])
        h.env.SetCommand(15053, 16.375)
        h.env.SetCommand(10753, 16.25)
        h.env.SetCommand(15053, 16.375)
        self.assertEqual(events(h), [])
        h.env.SetCommand(15053, 16.25)
        press(h, 15053)
        self.assertEqual(h.get('HUD_MODE'), 7)

    def test_alias_ground_preview_releases_only_after_both_inputs_release(self):
        h = combat_host(7, 2)
        h.env.SetCommand(10733, 16.375)
        h.env.SetCommand(15033, 16.375)
        h.env.SetCommand(10733, 16.25)
        self.assertEqual(events(h), [(14, 10634, 1)])
        h.env.SetCommand(15033, 16.25)
        self.assertEqual(events(h), [(14, 10634, 1), (14, 10635, 1)])
        h.env.SetCommand(15033, 16.375)
        h.env.SetCommand(10742, 4)
        h.env.SetCommand(15033, 16.25)
        self.assertEqual(events(h)[-1], (14, 10636, 1))

    def test_functional_weapon_choices_reach_actual_weapon_owner(self):
        h = weapon_host()
        h.execute('''
weapon_command=SetCommand
function dispatch_action(device,command,value)
 if device==4 then weapon_command(command,value) end
end
''')
        h.load('Systems/Combat_System.lua')
        h.env.post_initialize()
        for command, mode in ((10728, 5), (10729, 3), (10730, 2), (10721, 1)):
            press(h, command)
            self.assertEqual(h.get('HUD_MODE'), mode)
        self.assertEqual(h.env.launches, 0)

    def test_functional_radar_choices_reach_actual_radar_owner(self):
        h = hat_host()
        for command, parameter, expected in (
                (10743, 'F22_RADAR_RANGE_NM', 160),
                (10744, 'F22_RADAR_SEARCH_HEIGHT_DEG', 40),
                (10745, 'F22_RADAR_SEARCH_WIDTH_DEG', 60),
                (10746, 'F22_RADAR_MODE_CODE', 3)):
            press(h, command)
            h.env.radar_update()
            self.assertEqual(h.get(parameter), expected)
        press(h, 10747)
        press(h, 10746)
        h.env.radar_update()
        self.assertEqual(h.get('HUD_MODE'), 7)
        self.assertEqual(h.get('F22_AG_MODE'), 2)


if __name__ == '__main__':
    unittest.main()
