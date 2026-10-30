"""Live interface pilots against actual MFD/PMFD/EW/Combat Lua command owners."""
from pathlib import Path
import unittest

from host import Host


ROOT = Path(__file__).resolve().parents[2]


class InterfaceCases(unittest.TestCase):
    def setUp(self):
        self.h = Host()
        self.h.seed({'MAIN_POWER': 1, 'F22_ELECTRICAL_VALID': 1, 'EFM_MISSION_POWER_AVAILABLE': 1, 'EFM_POWER_OWNER': 1,
                     'EFM_PHYSICAL_VALID': 1, 'EFM_PHYSICAL_GENERATION': 1,
                     'EFM_PHYSICAL_CLOCK_KIND': 1, 'EFM_PHYSICAL_STAMP': 0, 'F22_AP_CLOCK': 0,
                     'EFM_PHYSICAL_WORLD_CLOCK_KIND': 2, 'EFM_PHYSICAL_WORLD_STAMP': 0,
                     'EFM_GROUND_VALID': 1, 'EFM_WEIGHT_ON_WHEELS': 0, 'EFM_NWS_SELECTED': 1,
                     'HUD_MODE': 1, 'WoW': 0, 'F22_NAV_DESIGNATED': 0, 'HUD_AG_TARGET_VALID': 0})
        self.h.env.get_cockpit_draw_argument_value = lambda _: 0
        self.h.env.get_aircraft_draw_argument_value = lambda _: 0
        self.handlers = {}
        self.h.load('Systems/MFD_System.lua')
        self.handlers[5], self.mfd_update = self.h.env.SetCommand, self.h.env.update
        self.h.load('Systems/PMFD_System.lua')
        self.handlers[6] = self.h.env.SetCommand
        self.h.load('Systems/EW_System.lua')
        self.handlers[20] = self.h.env.SetCommand
        self.h.load('Systems/Combat_System.lua')
        self.handlers[16], self.combat_update = self.h.env.SetCommand, self.h.env.update
        self.h.env.post_initialize()
        self.commands = []
        self.h.env.dispatch_action = self.command
        self.mfd_update()
        self.module = self.h.lua.execute((ROOT / 'tools/diagnostics/AllInterfaceCases.lua').read_text())
        self.cases = {case.id: case for case in self.module.cases.values()}
        self.ctx = self.h.lua.table_from({'data': self.h.lua.table(), 'command': self.command,
                                         'press': self.press})

    def command(self, device, command, value=1):
        self.commands.append((device, command, value))
        if device in self.handlers:
            self.handlers[device](command, value)
        elif command == 11701:
            self.h.seed({'EFM_NWS_SELECTED': value, 'HUD_NWS_ACTIVE': value})
        elif device == 8 and command in (10841, 10842) and value == 1:
            state = int(command == 10841)
            self.h.seed({'F22_NAV_DESIGNATED': state, 'HUD_AG_TARGET_VALID': state})

    def press(self, device, command):
        self.command(device, command, 1)
        self.command(device, command, 0)

    def snapshot(self, now):
        self.h.state.time = now
        self.h.seed({'EFM_PHYSICAL_STAMP': now, 'F22_AP_CLOCK': now, 'EFM_PHYSICAL_WORLD_STAMP': now})
        self.combat_update()
        self.mfd_update()
        s = self.h.lua.table_from({key: self.h.get(key) or 0 for key in self.module.fields.values()})
        s.time = now
        return s

    def run_case(self, identifier):
        case = self.cases[identifier]
        self.ctx.data = self.h.lua.table()
        origin = self.h.state.time
        s = self.snapshot(origin)
        case.start(self.ctx, s)
        result = None
        for tick in range(1, int(case.timeout * 10) + 1):
            s = self.snapshot(origin + tick / 10)
            result = case.step(self.ctx, s, tick / 10)
            if result:
                break
        case.cleanup(self.ctx, s)
        self.assertIsNotNone(result, identifier + ' timed out')
        return result

    def test_all_four_actual_display_routes_complete_menu_return_cycles(self):
        for panel in ('lmfd', 'rmfd', 'cmfd', 'pmfd'):
            with self.subTest(panel=panel):
                self.assertEqual(self.run_case('interface.' + panel + '_menu_roundtrip')[0], 'PASS')

    def test_encoded_button_edges_reach_actual_clickable_command_ids(self):
        self.run_case('interface.lmfd_menu_roundtrip')
        self.assertIn((5, 3013, 5.375), self.commands)
        self.assertIn((5, 3013, 5.25), self.commands)
        self.assertFalse(any(device == 5 and command == 10073 for device, command, _ in self.commands))

    def test_page_and_focus_changes_release_actual_ew_latch_on_every_panel(self):
        for panel in ('lmfd', 'rmfd', 'cmfd', 'pmfd'):
            for kind in ('page', 'focus'):
                with self.subTest(panel=panel, kind=kind):
                    self.assertEqual(self.run_case('interface.' + panel + '_held_' + kind)[0], 'PASS')
                    self.assertEqual(self.h.get('F22_CM_NORMAL_BANK'), 1)

    def test_absent_native_page_readback_never_passes(self):
        case = self.cases['interface.lmfd_menu_roundtrip']
        s = self.snapshot(0)
        case.start(self.ctx, s)
        s.time = 5
        s.F22_LMFD_FORMAT, s.F22_LMFD_PRESENTED_FORMAT = 7, 7
        self.assertEqual(case.step(self.ctx, s, 5)[0], 'FAIL')

    def test_ground_nws_hold_uses_actual_combat_repeat_suppression(self):
        self.h.seed({'EFM_WEIGHT_ON_WHEELS': 1, 'WoW': 1, 'HUD_NWS_ACTIVE': 1})
        self.assertEqual(self.run_case('interface.ground_nws_hold_restore')[0], 'PASS')
        self.assertEqual([value for _, command, value in self.commands if command == 11701], [0, 1])

    def test_ground_case_rejects_airborne_and_stale_frames(self):
        case = self.cases['interface.ground_nws_hold_restore']
        s = self.snapshot(0)
        case.start(self.ctx, s)
        self.assertEqual(case.step(self.ctx, s, 0)[0], 'FAIL')
        self.ctx.data = self.h.lua.table()
        s.EFM_WEIGHT_ON_WHEELS, s.EFM_PHYSICAL_STAMP = 1, -1
        case.start(self.ctx, s)
        self.assertEqual(case.step(self.ctx, s, 0)[0], 'FAIL')

    def test_airborne_tap_clears_designation_without_native_nws_toggle(self):
        self.assertEqual(self.run_case('interface.airborne_undesignate')[0], 'PASS')
        self.assertEqual(self.h.get('F22_NAV_DESIGNATED'), 0)
        self.assertFalse(any(command == 11701 for _, command, _ in self.commands))

    def test_ground_tag_and_unique_schema_are_explicit(self):
        self.assertEqual(len(self.cases), 14)
        self.assertTrue(self.cases['interface.ground_nws_hold_restore'].ground)
        self.assertIsNone(self.cases['interface.airborne_undesignate'].ground)
        fields = list(self.module.fields.values())
        self.assertEqual(len(fields), len(set(fields)))


if __name__ == '__main__':
    unittest.main()
