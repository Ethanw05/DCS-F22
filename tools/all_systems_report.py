"""Independently validate one all-systems report and its case-scoped observations.

Usage: python tools/all_systems_report.py RESULT.json [--markdown SUMMARY.md]
Current disk hashes are reported separately; they do not prove loaded DLL identity.
"""
from __future__ import annotations

import argparse
from collections import Counter, defaultdict
import hashlib
import json
import math
from pathlib import Path
import re

try:
    from all_systems_nav_report import recheck as navigation_recheck
except ModuleNotFoundError:
    from tools.all_systems_nav_report import recheck as navigation_recheck


STATUSES = ('PASS', 'FAIL', 'ERROR', 'SKIP', 'NOT_RUN')


def finite(value):
    return isinstance(value, (float, int)) and not isinstance(value, bool) and math.isfinite(value)


def reject_constant(value):
    raise ValueError('nonfinite JSON constant: ' + value)


def load_json(path):
    return json.loads(path.read_text(encoding='utf-8-sig'), parse_constant=reject_constant)


def load_lines(path):
    rows = []
    for number, line in enumerate(path.read_text(encoding='utf-8-sig').splitlines(), 1):
        if not line.strip():
            continue
        row = json.loads(line, parse_constant=reject_constant)
        if not isinstance(row, dict):
            raise ValueError(f'{path.name}:{number}: object required')
        rows.append(row)
    return rows


def derived_status(counts):
    if any(counts.get(key, 0) for key in ('FAIL', 'ERROR', 'NOT_RUN')):
        return 'FAIL'
    return 'INCOMPLETE' if counts.get('SKIP', 0) else 'PASS'


def case_metadata(case, seen, errors, previous_end):
    identifier, status = case.get('id'), case.get('status')
    if not isinstance(identifier, str) or not identifier or identifier in seen:
        errors.append('missing_or_duplicate_case_id')
    seen.add(identifier)
    if status not in STATUSES:
        errors.append(f'{identifier}:invalid_status')
    if status == 'NOT_RUN':
        return previous_end
    start, end = case.get('started'), case.get('ended')
    if not finite(start) or not finite(end) or start > end or start < previous_end:
        errors.append(f'{identifier}:invalid_case_clock')
        return previous_end
    return end


def validate_counts(report, counts, errors):
    expected = {key: counts[key] for key in STATUSES}
    supplied = report.get('counts')
    valid_counts = isinstance(supplied, dict) and all(type(value) is int for value in supplied.values())
    if not valid_counts or supplied != expected:
        errors.append('report_counts_mismatch')
    if report.get('status') != derived_status(expected):
        errors.append('report_status_mismatch')


def validate_cases(report, errors):
    cases = report.get('cases')
    if report.get('scenario') != 'all' or not isinstance(cases, list) or not cases:
        errors.append('missing_or_invalid_all_systems_cases')
        return []
    seen, counts, previous_end = set(), Counter(), -math.inf
    for case in cases:
        if not isinstance(case, dict):
            errors.append('non_object_case'); continue
        previous_end = case_metadata(case, seen, errors, previous_end)
        counts[case.get('status')] += 1
    validate_counts(report, counts, errors)
    return [case for case in cases if isinstance(case, dict)]


def validate_journal(cases, journal, errors):
    terminals, starts = defaultdict(list), defaultdict(list)
    known = {case.get('id') for case in cases}
    for row in journal:
        identifier, status = row.get('id'), row.get('status')
        if identifier in ('suite.airborne_slot', 'suite.approach_slot', 'suite.air_slot') and status == 'RUNNING':
            continue
        if identifier not in known:
            errors.append('unknown_journal_case:' + str(identifier)); continue
        (starts if status == 'RUNNING' else terminals)[identifier].append(row)
    for case in cases:
        identifier = case.get('id')
        if terminals[identifier] != [case]:
            errors.append(f'{identifier}:journal_terminal_mismatch')
        if case.get('status') != 'NOT_RUN':
            entries = starts[identifier]
            if len(entries) != 1 or entries[0].get('started') != case.get('started'):
                errors.append(f'{identifier}:journal_start_mismatch')
        elif starts[identifier]:
            errors.append(f'{identifier}:not_run_has_start_record')


