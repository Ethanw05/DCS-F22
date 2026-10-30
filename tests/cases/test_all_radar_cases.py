"""Live-test adjudication: stale telemetry and requests cannot prove sensor effects."""
import ast
import json
from pathlib import Path
import unittest

from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[2]
MODULE = ROOT / 'tools/diagnostics/AllRadarCases.lua'
MAPPING = ROOT / 'docs/overhaul/parity-20261029/radar-offline-to-live.json'


class AllRadarCases(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.module = self.lua.execute(MODULE.read_text(encoding='utf-8'))
        self.cases = {case.id: case for _, case in self.module.cases.items()}
        self.commands = []
        self.context = self.lua.table(data=self.lua.table())
        self.context.command = lambda *args: self.commands.append(args)
        self.context.press = lambda device, command: self.commands.append((device, command, 1))
        self.context.mission = lambda _: 'OK'
        self.s = self.lua.table_from({name: 0 for _, name in self.module.fields.items()})
        self.s.time = 100

    def start(self, name):
        self.case = self.cases['radar.' + name]
        self.case.start(self.context, self.s)

    def tick(self, elapsed):
        self.s.time = 100 + elapsed
        return self.case.step(self.context, self.s, elapsed)

    def air(self, observed=101):
        for key, value in {'F22_AESA_READY': 1, 'F22_AESA_SEQUENCE': 2,
                           'F22_AESA_TIME': 101, 'F22_AESA_DETECTIONS': 1,
                           'F22_RADAR_TRACK_COUNT': 1, 'F22A_01_VALID': 1,
                           'F22A_01_ID': 42, 'F22A_01_TIME': observed,
                           'F22A_01_ASSOCIATION_VALID': 1}.items():
            self.s[key] = value

    def test_schema_unique_bounded_and_every_start_cleanup_runs(self):
        self.assertEqual(len(self.cases), len(self.module.cases))
        names = list(self.module.fields.values())
        self.assertEqual(len(names), len(set(names)))
        self.assertLess(len(names), 260)
        # Includes two sustained 20s GMT runs and the original 40-vehicle scene.
        self.assertLessEqual(sum(case.timeout for case in self.cases.values()), 630)
        for case in self.cases.values():
            self.context.data = self.lua.table()
            case.start(self.context, self.s)
            case.cleanup(self.context, self.s)

    def test_native_ready_and_count_alone_never_pass_detection(self):
        self.start('aa_physical_detection')
        self.air(observed=90)
        self.assertIsNone(self.tick(1))
        self.s.F22A_01_TIME = 101
        self.assertEqual(self.tick(1)[0], 'PASS')

    def test_odd_stale_or_unassociated_native_air_is_not_detection(self):
        self.start('aa_physical_detection')
        self.air()
        self.s.F22_AESA_SEQUENCE = 3
        self.assertIsNone(self.tick(1))
        self.s.F22_AESA_SEQUENCE = 2
        self.s.F22A_01_ASSOCIATION_VALID = 0
        self.assertIsNone(self.tick(1))
        self.s.F22A_01_ASSOCIATION_VALID = 1
        self.assertIsNone(self.tick(3))

    def test_control_sequence_waits_for_state_and_settling(self):
        self.start('aa_search_modes')
        self.assertIsNone(self.tick(.1))
        self.tick(.5)
        self.s.F22_RADAR_MODE_CODE = 3
        self.tick(.6)
        self.assertEqual(self.context.data.index, 1)
        self.tick(.8)
        self.assertEqual(self.context.data.index, 2)
        self.tick(.9)
        self.tick(1.3)
        self.assertEqual(self.context.data.index, 2)

    def test_fixture_failure_is_not_sensor_pass_or_generic_skip(self):
        self.context.mission = lambda _: 'UNAVAILABLE_BAD_SCENE'
        self.start('aa_physical_detection')
        self.assertEqual(self.tick(1), ('FAIL', 'fixture_activation_failed'))
        self.context.mission = lambda _: 'UNAVAILABLE_NO_WATER'
        self.start('sea_track_lifecycle')
        self.assertEqual(self.tick(1), ('SKIP', 'fixture_no_water'))

    def test_physical_cases_refresh_fixture_geometry(self):
        calls = []
        self.context.mission = lambda code: calls.append(code) or 'OK'
        for name in ['aa_physical_detection', 'sam_to_stt', 'tws_soft_selection',
                     'vsr_measured_closure', 'iff_native_reply', 'irst_bearing_detection']:
            self.context.data = self.lua.table()
            self.start(name)
        self.assertEqual(len(calls), 6)
        self.assertTrue(all("activate('air',true)" in code for code in calls))

    def test_iff_requires_new_native_reply_matching_request_generation(self):
        self.start('iff_native_reply')
        self.air()
        self.tick(1)
        for key, value in {'F22_IFF_NATIVE_AVAILABLE': 1, 'F22_IFF_NATIVE_SCHEMA': 2,
                           'F22_IFF_NATIVE_TIME': 102, 'F22_IFF_NATIVE_REQUEST': 5,
                           'F22_IFF_NATIVE_COUNT': 1, 'F22_AESA_GENERATION': 3,
                           'F22_IFF_NATIVE_01_RAW_STATUS': 1, 'F22_IFF_NATIVE_01_IDENTITY': 1,
                           'F22_IFF_NATIVE_01_TRACK': 42, 'F22_IFF_NATIVE_01_REQUEST': 4,
                           'F22_IFF_NATIVE_01_RADAR_GENERATION': 3,
                           'F22_IFF_NATIVE_01_RECEIVED_TIME': 102}.items():
            self.s[key] = value
        self.assertIsNone(self.tick(2))
        self.s.F22_IFF_NATIVE_01_REQUEST = 5
        self.s.F22_IFF_NATIVE_01_RECEIVED_TIME = 100
        self.assertIsNone(self.tick(2))
        self.s.F22_IFF_NATIVE_01_RECEIVED_TIME = 102
        self.assertEqual(self.tick(2)[0], 'PASS')

    def test_datalink_submission_does_not_claim_delivery(self):
        self.start('link16_ppli_submission')
        self.s.F22_LINK16_TX_READY = 1
        self.s.F22_LINK16_TX_ENABLED = 1
        self.assertIsNone(self.tick(1))
        self.s.F22_LINK16_PPLI_SUBMITTED = 1
        self.assertEqual(self.tick(1), ('PASS', 'native_ppli_submission_only_delivery_not_verified'))
        self.start('link16_peer_delivery')
        self.assertEqual(self.tick(1)[0], 'SKIP')

    def test_datalink_receive_accepts_stable_odd_publication_sequence(self):
        # NativeDatalink clears to zero while writing and increments once on
        # commit; unlike AESA/IFF, a valid committed DL sequence can be odd.
        self.start('datalink_receive')
        for key, value in {'F22_DATALINK_NATIVE_READY': 1, 'F22_DATALINK_RX_MESSAGES': 1,
                           'F22_DATALINK_ACCEPTED_REPORTS': 1, 'F22_DL_RX_COUNT': 1,
                           'F22_DL_RX_SCHEMA': 2, 'F22_DL_RX_TIME': 101,
                           'F22_DL_RX_SEQUENCE': 3}.items():
            self.s[key] = value
        self.assertEqual(self.tick(1)[0], 'PASS')

    def test_gmt_lock_loss_and_request_change_fail_sustained_track(self):
        self.start('gmt_track_lifecycle')
        self.context.data.phase = 'hold'
        self.context.data.id, self.context.data.request = 42, 5
        self.context.data.epoch, self.context.data.observed, self.context.data.hold = 2, 101, 101
        for key, value in {'F22_AG_NATIVE_TRACK_VALID': 1, 'F22_AG_NATIVE_TRACK_ASSOCIATION_VALID': 1,
                           'F22_AG_DESIGNATION_VALID': 1, 'F22_AG_DESIGNATION_LIVE': 1,
                           'F22_AG_NATIVE_TRACK_ID': 42, 'F22_AG_NATIVE_TRACK_REQUEST_SEQUENCE': 5,
                           'F22_AG_NATIVE_SOURCE_EPOCH': 2, 'F22_AG_NATIVE_TRACK_TIME': 102}.items():
            self.s[key] = value
        self.assertIsNone(self.tick(2))
        self.s.F22_AG_NATIVE_TRACK_REQUEST_SEQUENCE = 6
        self.assertEqual(self.tick(2)[0], 'FAIL')
        self.s.F22_AG_NATIVE_TRACK_REQUEST_SEQUENCE = 5
        self.assertEqual(self.tick(3)[0], 'FAIL')

    def test_gmt_configuration_yields_between_mode_and_bezel_commands(self):
        self.start('gmt_track_lifecycle')
        self.assertEqual(self.commands, [(16, 10736, 1)])
        self.tick(.1)
        self.assertEqual(len(self.commands), 1)
        for elapsed in (.4, .8, 1.2, 1.6, 2, 2.4, 2.8):
            before = len(self.commands)
            self.tick(elapsed)
            self.assertEqual(len(self.commands), before + 1)
        self.s.F22_AG_MODE = 1
        self.assertEqual(self.tick(3.2), ('FAIL', 'ground_mode_selection_not_observed'))
        self.s.F22_AG_MODE = 2
        self.assertIsNone(self.tick(3.2))
        self.assertEqual(self.context.data.phase, 'search')

    def test_dedicated_gmt_capture_is_bounded_and_uses_existing_case(self):
        self.lua.globals().radar = self.module
        self.lua.execute("lfs={writedir=function()return ''end}; dofile=function()return radar end")
        diagnostic = self.lua.execute((MODULE.parent / 'GMTDiagnostic.lua').read_text())
        self.assertEqual(len(diagnostic.cases), 2)
        self.assertEqual(diagnostic.cases[1].id, 'radar.gmt_convoy_lifecycle')
        names = list(diagnostic.fields.values())
        self.assertLessEqual(len(names), 1024)
        self.assertEqual(len(names), len(set(names)))
        self.assertIn('F22_AG_GMT_64_TIME', names)
        transitions = []
        self.context.transition = transitions.append
        diagnostic.cases[1].start(self.context, self.s)
        self.assertEqual(self.context.data.maximum_contacts, 64)
        diagnostic.cases[2].start(self.context, self.s)
        self.assertEqual(transitions, ['gmt_slow'])
        diagnostic.cases[2].step(self.context, self.s, 17)
        self.assertEqual(self.context.data.maximum_contacts, 64)

    def test_incomplete_native_features_explicit_skip(self):
        for name in ['coherent_sar', 'lpi_enemy_rwr_effect', 'link16_airtrack_transmit']:
            self.start(name)
            self.assertEqual(self.tick(0)[0], 'SKIP')

    def test_mapping_covers_every_related_offline_method_without_equivalence_claim(self):
        mapping = json.loads(MAPPING.read_text(encoding='utf-8'))
        actual = set()
        for source in mapping['python_sources']:
            tree = ast.parse((ROOT / source).read_text(encoding='utf-8-sig'))
            for cls in tree.body:
                if isinstance(cls, ast.ClassDef):
                    actual.update(f'{source}::{cls.name}.{node.name}' for node in cls.body
                                  if isinstance(node, ast.FunctionDef) and node.name.startswith('test_'))
        mapped = {row['offline_test'] for row in mapping['methods']}
        self.assertSetEqual(actual, mapped)
        for row in mapping['methods']:
            self.assertTrue(row['reason'])
            self.assertFalse(row['equivalent'])
            self.assertTrue(all(case in self.cases for case in row['live_cases']))


if __name__ == '__main__':
    unittest.main()
