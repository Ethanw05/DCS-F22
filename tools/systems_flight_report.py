"""Independent checks of the systems scenario's observed CSV, not command receipts."""
import csv
import math


def analyze_systems(path, report):
    with path.with_suffix('.csv').open(newline='', encoding='utf-8') as stream:
        rows = list(csv.DictReader(stream))
    if not rows:
        return {'status': 'ERROR', 'reasons': ['missing_telemetry']}
    for row in rows:
        for key in row.keys() - {'stage'}:
            row[key] = float(row[key])
            if not math.isfinite(row[key]):
                return {'status': 'ERROR', 'reasons': ['nonfinite_telemetry']}
    checks = {}
    for stage in ('navigation', 'waypoint_next', 'waypoint_restore', 'radio', 'flare',
                  'chaff', 'altitude_hold', 'ap_disconnect', 'radio_restore'):
        if not any(r['stage'] == stage for r in rows):
            return {'status': 'ERROR', 'reasons': ['missing_stage_' + stage]}
    last = lambda stage: [r for r in rows if r['stage'] == stage][-1]
    nav = last('navigation')
    def nav_valid(row):
        distance = math.hypot(row['target_n'] - row['own_n'], row['target_e'] - row['own_e']) / 1852
        error = math.hypot(row['own_n'] - row['export_n'], row['own_e'] - row['export_e'])
        return (row['nav_valid'] == row['own_valid'] == 1 and error < 100 and abs(distance-row['range_nm']) < .1
                and row['route_count'] >= 2 and row['waypoint'] >= 1)
    checks['navigation'] = nav_valid(nav)
    nxt, restored = last('waypoint_next'), last('waypoint_restore')
    checks['waypoint_next'] = nav_valid(nxt) and nxt['waypoint'] != nav['waypoint']
    checks['waypoint_restore'] = nav_valid(restored) and all(restored[k] == nav[k] for k in ('waypoint', 'target_n', 'target_e'))
    expected = [restored[f'com{i}_hz'] for i in range(1, 4)]
    for index, hz in enumerate((306000000, 128000000, 252000000), 1):
        expected[index-1] = hz
        candidates = [r for r in rows if r['stage'] == 'radio' and r['com_selected'] == index]
        row = candidates[-1] if candidates else None
        checks[f'radio{index}'] = row is not None and radio_valid(row, expected)
    radio = last('radio')
    flare, chaff = last('flare'), last('chaff')
    checks['flare'] = (radio['export_flare'] > 0 and flare['cm_valid'] == 1
                       and flare['flare'] == flare['export_flare'] == radio['export_flare'] - 1
                       and flare['chaff'] == flare['export_chaff'] == radio['export_chaff'])
    checks['chaff'] = (radio['export_chaff'] > 0 and chaff['cm_valid'] == 1
                       and chaff['chaff'] == chaff['export_chaff'] == radio['export_chaff'] - 1)
    checks['fcs_indication'] = (chaff['fcs_valid'] == chaff['fcs_display_valid'] == 1
                               and 0 <= chaff['fcs_mode'] <= 3 and chaff['fcs_mode'] == chaff['fcs_display_mode'])
    hold = [r for r in rows if r['stage'] == 'altitude_hold']
    settled = [r for r in hold if r['time'] >= hold[0]['time'] + 4.9]
    checks['altitude_hold'] = (len(settled) >= 190 and settled[-1]['time']-settled[0]['time'] >= 19.7
        and all(r['ap_active'] == 1 and r['ap_mode'] == 2
                and abs(r['export_alt']-r['ap_alt_ft']/3.280839895) <= 60 for r in settled))
    checks['ap_disconnect'] = last('ap_disconnect')['ap_active'] == 0
    checks['radio_restore'] = (radio_valid(last('radio_restore'), [restored[f'com{i}_hz'] for i in range(1, 4)])
                               and last('radio_restore')['com_selected'] == restored['com_selected'])
    checks['physical_freshness'] = all(r['physical_valid'] == r['physical_owner'] == r['physical_clock_kind'] == 1
        and r['generation'] > 0
        and 0 <= r['ap_clock']-r['physical_stamp'] <= .25 for r in rows)
    checks['continuous_clock'] = all(0 < b['time']-a['time'] <= 1 for a, b in zip(rows, rows[1:]))
    checks['same_generation'] = len({r['generation'] for r in rows}) == 1
    failed = [name for name, passed in checks.items() if not passed]
    if report.get('status') != 'PASS':
        failed.append('hook_' + report.get('reason', 'incomplete'))
    return {'status': 'FAIL' if failed else 'PASS', 'reasons': failed, 'checks': checks, 'samples': len(rows)}


def radio_valid(row, expected):
    return (row['com_ready'] == 1 and -.01 <= row['time'] - row['com_time'] <= .3
            and row['com_sequence'] >= 2 and row['com_sequence'] % 2 == 0
            and row['com_generation'] > 0 and row['com_generation'] == row['com_request_generation']
            and all(row[f'com{i}_valid'] == 1 and row[f'com{i}_hz'] == hz for i, hz in enumerate(expected, 1)))
