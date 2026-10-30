"""Read-only requirements for persisted navigation evidence, independent of test driver.

Alignment durations are declared project estimates, not real F-22 specifications.
RF receipts prove fresh native receiver-valid signals; persisted data does not
include ILS angular errors, audio, or a visual approach display.
"""
import math


ALIGNMENTS = {'nav.ins.align_normal': (0, 480), 'nav.ins.align_retained': (1, 90),
              'nav.ins.align_training': (2, 30)}
TUNES = {'nav.tacan.ufc_channel': ('TCN_CHANNEL', 111),
         'nav.ils.ufc_frequency': ('ILS_FREQ_KHZ', 111100)}


def finite(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value)


def integer(value, low, high):
    return finite(value) and low <= value <= high and value % 1 == 0


def fresh(row, key, maximum):
    stamp, now = row.get(key), row.get('time')
    return finite(stamp) and finite(now) and stamp >= 0 and -.01 <= now - stamp <= maximum


def physical_generation(row):
    generation = row.get('EFM_PHYSICAL_GENERATION')
    if row.get('EFM_PHYSICAL_VALID') != 1 or not integer(generation, 1, 4294967295):
        return None
    return generation


def reference(row):
    generation = physical_generation(row)
    return (generation is not None and row.get('F22_GINS_GENERATION') == generation
            and row.get('F22_GINS_SCHEMA') == 2 and row.get('F22_GINS_VALID') == 1
            and row.get('F22_GINS_WORLD_CLOCK_KIND') == 2 and fresh(row, 'F22_GINS_WORLD_STAMP', .25)
            and row.get('MAIN_POWER') == 1)


def radio(row):
    generation, sequence = physical_generation(row), row.get('F22_RADIONAV_SEQUENCE')
    return (generation is not None and row.get('F22_RADIONAV_GENERATION') == generation
            and row.get('F22_RADIONAV_SCHEMA') == 1 and row.get('F22_RADIONAV_VALID') == 1
            and row.get('F22_RADIONAV_CLOCK_KIND') == 2 and fresh(row, 'F22_RADIONAV_STAMP', .3)
            and integer(sequence, 2, 16777214) and sequence % 2 == 0 and row.get('MAIN_POWER') == 1)


def alignment_sample(row, source, generation, kind, duration):
    prefix = f'F22_GINS_{source}_'
    progress, ready = row.get(prefix + 'ALIGN_PROGRESS'), row.get(prefix + 'POSITION_READY')
    return (reference(row) and physical_generation(row) == generation
            and row.get('F22_GINS_NAV_SOURCE') == source and row.get('EFM_WEIGHT_ON_WHEELS') == 1
            and row.get(prefix + 'ALIGN_KIND') == kind and row.get(prefix + 'ALIGN_TOTAL') == duration
            and finite(progress) and 0 <= progress <= duration and ready in (0, 1)
            and ready == int(progress == duration) and row.get('F22_INS_READY') == ready)


def alignment_start(rows, kind, duration):
    for index, row in enumerate(rows):
        source, generation = row.get('F22_GINS_NAV_SOURCE'), physical_generation(row)
        if source not in (1, 2) or generation is None:
            continue
        progress = row.get(f'F22_GINS_{source}_ALIGN_PROGRESS')
        if (alignment_sample(row, source, generation, kind, duration) and progress <= 1
                and row.get('F22_GINS_COMMAND_RESULT') == 1 and row.get('F22_INS_READY') == 0):
            return index, source, generation
    return None


def stationary_between(previous, row, elapsed):
    keys = ('export_n', 'export_e')
    if not all(finite(sample.get(key)) for sample in (previous, row) for key in keys):
        return False
    distance = math.hypot(row['export_n'] - previous['export_n'],
                          row['export_e'] - previous['export_e'])
    # Runtime ground alignment requires speed below 1 m/s; 1 mm allows record rounding.
    return distance < elapsed + .001


def alignment_progress(rows, source, generation, kind, duration):
    key = f'F22_GINS_{source}_ALIGN_PROGRESS'
    previous = None
    for row in rows:
        if not alignment_sample(row, source, generation, kind, duration):
            return False, 'alignment_reference_ground_or_progress_invalid'
        if previous:
            elapsed = row['time'] - previous['time']
            increase = row[key] - previous[key]
            if not 0 < elapsed <= .5:
                return False, 'alignment_observation_gap_or_clock_reversal'
            if not stationary_between(previous, row, elapsed):
                return False, 'alignment_export_motion_not_stationary'
            if increase < -.001 or increase > elapsed + .025:
                return False, 'alignment_progress_reversed_or_faster_than_elapsed_time'
        previous = row
    return True, 'alignment_progress_observed'