def group_samples(known, samples, errors):
    by_case, previous = defaultdict(list), -math.inf
    for row in samples:
        stamp, identifier = row.get('time'), row.get('case')
        if not finite(stamp) or stamp < previous:
            errors.append('sample_clock_invalid_or_reversed'); continue
        previous = stamp
        if any(not (isinstance(value, str) or finite(value)) for value in row.values()):
            errors.append('invalid_typed_sample')
        if identifier not in known:
            errors.append('unknown_sample_case:' + str(identifier)); continue
        by_case[identifier].append(row)
    return by_case


def validate_samples(cases, samples, errors):
    by_case = group_samples({case.get('id') for case in cases}, samples, errors)
    scoped = {}
    for case in cases:
        identifier = case.get('id')
        start, end = case.get('started'), case.get('ended')
        rows = []
        if finite(start) and finite(end):
            rows = [row for row in by_case[identifier] if start <= row['time'] <= end]
        scoped[identifier] = rows
        if case.get('status') == 'PASS' and (len(rows) < 2 or not any(row['time'] > start for row in rows)):
            errors.append(f'{identifier}:pass_without_case_observations')
    return scoped


def physical(row):
    clock, stamp = row.get('F22_AP_CLOCK'), row.get('EFM_PHYSICAL_STAMP')
    generation = row.get('EFM_PHYSICAL_GENERATION')
    return (row.get('EFM_POWER_OWNER') == row.get('EFM_PHYSICAL_VALID') == 1
            and row.get('EFM_PHYSICAL_CLOCK_KIND') == 1 and finite(generation)
            and generation >= 1 and generation % 1 == 0 and finite(clock) and finite(stamp)
            and 0 <= clock - stamp <= .25)


def barometric_current(row):
    stamp = row.get('F22_ALT_BARO_STAMP')
    return (row.get('F22_ALT_BARO_VALID') == 1 and finite(stamp)
            and 0 <= row['time'] - stamp <= .25)


def altitude_hold(case, rows):
    stable = [row for row in rows if row['time'] >= case['started'] + 5]
    if len(stable) < 20 or stable[-1]['time'] - stable[0]['time'] < 19.8:
        return False, 'insufficient_twenty_second_hold_observations'
    if any(b['time'] - a['time'] > .5 for a, b in zip(stable, stable[1:])):
        return False, 'hold_sampling_gap'
    initial, baro = rows[0].get('export_alt'), rows[0].get('F22_ALT_BARO_FT')
    for row in stable:
        measured, target = row.get('export_alt'), row.get('F22_AP_ALT')
        if not all(finite(value) for value in (initial, baro, measured, target)):
            return False, 'hold_altitude_unavailable'
        if row.get('F22_AP_ACTIVE') != 1 or row.get('F22_AP_PITCH_MODE') != 2:
            return False, 'hold_native_mode_not_active'
        if not barometric_current(row):
            return False, 'barometric_observation_unavailable'
        if abs(measured - initial) > 60 or abs((target - baro) / 3.280839895) > 60:
            return False, 'physical_hold_exceeded_60m'
    return True, 'physical_altitude_hold_reobserved'


def com_channel(row, index):
    nominal, actual = row.get(f'F22_COM{index}_NOMINAL_HZ'), row.get(f'F22_COM{index}_TUNED_HZ')
    return (finite(nominal) and finite(actual) and nominal % 25000 == 0
            and (118000000 <= nominal <= 151975000 or 225000000 <= nominal <= 399975000)
            and abs(actual - nominal) <= 1000)


def com_valid(row, index):
    seq, stamp = row.get('F22_COM_RESULT_SEQUENCE'), row.get('F22_COM_RESULT_TIME')
    generation = row.get('F22_COM_REQUEST_GENERATION')
    return (finite(seq) and seq >= 2 and seq % 2 == 0 and finite(stamp)
            and -.01 <= row['time'] - stamp <= .2 and finite(generation) and generation > 0
            and row.get('F22_COM_RESULT_GENERATION') == generation
            and row.get('F22_COM_NATIVE_READY') == 1 and row.get(f'F22_COM{index}_READBACK_VALID') == 1
            and com_channel(row, index))


