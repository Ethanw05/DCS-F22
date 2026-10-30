"""Execute the live case state machines; mocks here do not qualify DCS behavior."""
import ast
import json
import unittest
from pathlib import Path

from lupa.lua51 import LuaRuntime


ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'tools/diagnostics/AllFlightEWCases.lua'


class LiveFlightEW(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.module = self.lua.execute(SOURCE.read_text(encoding='utf-8'))
        self.cases = {case.id: case for case in self.module.cases.values()}
        self.commands = []
        self.ctx = self.lua.table_from({
            'data': self.lua.table(),
            'press': lambda device, command: self.commands.append((device, command)),
            'mission': lambda code: 'OK',
        })

    def snapshot(self, **values):
        return self.lua.table_from(values)

    def start(self, name, **values):
        case = self.cases[name]
        s = self.snapshot(**values)
        if case.start:
            case.start(self.ctx, s)
        return case, s

    def test_schema_ids_and_fields_are_unique_and_bounded(self):
        cases = list(self.module.cases.values())
        self.assertEqual(len(cases), len(self.cases))
        self.assertGreaterEqual(len(cases), 25)
        fields = list(self.module.fields.values())
        self.assertEqual(len(fields), len(set(fields)))
        self.assertTrue(all(isinstance(key, str) for key in fields))
        self.assertTrue(all(0 < case.timeout <= 75 for case in cases))
        self.assertTrue(self.cases['terminal.mws_approach'].terminal)

    def test_crosswalk_references_real_cases_and_every_scoped_python_test(self):
        path = ROOT / 'docs/overhaul/parity-20261029/flight-ew-offline-to-live.json'
        entries = json.loads(path.read_text(encoding='utf-8'))['entries']
        identifiers = {entry['offline_test'] for entry in entries}
        self.assertEqual(len(identifiers), len(entries))
        for entry in entries:
            for case in entry['live_case_ids'] + entry.get('related_live_case_ids', []):
                self.assertIn(case, self.cases)
            self.assertTrue(entry['limitation'])
        files = {entry['offline_test'].split('::')[0] for entry in entries
                 if entry['offline_test'].startswith('tests/cases/')}
        for file in files:
            tree = ast.parse((ROOT / file).read_text(encoding='utf-8'))
            for cls in (node for node in tree.body if isinstance(node, ast.ClassDef)):
                for method in (node for node in cls.body if isinstance(node, ast.FunctionDef)
                               and node.name.startswith('test_')):
                    self.assertIn(f'{file}::{cls.name}::{method.name}', identifiers)

    def test_cycle_requires_observation_visits_all_states_and_restores(self):
        case, s = self.start('ew.cm_modes', F22_CM_MODE=2)
        self.assertEqual(self.commands, [(20, 11107)])
        self.assertIsNone(case.step(self.ctx, s, .3))
        for elapsed, mode in [(1, 3), (2, 1)]:
            s.F22_CM_MODE = mode
            self.assertIsNone(case.step(self.ctx, s, elapsed))
        s.F22_CM_MODE = 2
        self.assertEqual(case.step(self.ctx, s, 3)[0], 'PASS')
        case.cleanup(self.ctx, s)
        self.assertEqual(len(self.commands), 3)

    def test_invalid_cycle_state_cannot_issue_controls(self):
        case, s = self.start('ew.cm_modes', F22_CM_MODE=float('nan'))
        self.assertEqual(case.step(self.ctx, s, 1)[0], 'FAIL')
        case.cleanup(self.ctx, s)
        self.assertEqual(self.commands, [])

    def test_physical_stamp_uses_fm_clock_and_rejects_stale(self):
        case = self.cases['flight.physical_owner']
        s = self.snapshot(time=1000, F22_AP_CLOCK=10, EFM_PHYSICAL_STAMP=9.9,
                          EFM_POWER_OWNER=1, EFM_PHYSICAL_VALID=1,
                          EFM_PHYSICAL_GENERATION=1, EFM_PHYSICAL_CLOCK_KIND=1)
        self.assertEqual(case.step(self.ctx, s, 1)[0], 'PASS')
        s.EFM_PHYSICAL_STAMP = 9.7
        self.assertEqual(case.step(self.ctx, s, 6)[0], 'FAIL')

    def test_ap_active_without_hold_fails(self):
        case, s = self.start('flight.altitude_hold', export_alt=3000, F22_ALT_BARO_FT=2800*3.280839895, F22_ALT_BARO_VALID=1, F22_ALT_BARO_STAMP=5, time=5)
        s.F22_AP_ACTIVE, s.F22_AP_PITCH_MODE, s.F22_AP_ALT = 1, 2, 2800*3.280839895
        s.export_alt = 3061
        self.assertEqual(case.step(self.ctx, s, 5), ('FAIL', 'physical_hold_exceeded_60m'))
        case.cleanup(self.ctx, s)
        self.assertEqual(self.commands[-1], (25, 10950))

    def test_ap_requires_twenty_seconds_and_enough_samples(self):
        case, s = self.start('flight.altitude_hold', export_alt=3000, F22_ALT_BARO_FT=2800*3.280839895, F22_ALT_BARO_VALID=1, F22_ALT_BARO_STAMP=5, time=5)
        s.F22_AP_ACTIVE, s.F22_AP_PITCH_MODE, s.F22_AP_ALT = 1, 2, 2800*3.280839895
        for elapsed in range(5, 25):
            self.assertIsNone(case.step(self.ctx, s, elapsed))
        self.assertEqual(case.step(self.ctx, s, 25)[0], 'PASS')

    def test_single_requires_independent_export_decrement(self):
        case, s = self.start('ew.direct_chaff', F22_CHAFF_COUNT=100, export_chaff=100)
        s.F22_CHAFF_COUNT = 99
        self.assertIsNone(case.step(self.ctx, s, 1))
        s.export_chaff = 99
        self.assertEqual(case.step(self.ctx, s, 2)[0], 'PASS')

    def test_self_test_must_observe_inhibit_then_recovery(self):
        case, s = self.start('ew.cm_self_test', F22_CM_SELF_TEST=0, F22_CM_READY=1)
        self.assertIsNone(case.step(self.ctx, s, 2))
        s.F22_CM_SELF_TEST, s.F22_CM_READY = 1, 0
        self.assertIsNone(case.step(self.ctx, s, .3))
        s.F22_CM_SELF_TEST, s.F22_CM_READY = 0, 1
        self.assertEqual(case.step(self.ctx, s, 2)[0], 'PASS')

    def test_program_needs_execution_completion_and_exact_both_counts(self):
        case, s = self.start('ew.cm_program', F22_CM_NORMAL_BANK=1,
                            F22_CHAFF_COUNT=100, F22_FLARE_COUNT=100,
                            export_chaff=100, export_flare=100,
                            F22_CM_PROGRAM_1_CHAFF=1, F22_CM_PROGRAM_1_FLARE=1,
                            F22_CM_PROGRAM_1_REPETITIONS=4, F22_CM_STARTED_SEQUENCE=2)
        s.F22_CM_PROGRAM_RUNNING = 0
        self.assertIsNone(case.step(self.ctx, s, 1))
        s.F22_CM_PROGRAM_RUNNING, s.F22_CM_STARTED_SEQUENCE = 1, 3
        self.assertIsNone(case.step(self.ctx, s, 2))
        s.F22_CM_PROGRAM_RUNNING, s.F22_CM_COMPLETED_SEQUENCE = 0, 3
        s.F22_CHAFF_COUNT, s.F22_FLARE_COUNT = 96, 96
        self.assertIsNone(case.step(self.ctx, s, 3))
        s.export_chaff, s.export_flare = 96, 96
        self.assertEqual(case.step(self.ctx, s, 4)[0], 'PASS')

    def test_ecm_control_needs_actual_host_readback_and_restoration(self):
        case, s = self.start('ew.ecm_native_control', F22_ECM_REQUESTED=0)
        s.F22_ECM_REQUESTED, s.F22_ECM_ACTIVE = 1, 0
        s.F22_ECM_CONTROL_READY, s.F22_ECM_HOST_VALID, s.F22_ECM_PENDING = 1, 1, 0
        self.assertIsNone(case.step(self.ctx, s, 1))
        s.F22_ECM_ACTIVE = 1
        self.assertIsNone(case.step(self.ctx, s, 2))
        s.F22_ECM_REQUESTED, s.F22_ECM_ACTIVE = 0, 0
        self.assertEqual(case.step(self.ctx, s, 3)[0], 'PASS')

    def test_ecm_common_effect_cannot_pass_on_switch_ack_alone(self):
        case, s = self.start('ew.ecm_common_effect', F22_ECM_REQUESTED=0, F22_ECM_EFFECT_TIME=10)
        s.F22_ECM_ACTIVE, s.F22_ECM_HOST_VALID = 1, 1
        self.assertIsNone(case.step(self.ctx, s, 1))
        s.F22_ECM_TRANSMITTING_VALID, s.F22_ECM_TRANSMITTING = 1, 1
        s.F22_ECM_DISPLAY_STATE, s.F22_ECM_EFFECT_TIME = 3, 11
        self.assertEqual(case.step(self.ctx, s, 2)[0], 'PASS')
        self.assertEqual(self.cases['ew.ecm_receiver_effect'].step()[0], 'SKIP')

    def test_terminal_mws_requires_new_approach_evidence(self):
        case, s = self.start('terminal.mws_approach', F22_MWS_NATIVE_EVIDENCE_TIME=10)
        s.F22_MWS_NATIVE_READY, s.F22_MWS_READY, s.F22_MWS_ALERT = 1, 1, 1
        s.F22_MWS_FRESH_COUNT, s.F22_MWS_NATIVE_THREAT_COUNT = 1, 1
        self.assertIsNone(case.step(self.ctx, s, 1))
        s.F22_MWS_NATIVE_EVIDENCE_TIME = 11
        self.assertEqual(case.step(self.ctx, s, 2)[0], 'PASS')


if __name__ == '__main__':
    unittest.main()