def alignment(case, rows, kind, duration):
    if case.get('phase') != 'ground':
        return False, 'alignment_not_in_ground_phase'
    start = alignment_start(rows, kind, duration)
    if start is None:
        return False, 'alignment_reset_and_acceptance_not_observed'
    index, source, generation = start
    run = rows[index:]
    valid, reason = alignment_progress(run, source, generation, kind, duration)
    if not valid:
        return valid, reason
    if len(run) < duration * 2 or run[-1]['time'] - run[0]['time'] < duration - 1:
        return False, 'insufficient_elapsed_alignment_observation'
    if run[-1].get(f'F22_GINS_{source}_ALIGN_PROGRESS') != duration or run[-1].get('F22_INS_READY') != 1:
        return False, 'alignment_completion_not_observed'
    if run[-1]['time'] - case['started'] < duration - .025:
        return False, 'alignment_ready_before_required_duration'
    return True, 'full_stationary_alignment_progress_and_completion_reobserved'


def same_receiver_epoch(rows):
    generation = physical_generation(rows[0])
    return generation is not None and all(physical_generation(row) == generation for row in rows)


def applied(row, suffix, expected):
    return (radio(row) and row.get('F22_' + suffix) == expected
            and row.get('F22_RADIONAV_' + suffix) == expected)


def tune(rows, suffix, target):
    original = rows[0].get('F22_' + suffix)
    if not finite(original) or not same_receiver_epoch(rows):
        return False, 'receiver_initial_state_or_generation_invalid'
    matches = [index for index, row in enumerate(rows)
               if applied(row, suffix, target) and row.get('F22_UFC_SCRATCH') == 'ENTERED']
    if not matches:
        return False, 'native_receiver_tune_not_observed'
    if matches[0] >= len(rows) - 1 or not applied(rows[-1], suffix, original):
        return False, 'native_receiver_restore_not_observed_after_tune'
    return True, 'native_receiver_tune_and_restore_reobserved'


def receiver_cycle(rows, suffix, count):
    if not same_receiver_epoch(rows):
        return False, 'receiver_generation_changed'
    observed = {row.get('F22_' + suffix) for row in rows
                if radio(row) and row.get('F22_' + suffix) == row.get('F22_RADIONAV_' + suffix)}
    if observed != set(range(count)):
        return False, 'not_all_native_receiver_states_observed'
    if not applied(rows[-1], suffix, rows[0].get('F22_' + suffix)):
        return False, 'receiver_state_not_restored'
    return True, 'all_native_receiver_states_and_restoration_reobserved'


def received(row, kind):
    if kind == 'tacan':
        distance = row.get('F22_TCN_RANGE_M')
        return (applied(row, 'TCN_CHANNEL', 47) and applied(row, 'TCN_BAND', 0)
                and applied(row, 'TCN_MODE', 2) and row.get('F22_TCN_BRG_VALID') == 1
                and row.get('F22_TCN_RANGE_VALID') == 1 and finite(distance) and 0 < distance < 1e9)
    return (applied(row, 'ILS_FREQ_KHZ', 111500) and row.get('F22_ILS_LOC_VALID') == 1
            and row.get('F22_ILS_GS_VALID') == 1)


def reception(case, rows, kind):
    if kind == 'ils' and case.get('phase') != 'approach':
        return False, 'ils_receipt_not_in_qualified_approach_phase'
    if not same_receiver_epoch(rows):
        return False, 'receiver_generation_changed'
    first, previous, count = None, None, 0
    for row in rows:
        if not received(row, kind):
            first, previous, count = None, None, 0
            continue
        if previous is None or not 0 < row['time'] - previous <= .5:
            first, count = row['time'], 0
        previous, count = row['time'], count + 1
        if count >= 10 and row['time'] - first >= 1.9:
            return True, 'fresh_native_receiver_signal_sustained_two_seconds'
    return False, 'no_sustained_qualified_native_receiver_signal'


def scoped(case, rows):
    start, end = case.get('started'), case.get('ended')
    if not finite(start) or not finite(end) or start < 0 or end < start:
        return []
    return [row for row in rows if row.get('case') == case.get('id')
            and finite(row.get('time')) and start <= row['time'] <= end]


def recheck(case, rows):
    identifier = case.get('id')
    rows = scoped(case, rows)
    if not rows:
        return False, 'no_scoped_navigation_samples'
    if identifier in ALIGNMENTS:
        return alignment(case, rows, *ALIGNMENTS[identifier])
    if identifier in TUNES:
        return tune(rows, *TUNES[identifier])
    if identifier == 'nav.tacan.ufc_band':
        return receiver_cycle(rows, 'TCN_BAND', 2)
    if identifier == 'nav.tacan.ufc_modes':
        return receiver_cycle(rows, 'TCN_MODE', 5)
    if identifier in ('nav.tacan.received_signal', 'nav.ils.received_signal'):
        return reception(case, rows, identifier.split('.')[1])
    return None, 'no_independent_navigation_predicate_implemented'