def com_workflow(rows, index):
    prefix, target = f'F22_COM{index}_', (306000000, 128000000, 252000000)[index - 1]
    valid = [row for row in rows if com_valid(row, index)]
    if not valid:
        return False, 'no_qualified_com_readback'
    initial, final = rows[0], valid[-1]
    if initial.get(prefix + 'ACTUAL_ON') not in (0, 1):
        return False, 'initial_com_power_unavailable'
    stages = [lambda row: row.get(prefix + 'NOMINAL_HZ') == target,
              lambda row: finite(row.get(prefix + 'ACTUAL_VOLUME'))
              and abs(row[prefix + 'ACTUAL_VOLUME'] - .5) <= .01,
              lambda row: row.get(prefix + 'ACTUAL_ON') == 1 - initial[prefix + 'ACTUAL_ON']]
    cursor = 0
    for predicate in stages:
        candidates = [offset for offset in range(cursor, len(valid)) if predicate(valid[offset])]
        if not candidates:
            return False, 'com_tune_volume_power_sequence_not_observed'
        cursor = candidates[0]
    keys = [prefix + suffix for suffix in ('NOMINAL_HZ', 'ACTUAL_VOLUME', 'ACTUAL_ON')]
    if any(not finite(initial.get(key)) or not finite(final.get(key))
           or abs(final[key] - initial[key]) > .01 for key in keys):
        return False, 'com_initial_state_not_restored'
    return True, 'qualified_com_workflow_reobserved'


def decrement(rows, native, exported):
    initial = rows[0]
    if not finite(initial.get(native)) or not finite(initial.get(exported)):
        return False, 'initial_independent_inventory_missing'
    passed = any(row.get(native) == initial[native] - 1
                 and row.get(exported) == initial[exported] - 1 for row in rows[1:])
    return passed, 'independent_single_round_decrement'


def valid_release_counts(values):
    if any(value < 0 or value % 1 for pair in values for value in pair):
        return False, 'invalid_release_inventory_or_event_count'
    if any(after[1] < before[1] for before, after in zip(values, values[1:])):
        return False, 'mission_event_counter_reversed'
    return True, 'integer_inventory_and_monotonic_events'


def correlated_release(rows, inventory, event_key):
    for before, after in zip(rows, rows[1:]):
        if after['time'] - before['time'] > .5 or after[inventory] >= before[inventory]:
            continue
        window = [row[event_key] for row in rows if before['time'] - .5 <= row['time'] <= after['time'] + .5]
        if window and window[-1] > window[0]:
            return True, 'same_case_inventory_drop_and_nearby_mission_event'
    return False, 'no_correlated_inventory_drop_and_mission_event'


def weapon_release(identifier, rows):
    category = 'sdb' if 'gbu39' in identifier else 'gun' if 'gun' in identifier else 'aam'
    inventory = {'sdb': 'F22_SMS_AVAILABLE', 'gun': 'F22_GUN_AMMO_COUNT',
                 'aam': 'F22_WEAPON_CATEGORY_COUNT'}[category]
    event_key = 'mission_gun_bursts' if category == 'gun' else 'mission_' + category + '_shots'
    values = [(row.get(inventory), row.get(event_key)) for row in rows]
    if not all(finite(value) for pair in values for value in pair):
        return None, 'mission_event_receipts_or_inventory_not_persisted'
    valid, reason = valid_release_counts(values)
    return correlated_release(rows, inventory, event_key) if valid else (False, reason)


def recheck(case, rows):
    identifier = case['id']
    if not rows:
        return False, 'no_scoped_samples'
    if identifier == 'flight.physical_owner':
        return physical(rows[-1]), 'fresh_native_physical_frame'
    if identifier == 'flight.altitude_hold':
        return altitude_hold(case, rows)
    match = re.fullmatch(r'nav.com([123]).ufc_tune_volume_power', identifier)
    if match:
        return com_workflow(rows, int(match[1]))
    if identifier in ('ew.direct_chaff', 'ew.direct_flare'):
        kind = identifier.rsplit('_', 1)[1]
        return decrement(rows, 'F22_' + kind.upper() + '_COUNT', 'export_' + kind)
    if identifier.startswith('weapons.') and ('release' in identifier or 'burst' in identifier):
        return weapon_release(identifier, rows)
    return navigation_recheck(case, rows)


