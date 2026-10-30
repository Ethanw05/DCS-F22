"""Independent persisted-evidence checks; these fixtures are not DCS flights."""
import hashlib
import importlib.util
import json
from pathlib import Path
import tempfile
import subprocess
import sys
import unittest


ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location('all_systems_report', ROOT / 'tools/all_systems_report.py')
REPORT = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(REPORT)


class AllSystemsReport(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory(prefix='f22_report_')
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.path = self.root / 'F22-All-Systems-test.json'
        self.source = self.root / 'installed.lua'
        self.source.write_text('installed build')
        self.manifest = {str(self.source): hashlib.sha256(self.source.read_bytes()).hexdigest()}
        self.case = {'id': 'flight.physical_owner', 'status': 'PASS', 'reason': 'observed',
                     'started': 0, 'ended': .2, 'phase': 'air'}
        self.cases = [self.case]
        self.samples = [self.sample(time) for time in (0, .1, .2)]

    def sample(self, time, **extra):
        return dict({'case': self.case['id'], 'time': time, 'EFM_POWER_OWNER': 1,
                     'EFM_PHYSICAL_VALID': 1, 'EFM_PHYSICAL_GENERATION': 1,
                     'EFM_PHYSICAL_CLOCK_KIND': 1, 'EFM_PHYSICAL_STAMP': 100 + time,
                     'F22_AP_CLOCK': 100 + time}, **extra)

    def save(self, hook_status=None):
        counts = {status: sum(case['status'] == status for case in self.cases) for status in REPORT.STATUSES}
        self.document = {'scenario': 'all', 'cases': self.cases, 'counts': counts,
                         'status': hook_status or REPORT.derived_status(counts)}
        self.path.write_text(json.dumps(self.document))
        journal = []
        for case in self.cases:
            if case['status'] != 'NOT_RUN':
                journal.append({'id': case['id'], 'status': 'RUNNING', 'started': case['started'], 'phase': 'air'})
            journal.append(case)
        self.path.with_suffix('.jsonl').write_text('\n'.join(json.dumps(row) for row in journal) + '\n')
        self.path.with_suffix('.samples.jsonl').write_text('\n'.join(json.dumps(row) for row in self.samples) + '\n')
        self.path.with_suffix('.identity.json').write_text(json.dumps(self.manifest))

    def analyze(self):
        return REPORT.analyze_all(self.path)

    def test_observed_physical_owner_pass_does_not_claim_loaded_identity(self):
        self.samples[1]['numeric_looking_text'] = '00123'
        self.save()
        result = self.analyze()
        self.assertEqual(result['status'], 'PASS')
        self.assertEqual(result['validation_status'], 'CONSISTENT')
        self.assertFalse(result['current_disk_identity']['loaded_identity_verified'])

    def test_status_cannot_pass_with_skip_or_failure(self):
        for status in ('SKIP', 'FAIL', 'ERROR', 'NOT_RUN'):
            self.case['status'] = status
            self.save('PASS')
            result = self.analyze()
            self.assertEqual(result['status'], 'FAIL')
            self.assertIn('report_status_mismatch', result['errors'])

    def test_duplicate_ids_and_counts_mismatch_are_rejected(self):
        self.cases.append(dict(self.case))
        self.save()
        result = self.analyze()
        self.assertIn('missing_or_duplicate_case_id', result['errors'])
        self.document['counts']['PASS'] = 0
        self.path.write_text(json.dumps(self.document))
        self.assertIn('report_counts_mismatch', self.analyze()['errors'])

    def test_boolean_count_is_not_a_valid_integer_count(self):
        self.save()
        self.document['counts']['PASS'] = True
        self.path.write_text(json.dumps(self.document))
        self.assertIn('report_counts_mismatch', self.analyze()['errors'])

    def test_case_and_sample_clock_reversals_are_rejected(self):
        self.samples[2]['time'] = .05
        self.save()
        self.assertIn('sample_clock_invalid_or_reversed', self.analyze()['errors'])
        self.case['started'], self.case['ended'] = 1, 0
        self.save()
        self.assertIn('flight.physical_owner:invalid_case_clock', self.analyze()['errors'])

    def test_unrelated_case_samples_never_establish_pass(self):
        self.cases.append({'id': 'other', 'status': 'FAIL', 'reason': 'failed',
                           'started': .3, 'ended': .5, 'phase': 'air'})
        for row in self.samples:
            row['case'] = 'other'
        self.save()
        result = self.analyze()
        self.assertIn('flight.physical_owner:pass_without_case_observations', result['errors'])
        self.assertIn('flight.physical_owner', result['failed_rechecks'])

    def test_journal_terminal_disagreement_is_rejected(self):
        self.save()
        path = self.path.with_suffix('.jsonl')
        path.write_text(path.read_text().replace('"status": "PASS"', '"status": "FAIL"'))
        self.assertIn('flight.physical_owner:journal_terminal_mismatch', self.analyze()['errors'])

    def test_missing_companion_and_truncated_json_are_explicit_errors(self):
        self.save()
        self.path.with_suffix('.samples.jsonl').write_text('{"time":')
        self.assertEqual(self.analyze()['status'], 'ERROR')
        self.path.with_suffix('.jsonl').unlink()
        self.assertEqual(self.analyze()['status'], 'ERROR')

    def test_nonfinite_json_is_rejected(self):
        self.samples[1]['F22_AP_CLOCK'] = float('nan')
        self.save()
        self.assertEqual(self.analyze()['status'], 'ERROR')

    def test_current_disk_drift_is_separate_from_recorded_flight_verdict(self):
        self.save()
        self.source.write_text('later edit after flight')
        result = self.analyze()
        self.assertEqual(result['status'], 'PASS')
        self.assertEqual(result['current_disk_identity']['status'], 'CURRENT_DISK_DIFFERS')
        self.assertFalse(result['current_disk_identity']['loaded_identity_verified'])

    def hold(self):
        self.case.update(id='flight.altitude_hold', ended=25)
        self.samples = [self.sample(index / 4, export_alt=2000, F22_AP_ALT=1800 * 3.280839895,
                                    F22_ALT_BARO_FT=1800*3.280839895, F22_ALT_BARO_VALID=1,
                                    F22_ALT_BARO_STAMP=index/4,
                                    F22_AP_ACTIVE=1, F22_AP_PITCH_MODE=2) for index in range(101)]

    def test_hold_requires_physical_altitude_stability_not_active_flag(self):
        self.hold()
        self.save()
        self.assertEqual(self.analyze()['status'], 'PASS')
        self.samples[80]['export_alt'] += 61
        self.save()
        self.assertEqual(self.analyze()['status'], 'FAIL')

    def test_hold_sampling_gap_is_not_twenty_seconds_of_evidence(self):
        self.hold()
        self.samples = [row for row in self.samples if not 10 < row['time'] < 15]
        self.save()
        self.assertEqual(self.analyze()['domain_rechecks'][0]['reason'], 'hold_sampling_gap')

    def test_com_requires_native_validity_and_ordered_tune_volume_power_restore(self):
        self.case.update(id='nav.com1.ufc_tune_volume_power', ended=.4)
        settings = [(251000000, .8, 1), (306000000, .8, 1), (306000000, .5, 1),
                    (306000000, .5, 0), (251000000, .8, 1)]
        self.samples = [self.sample(index / 10, F22_COM_RESULT_SEQUENCE=2,
                                    F22_COM_RESULT_TIME=index / 10, F22_COM_REQUEST_GENERATION=1,
                                    F22_COM_RESULT_GENERATION=1, F22_COM_NATIVE_READY=1,
                                    F22_COM1_READBACK_VALID=1, F22_COM1_TUNED_HZ=hz + 461, F22_COM1_NOMINAL_HZ=hz,
                                    F22_COM1_ACTUAL_VOLUME=volume, F22_COM1_ACTUAL_ON=on)
                        for index, (hz, volume, on) in enumerate(settings)]
        self.save()
        self.assertEqual(self.analyze()['status'], 'PASS')
        for row in self.samples:
            row['F22_COM1_READBACK_VALID'] = 0
        self.save()
        self.assertEqual(self.analyze()['status'], 'FAIL')

    def test_com_nominal_channel_alone_cannot_qualify_physical_readback(self):
        row = dict(time=10, F22_COM_RESULT_SEQUENCE=2, F22_COM_RESULT_TIME=10,
                   F22_COM_REQUEST_GENERATION=1, F22_COM_RESULT_GENERATION=1,
                   F22_COM_NATIVE_READY=1, F22_COM1_READBACK_VALID=1,
                   F22_COM1_NOMINAL_HZ=306000000, F22_COM1_TUNED_HZ=306000011)
        self.assertTrue(REPORT.com_valid(row, 1))
        for physical in [305998999, 306001001, 306025000, None, float('nan')]:
            row['F22_COM1_TUNED_HZ'] = physical
            self.assertFalse(REPORT.com_valid(row, 1), physical)
        row.update(F22_COM1_NOMINAL_HZ=306000011, F22_COM1_TUNED_HZ=306000011)
        self.assertFalse(REPORT.com_valid(row, 1))
        row.update(F22_COM1_NOMINAL_HZ=306000000, F22_COM1_TUNED_HZ=306001000)
        self.assertTrue(REPORT.com_valid(row, 1))
        row['F22_COM1_READBACK_VALID'] = 0
        self.assertFalse(REPORT.com_valid(row, 1))

    def test_release_requires_same_case_mission_receipt_and_inventory_drop(self):
        self.case['id'] = 'weapons.gbu39_waypoint_release'
        self.samples = [self.sample(index / 10, F22_SMS_AVAILABLE=inventory, mission_sdb_shots=shots)
                        for index, (inventory, shots) in enumerate([(2, 0), (8, 0), (7, 1)])]
        self.save()
        self.assertEqual(self.analyze()['status'], 'PASS')
        self.samples[2]['mission_sdb_shots'] = 0
        self.save()
        self.assertEqual(self.analyze()['status'], 'FAIL')

    def test_counter_reset_does_not_count_as_weapon_release(self):
        self.case['id'] = 'weapons.gbu39_waypoint_release'
        self.samples = [self.sample(index / 10, F22_SMS_AVAILABLE=inventory, mission_sdb_shots=shots)
                        for index, (inventory, shots) in enumerate([(8, 5), (7, 0), (7, 0)])]
        self.save()
        result = self.analyze()
        self.assertEqual(result['status'], 'FAIL')
        self.assertEqual(result['domain_rechecks'][0]['reason'], 'mission_event_counter_reversed')

    def test_gun_uses_actual_burst_event_field(self):
        self.case['id'] = 'weapons.gun_native_burst'
        self.samples = [self.sample(index / 10, F22_GUN_AMMO_COUNT=count, mission_gun_bursts=bursts)
                        for index, (count, bursts) in enumerate([(480, 0), (480, 0), (460, 1)])]
        self.save()
        self.assertEqual(self.analyze()['status'], 'PASS')

    def test_cli_all_branch_does_not_fall_through_to_convoy_csv(self):
        self.save()
        completed = subprocess.run([sys.executable, str(ROOT / 'tools/convoy_flight_test.py'),
                                    '--analyze', str(self.path)], capture_output=True, text=True, check=False)
        self.assertEqual(completed.returncode, 0, completed.stderr)
        self.assertEqual(json.loads(completed.stdout)['validation_status'], 'CONSISTENT')

    def test_legacy_missing_mission_receipts_are_unverifiable_not_physical_pass(self):
        self.case['id'] = 'weapons.gbu39_gmt_release'
        self.samples = [self.sample(index / 10, F22_SMS_AVAILABLE=8 - index) for index in range(3)]
        self.save()
        result = self.analyze()
        self.assertEqual(result['status'], 'INCOMPLETE')
        self.assertEqual(result['hook_status'], 'PASS')
        self.assertEqual(result['domain_rechecks'][0]['status'], 'UNVERIFIABLE')

    def test_unimplemented_predicate_does_not_masquerade_as_independent_pass(self):
        self.case['id'] = 'nav.other'
        self.samples = [self.sample(index / 10) for index in range(3)]
        self.save()
        self.assertEqual(self.analyze()['status'], 'INCOMPLETE')


if __name__ == '__main__':
    unittest.main()
