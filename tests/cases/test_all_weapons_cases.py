"""Live weapons test verdicts require physical events and observed inventory changes."""
import ast
import json
from pathlib import Path
import re
import unittest

from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[2]


class AllWeaponsCases(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.module = self.lua.execute((ROOT / 'tools/diagnostics/AllWeaponsCases.lua').read_text())
        self.cases = {case.id: case for _, case in self.module.cases.items()}
        self.lua.globals().lfs = self.lua.table(writedir=lambda: '')
        self.lua.globals().dofile = lambda _: self.lua.execute(
            (ROOT / 'tools/diagnostics/ConvoyTestDriver.lua').read_text())
        self.commands, self.events = [], {'sdb': 0, 'aam': 0, 'gun': 0}
        self.target = '41.123456,42.654321,100'
        self.context = self.lua.table(data=self.lua.table())
        self.context.command = lambda *args: self.commands.append(args)
        self.context.press = lambda device, command: self.commands.append((device, command, 1))
        self.context.mission = self.mission
        self.s = self.lua.table_from({name: 0 for name in self.module.fields.values()})
        self.s.time = 100

    def mission(self, code):
        if '.count(' in code:
            return str(self.events[re.search(r"count\('([^']+)'", code)[1]])
        if '.target()' in code:
            return self.target
        if 'tostring(F22SuiteFixture.shots)' in code:
            return str(self.events['sdb'])
        return 'OK'

    def start(self, name):
        self.case = self.cases['weapons.' + name]
        self.case.start(self.context, self.s)

    def tick(self, elapsed):
        self.s.time = 100 + elapsed
        return self.case.step(self.context, self.s, elapsed)

    def release_state(self, stored=False):
        self.start('gbu39_gps_stored_release' if stored else 'gbu39_waypoint_release')
        self.context.data.phase = 'release'
        self.context.data.stores, self.context.data.n, self.context.data.e = 8, 1000, 2000
        self.s.F22_SMS_AVAILABLE = 8
        self.s.F22_AG_DELIVERY_TARGET_VALID = 1
        self.s.F22_AG_DELIVERY_TARGET_SOURCE = 2 if stored else 1
        self.s.F22_AG_DELIVERY_TARGET_N, self.s.F22_AG_DELIVERY_TARGET_E = 1000, 2000

    def test_all_starts_cleanup_and_bounded_schema(self):
        self.assertEqual(len(self.cases), 6)
        fields = list(self.module.fields.values())
        self.assertEqual(len(fields), len(set(fields)))
        self.assertLess(len(fields), 200)
        for case in self.cases.values():
            self.context.data = self.lua.table()
            case.start(self.context, self.s)
            case.cleanup(self.context, self.s)

    def test_sdb_needs_shot_inventory_and_native_ack(self):
        self.release_state()
        self.assertIsNone(self.tick(1))
        self.events['sdb'] = 1
        self.assertIsNone(self.tick(2))
        self.s.F22_SMS_AVAILABLE = 7
        self.assertIsNone(self.tick(3))
        self.s.F22_AG_RELEASE_SEQUENCE = 1
        self.assertEqual(self.tick(4)[0], 'PASS')

    def test_sdb_wrong_delivery_source_never_passes_physical_shot(self):
        self.release_state(stored=True)
        self.s.F22_AG_DELIVERY_TARGET_SOURCE = 1
        self.events['sdb'] = 1
        self.s.F22_SMS_AVAILABLE, self.s.F22_AG_RELEASE_SEQUENCE = 7, 1
        self.assertEqual(self.tick(1), ('FAIL', 'release_without_verified_target_source'))

    def test_stored_capture_must_survive_live_designation_clear(self):
        self.start('gbu39_gps_stored_release')
        d = self.context.data
        d.phase, d.n, d.e = 'clear_live', 1000, 2000
        self.s.F22_SMS_AVAILABLE, self.s.F22_SMS_QUANTITY = 8, 1
        self.s.F22_SMS_TARGET_VALID, self.s.F22_SMS_TARGET_SOURCE = 1, 2
        self.s.F22_SMS_TARGET_N, self.s.F22_SMS_TARGET_E = 1000, 2000
        self.s.HUD_AG_TARGET_VALID = 1
        self.assertIsNone(self.tick(1))
        self.assertEqual(d.phase, 'clear_live')
        self.s.HUD_AG_TARGET_VALID = 0
        self.tick(2)
        self.assertEqual(d.phase, 'safe_hold')

    def test_safe_sdb_hold_fails_on_physical_release(self):
        self.release_state()
        self.context.data.phase, self.context.data.since = 'safe_hold', 100
        self.events['sdb'] = 1
        self.assertEqual(self.tick(.5), ('FAIL', 'sdb_released_while_safe'))

    def test_coordinate_entry_requires_owner_ack_before_next_field(self):
        self.start('gbu39_waypoint_release')
        d = self.context.data
        self.tick(.5)
        self.assertEqual(d.phase, 'verify_lat')
        commands = len(self.commands)
        self.tick(1)
        self.assertEqual(len(self.commands), commands)
        self.s.F22_NAV_EDIT_ACK_LAT = d.target.lat
        self.tick(1.1)
        self.assertEqual(d.phase, 'verify_lon')
        self.assertLessEqual(abs(d.target.lat - 41.123456), 1 / 120000)

    def test_invalid_coordinate_fixture_does_not_inject_or_fire(self):
        self.target = 'NaN,42,100'
        self.start('gbu39_waypoint_release')
        self.assertEqual(self.tick(1)[0], 'FAIL')
        self.assertNotIn((16, 10718, 1), self.commands)

    def test_aam_launch_request_is_not_shot(self):
        self.start('aim120_native_release')
        self.context.data.phase, self.context.data.stores = 'release', 2
        self.s.F22_WEAPON_CATEGORY_COUNT = 2
        self.events['aam'] = 1
        self.assertIsNone(self.tick(1))
        self.s.F22_WEAPON_CATEGORY_COUNT = 1
        self.assertEqual(self.tick(2)[0], 'PASS')

    def test_gun_needs_event_and_valid_ammo_decrement(self):
        self.start('gun_native_burst')
        self.context.data.phase, self.context.data.ammo = 'burst', 480
        self.s.F22_GUN_AMMO_VALID, self.s.F22_GUN_AMMO_COUNT = 1, 470
        self.assertIsNone(self.tick(1))
        self.events['gun'] = 1
        self.s.F22_GUN_AMMO_VALID = 0
        self.assertIsNone(self.tick(2))
        self.s.F22_GUN_AMMO_VALID = 1
        self.assertEqual(self.tick(3)[0], 'PASS')
        self.assertIn((16, 10717, 0), self.commands)

    def test_cleanup_attempts_every_release_after_one_dispatch_throws(self):
        self.start('gun_native_burst')
        attempted = []
        def failing(device, command, value):
            attempted.append((device, command, value))
            if command == 10718:
                raise RuntimeError('dispatch failure')
        self.context.command = failing
        with self.assertRaises(Exception):
            self.case.cleanup(self.context, self.s)
        self.assertIn((16, 10717, 0), attempted)
        self.assertIn((16, 10716, 0), attempted)
        self.assertIn((4, 10806, 0), attempted)
        self.assertIn((14, 10621, 0), attempted)

    def test_native_seeker_preparation_rejects_stale_feedback_and_never_fires(self):
        self.start('aim9_native_seeker_preparation')
        d = self.context.data
        d.phase, d.since, d.stores = 'prepare', 100, 2
        for key, value in {'F22_IR_EXPOSED': 1, 'F22_IR_AVAILABLE': 1,
                           'F22_IR_SAMPLE_OWNER': 1, 'F22_IR_SAMPLE_SCHEMA': 1,
                           'F22_IR_SAMPLE_VALID': 1, 'F22_IR_SAMPLE_SEQUENCE': 2,
                           'F22_IR_SAMPLE_TIME': 100, 'F22_IR_SAMPLE_STATION': 0,
                           'F22_IR_SAMPLE_GENERATION': 1, 'F22_IR_STORE_GENERATION': 1}.items():
            self.s[key] = value
        self.assertIsNone(self.tick(1))
        self.assertEqual(d.phase, 'prepare')
        self.s.F22_IR_SAMPLE_TIME = 101
        self.tick(1)
        self.assertEqual(d.phase, 'uncage')
        self.assertNotIn((16, 10718, 1), self.commands)
        self.s.F22_IR_RELEASE_REQUEST = 1
        self.assertEqual(self.tick(1.1)[0], 'FAIL')

    def test_mapping_enumerates_each_method_without_fake_equivalence(self):
        path = ROOT / 'docs/overhaul/parity-20261029/weapons-offline-to-live.json'
        mapping = json.loads(path.read_text())
        actual = set()
        for source in mapping['python_sources']:
            for cls in ast.parse((ROOT / source).read_text(encoding='utf-8-sig')).body:
                if isinstance(cls, ast.ClassDef):
                    actual.update(f'{source}::{cls.name}.{node.name}' for node in cls.body
                                  if isinstance(node, ast.FunctionDef) and node.name.startswith('test_'))
        self.assertSetEqual(actual, {row['offline_test'] for row in mapping['methods']})
        for row in mapping['methods']:
            self.assertFalse(row['equivalent'])
            self.assertTrue(row['reason'])
            self.assertTrue(all(case in self.cases for case in row['live_cases']))


if __name__ == '__main__':
    unittest.main()