def inspect_identity(manifest):
    if not isinstance(manifest, dict) or not manifest:
        raise ValueError('missing_identity_manifest')
    files = []
    for name, expected in sorted(manifest.items()):
        if not isinstance(expected, str) or not re.fullmatch('[0-9a-fA-F]{64}', expected):
            raise ValueError('invalid_identity_hash:' + name)
        path = Path(name)
        try:
            observed = hashlib.sha256(path.read_bytes()).hexdigest()
            status = 'MATCH_CURRENT' if observed == expected.lower() else 'DRIFT'
        except OSError:
            observed, status = None, 'MISSING'
        files.append({'path': name, 'recorded_sha256': expected, 'current_sha256': observed, 'status': status})
    return {'status': 'MATCH_CURRENT' if all(item['status'] == 'MATCH_CURRENT' for item in files)
            else 'CURRENT_DISK_DIFFERS', 'loaded_identity_verified': False,
            'meaning': 'Recorded installation hashes compared with current disk only; loaded binaries are not authenticated.',
            'files': files}


def domain_checks(cases, scoped):
    checks = []
    for case in cases:
        if case.get('status') != 'PASS' or not isinstance(case.get('id'), str):
            continue
        result, reason = recheck(case, scoped[case['id']])
        checks.append({'id': case['id'], 'status': 'UNVERIFIABLE' if result is None else 'PASS' if result else 'FAIL',
                       'reason': reason, 'samples': len(scoped[case['id']])})
    return checks


def analysis_result(path, report, errors, checks, samples, identity):
    failed = [item['id'] for item in checks if item['status'] == 'FAIL']
    status = 'FAIL' if errors or failed else report['status']
    if status == 'PASS' and any(item['status'] == 'UNVERIFIABLE' for item in checks):
        status = 'INCOMPLETE'
    return {'status': status, 'validation_status': 'INVALID' if errors or failed else 'CONSISTENT',
            'hook_status': report.get('status'), 'errors': errors, 'failed_rechecks': failed,
            'case_counts': report.get('counts'), 'samples': len(samples), 'domain_rechecks': checks,
            'current_disk_identity': identity, 'report': str(path),
            'limits': 'CONSISTENT validates persisted evidence only. UNVERIFIABLE predicates are not independently passed; '
                      'this report never upgrades FAIL/SKIP/NOT_RUN and does not establish all-system coverage.'}


def analyze_all(path, report=None):
    path, errors = Path(path), []
    try:
        report = load_json(path) if report is None else report
        if not isinstance(report, dict):
            raise ValueError('report_object_required')
        cases = validate_cases(report, errors)
        journal = load_lines(path.with_suffix('.jsonl'))
        samples = load_lines(path.with_suffix('.samples.jsonl'))
        identity = inspect_identity(load_json(path.with_suffix('.identity.json')))
        validate_journal(cases, journal, errors)
        scoped = validate_samples(cases, samples, errors)
        checks = domain_checks(cases, scoped)
        return analysis_result(path, report, errors, checks, samples, identity)
    except (OSError, ValueError, TypeError, KeyError) as error:
        return {'status': 'ERROR', 'validation_status': 'INVALID', 'errors': [str(error)], 'report': str(path)}


def markdown(summary):
    lines = ['# DCS all-systems evidence review', '', f"Result: **{summary['status']}**",
             f"Evidence validation: **{summary.get('validation_status', 'INVALID')}**", '',
             'The recorded installation manifest does not authenticate loaded DLLs.', '']
    if summary.get('case_counts'):
        lines.extend(['Recorded case results: ' + ', '.join(
            f'{key} {value}' for key, value in summary['case_counts'].items()), ''])
    if summary.get('current_disk_identity'):
        lines.extend(['Current disk comparison: ' + summary['current_disk_identity']['status'], ''])
    for error in summary.get('errors', []):
        lines.append('- ' + error)
    for check in summary.get('domain_rechecks', []):
        lines.append(f"- {check['id']}: {check['status']} — {check['reason']}")
    return '\n'.join(lines) + '\n'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('result', type=Path)
    parser.add_argument('--markdown', type=Path)
    args = parser.parse_args()
    summary = analyze_all(args.result)
    if args.markdown:
        args.markdown.write_text(markdown(summary), encoding='utf-8')
    print(json.dumps(summary, indent=2))
    return 0 if summary['status'] == 'PASS' else 1


if __name__ == '__main__':
    raise SystemExit(main())
