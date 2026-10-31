"""Summarize the opt-in DCS render observer; never qualifies SAR image fidelity."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path


def analyze(report_path):
    report = json.loads(report_path.read_text())
    assert report['scenario'] == 'sar_phase', 'Not a SAR phase diagnostic'
    samples_path = report_path.with_suffix('.samples.jsonl')
    records, reasons, tail = {}, [], []
    with samples_path.open() as stream:
        for line in stream:
            sample = json.loads(line)
            tail = (tail + [sample])[-2:]
            page = sample.get('F22_AG_PHASE_PAGE', '')
            if not isinstance(page, str):
                continue  # An unset DCS parameter reads as numeric zero.
            assert len(page) <= 256 and page.count(';') <= 2, 'Page bound violated'
            for item in page.split(';'):
                if not item:
                    continue
                fields = item.split(',')
                assert len(fields) == 10, 'Malformed observation'
                values = [int(v, 16 if i in (5, 6, 7) else 10) for i, v in enumerate(fields)]
                index = values[0]
                assert 0 <= index < 4096, 'Record bound violated'
                assert index not in records or records[index] == values, 'Immutable record changed'
                records[index] = values
    ordered = [records[k] for k in sorted(records)]
    if report['status'] != 'PASS':
        reasons.append('live_case_did_not_pass')
    stable_keys = ('F22_AG_PHASE_COUNT', 'F22_AG_PHASE_DROPPED')
    if len(tail) != 2 or any(s.get('F22_AG_PHASE_ENABLED') != 0 for s in tail):
        reasons.append('disable_not_acknowledged')
    elif any(tail[0].get(k) != tail[1].get(k) for k in stable_keys):
        reasons.append('observations_not_stopped')
    if sorted(records) != list(range(len(records))) or len(records) < 512:
        reasons.append('incomplete_trace')
    events = Counter(r[1] for r in ordered)
    if events[5] < 20 or events[6] < 20 or events[10] < 5:
        reasons.append('missing_frame_or_owned_parameter_events')
    frames = [r for r in ordered if r[1] in (5, 6)]
    if any(not all(r[i] > 0 for i in (2, 3, 4, 5, 6, 7)) or r[8:] != [1, 1] for r in frames):
        reasons.append('invalid_frame_context')
    if len({r[2] for r in frames}) != 1:
        reasons.append('frame_thread_changed')
    if len({tuple(r[5:8]) for r in frames}) != 1:
        reasons.append('frame_renderer_changed')
    if len({r[4] for r in ordered}) != 1:
        reasons.append('owner_epoch_changed')
    frame_events = [r[1] for r in frames]
    if any(a == b for a, b in zip(frame_events, frame_events[1:])):
        reasons.append('frame_events_do_not_alternate')
    return dict(status='PASS' if not reasons else 'FAIL', reasons=reasons,
                scope='DCS frame and owned radar-parameter observations; no GPU operations or SAR imagery',
                live_report=str(report_path), samples=str(samples_path),
                samples_sha256=hashlib.sha256(samples_path.read_bytes()).hexdigest(),
                records=len(records), events=dict(events),
                threads_by_event={str(e): sorted({r[2] for r in ordered if r[1] == e}) for e in events},
                epochs=sorted({r[4] for r in ordered}),
                frame_renderer_addresses=[list(v) for v in sorted({tuple(r[5:8]) for r in frames})],
                cases=report['cases'])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('report', type=Path)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    result = analyze(args.report.resolve())
    args.output.write_text(json.dumps(result, indent=2) + '\n')
    print(json.dumps(result, indent=2))
    raise SystemExit(result['status'] != 'PASS')
