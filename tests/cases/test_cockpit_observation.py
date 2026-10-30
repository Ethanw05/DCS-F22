"""Operator IPC boundaries, with real temporary files and no cockpit control ports."""
import contextlib
import importlib.util
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest import mock


ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location('cockpit_operator', ROOT / 'tools/cockpit_observation.py')
IPC = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(IPC)


class CockpitOperator(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.directory = Path(self.temp.name)
        self.write('cockpit-ack.txt', '0|READY|/session/report')
        self.write('cockpit-request.txt', '0|IDLE|\n')
        self.write('cockpit-status.txt', '10|IDLE')
        self.write('cockpit-latest.json', json.dumps({'time': 10, 'TEXT': '001', 'VALUE': 0}))

    def write(self, name, text):
        (self.directory / name).write_text(text, encoding='utf-8')

    def test_default_profile_is_normal_saved_games_dcs(self):
        self.assertEqual(IPC.DEFAULT_DIRECTORY, Path.home() / 'Saved Games/DCS/Scripts/F22ConvoyTest')

    def test_atomic_utf8_request_matches_exact_protocol_without_bom(self):
        value = IPC.submit(self.directory, 'BEGIN', 'cockpit.lmfd.menu')
        self.assertEqual(value['state'], 'SUBMITTED_NOT_ACKNOWLEDGED')
        self.assertEqual((self.directory / 'cockpit-request.txt').read_bytes(),
                         b'1|BEGIN|cockpit.lmfd.menu\n')
        self.assertFalse((self.directory / '.cockpit-operator.lock').exists())
        self.assertEqual(list(self.directory.glob('.cockpit-request-*.tmp')), [])

    def test_pending_request_cannot_be_overwritten(self):
        IPC.submit(self.directory, 'BEGIN', 'cockpit.first')
        before = (self.directory / 'cockpit-request.txt').read_bytes()
        with self.assertRaisesRegex(ValueError, 'unacknowledged'):
            IPC.submit(self.directory, 'END', 'PASS', 'visible evidence')
        self.assertEqual((self.directory / 'cockpit-request.txt').read_bytes(), before)

    def test_next_request_requires_matching_ack_and_preserves_reason_text(self):
        IPC.submit(self.directory, 'BEGIN', 'cockpit.first')
        self.write('cockpit-ack.txt', '1|OK|BEGIN|10.1')
        result = IPC.submit(self.directory, 'END', 'PASS', 'Page rendered; café text observed')
        self.assertEqual(result['sequence'], 2)
        self.assertEqual((self.directory / 'cockpit-request.txt').read_bytes(),
                         '2|END|PASS|Page rendered; café text observed\n'.encode('utf-8'))

    def test_ack_ahead_wrong_action_or_malformed_never_overwrites(self):
        for ack in ('1|OK|BEGIN|10', '0|READY', '0|OK|BEGIN|NaN', '0|READY|a|extra'):
            with self.subTest(ack=ack):
                self.write('cockpit-ack.txt', ack)
                with self.assertRaises(ValueError):
                    IPC.submit(self.directory, 'BEGIN', 'cockpit.nope')
                self.assertEqual((self.directory / 'cockpit-request.txt').read_text(), '0|IDLE|\n')
        self.write('cockpit-request.txt', '1|BEGIN|cockpit.first\n')
        self.write('cockpit-ack.txt', '1|OK|SLOT|10')
        with self.assertRaisesRegex(ValueError, 'previous action'):
            IPC.submit(self.directory, 'END', 'PASS', 'observed')

    def test_single_line_whitelists_and_byte_limits_block_injection(self):
        invalid = [('BEGIN', 'other.case', ''), ('BEGIN', 'cockpit.' + 'a' * 100, ''),
                   ('BEGIN', 'cockpit.a\n2|SLOT|air', ''), ('BEGIN', 'cockpit.a', 'ignored'),
                   ('END', 'MAYBE', 'reason'), ('END', 'PASS', ''), ('END', 'PASS', 'a|b'),
                   ('END', 'PASS', 'line\nline'), ('END', 'PASS', 'é' * 600),
                   ('FIXTURE', "air');evil()", ''), ('SLOT', 'ground', ''),
                   ('FINISH', 'argument', ''), ('COMMAND', '123', '')]
        for action, argument, reason in invalid:
            with self.subTest(action=action, argument=argument):
                with self.assertRaises(ValueError):
                    IPC.request_bytes(1, action, argument, reason)

    def test_all_permitted_scene_and_slot_arguments_format_without_code(self):
        for fixture in IPC.FIXTURES:
            self.assertEqual(IPC.request_bytes(1, 'FIXTURE', fixture),
                             f'1|FIXTURE|{fixture}\n'.encode())
        for phase in ('air', 'approach'):
            self.assertEqual(IPC.request_bytes(1, 'SLOT', phase), f'1|SLOT|{phase}\n'.encode())
        self.assertEqual(IPC.request_bytes(1, 'FINISH'), b'1|FINISH|\n')

    def test_operator_lock_prevents_second_process_reusing_ack(self):
        self.write('.cockpit-operator.lock', '')
        with self.assertRaisesRegex(ValueError, 'another operator'):
            IPC.submit(self.directory, 'BEGIN', 'cockpit.locked')
        self.assertTrue((self.directory / '.cockpit-operator.lock').exists())
        self.assertEqual((self.directory / 'cockpit-request.txt').read_text(), '0|IDLE|\n')

    def test_atomic_replace_failure_keeps_previous_request_and_cleans_own_temp(self):
        with mock.patch.object(IPC.os, 'replace', side_effect=PermissionError('busy')):
            with self.assertRaises(PermissionError):
                IPC.submit(self.directory, 'BEGIN', 'cockpit.locked')
        self.assertEqual((self.directory / 'cockpit-request.txt').read_text(), '0|IDLE|\n')
        self.assertFalse((self.directory / '.cockpit-operator.lock').exists())
        self.assertEqual(list(self.directory.glob('.cockpit-request-*.tmp')), [])

    def test_finished_or_exhausted_sessions_cannot_accept_more_requests(self):
        for sequence, action, request in [(1, 'FINISH', '1|FINISH|\n'),
                                           (10000, 'END', '10000|END|PASS|observed\n')]:
            self.write('cockpit-request.txt', request)
            self.write('cockpit-ack.txt', f'{sequence}|OK|{action}|20')
            with self.assertRaises(ValueError):
                IPC.submit(self.directory, 'BEGIN', 'cockpit.late')

    def test_compact_latest_preserves_types_and_reports_missing_fields(self):
        result = IPC.latest(self.directory, 'TEXT,VALUE,MISSING')
        self.assertEqual(result['values'], {'time': 10, 'TEXT': '001', 'VALUE': 0})
        self.assertEqual(result['missing'], ['case', 'MISSING'])
        with self.assertRaises(ValueError):
            IPC.latest(self.directory, 'VALUE,')

    def test_invalid_latest_and_protocol_files_are_explicit_errors(self):
        for sample in ('{"time":NaN}', '{"time":true}', '{"time":{}}', '[]'):
            self.write('cockpit-latest.json', sample)
            with self.assertRaises(ValueError):
                IPC.latest(self.directory)
        for payload in (b'\xef\xbb\xbf0|IDLE|\n', b'0|IDLE|\n1|BEGIN|cockpit.two', b'x' * 1025):
            (self.directory / 'cockpit-request.txt').write_bytes(payload)
            with self.assertRaises(ValueError):
                IPC.submit(self.directory, 'BEGIN', 'cockpit.invalid')

    def test_status_reports_pending_without_writing_or_acknowledging(self):
        IPC.submit(self.directory, 'BEGIN', 'cockpit.pending')
        before = {path.name: path.read_bytes() for path in self.directory.iterdir()}
        value = IPC.status(self.directory)
        self.assertTrue(value['pending'])
        self.assertEqual(value['active'], 'IDLE')
        self.assertEqual(before, {path.name: path.read_bytes() for path in self.directory.iterdir()})

    def test_cli_outputs_submission_then_pending_error_without_control_side_effect(self):
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            first = IPC.main(['--directory', str(self.directory), 'begin', 'cockpit.cli'])
            second = IPC.main(['--directory', str(self.directory), 'fixture', 'emitters'])
        rows = [json.loads(row) for row in output.getvalue().splitlines()]
        self.assertEqual((first, second), (0, 1))
        self.assertEqual(rows[0]['state'], 'SUBMITTED_NOT_ACKNOWLEDGED')
        self.assertEqual(rows[1]['state'], 'ERROR')
        self.assertEqual((self.directory / 'cockpit-request.txt').read_text(), '1|BEGIN|cockpit.cli\n')


if __name__ == '__main__':
    unittest.main()
