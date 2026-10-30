"""Inventory offline tests and merge explicit live dispositions; never infer a pass.

Run from the checkout with .venv/Scripts/python.exe tools/all_systems_coverage.py.
The report describes implementation coverage, not an executed DCS result.
"""
from __future__ import annotations

import argparse
import ast
from collections import Counter, defaultdict
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
DIRECTORY = Path('docs/overhaul/parity-20261029')
EXPECTED = {'navigation', 'radar', 'flight_ew', 'weapons'}


def normalize(identifier: str) -> str:
    """Accept the two domain writers' Class.method and Class::method styles."""
    pieces = identifier.replace('\\', '/').split('::')
    if len(pieces) == 2 and '.' in pieces[1]:
        pieces[1:] = pieces[1].split('.')
    return '::'.join(pieces)


def tests_in_file(root: Path, path: Path) -> list[dict]:
    tree = ast.parse(path.read_text(encoding='utf-8-sig'), filename=str(path))
    relative = path.relative_to(root).as_posix()
    records = []
    for node in tree.body:
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)) and node.name.startswith('test_'):
            records.append({'id': f'{relative}::{node.name}', 'kind': 'python_test_function', 'line': node.lineno})
        if not isinstance(node, ast.ClassDef):
            continue
        for method in node.body:
            if isinstance(method, (ast.FunctionDef, ast.AsyncFunctionDef)) and method.name.startswith('test_'):
                records.append({'id': f'{relative}::{node.name}::{method.name}',
                                'kind': 'python_test_method', 'line': method.lineno})
    if not records:
        records.append({'id': f'{relative}::module', 'kind': 'standalone_test_script', 'line': 1})
    return records


def inventory(root: Path) -> tuple[list[dict], list[dict]]:
    records, failures = [], []
    for path in sorted((root / 'tests').rglob('test_*.py')):
        if '__pycache__' in path.parts:
            continue
        try:
            records.extend(tests_in_file(root, path))
        except (SyntaxError, UnicodeError, OSError) as error:
            failures.append({'file': path.relative_to(root).as_posix(), 'reason': str(error)})
    return records, failures


def mapping_entries(value):
    """Walk domain containers, yielding only explicit per-test dispositions."""
    stack = [value]
    while stack:
        item = stack.pop()
        if isinstance(item, list):
            stack.extend(reversed(item))
        elif isinstance(item, dict):
            identifier = item.get('offline_test', item.get('test'))
            if isinstance(identifier, str) and identifier.startswith('tests/'):
                yield identifier, item
            else:
                stack.extend(reversed(list(item.values())))


def domain_for(name: str) -> str:
    if name.startswith('nav-'):
        return 'navigation'
    if name.startswith('flight-ew-'):
        return 'flight_ew'
    if name.startswith(('weapon-', 'weapons-')):
        return 'weapons'
    return name.split('-offline-to-live')[0]


def load_mappings(root: Path) -> tuple[dict, list, set, list]:
    by_test, sources, domains, failures = defaultdict(list), [], set(), []
    for path in sorted((root / DIRECTORY).glob('*offline-to-live.json')):
        relative = path.relative_to(root).as_posix()
        try:
            document = json.loads(path.read_text(encoding='utf-8-sig'))
        except (ValueError, OSError) as error:
            failures.append({'file': relative, 'reason': str(error)})
            continue
        domains.add(domain_for(path.name))
        count = 0
        for identifier, item in mapping_entries(document):
            disposition = item.get('coverage', item.get('disposition', 'unspecified'))
            live = item.get('live_case_ids', item.get('live_cases', item.get('case_ids', [])))
            by_test[normalize(identifier)].append({
                'source': relative, 'disposition': disposition, 'live_case_ids': live,
                'related_live_case_ids': item.get('related_live_case_ids', []),
                'limitation': item.get('limitation', item.get('reason', 'No reason supplied')),
            })
            count += 1
        sources.append({'file': relative, 'entries': count})
    return by_test, sources, domains, failures


def disposition_status(dispositions: list[dict]) -> str:
    if not dispositions:
        return 'unmapped_pending'
    names = [str(item['disposition']).lower().replace('-', '_') for item in dispositions]
    if any('partial' in name for name in names):
        return 'mapped_partial'
    if all('offline' in name for name in names):
        return 'mapped_offline_only'
    return 'mapped_review_required'


def report_status(rows, gaps, domains, errors) -> str:
    if errors or not rows:
        return 'inventory_error'
    if gaps or EXPECTED - domains:
        return 'unmapped_pending'
    return 'dispositions_complete_not_live_verified'


def build_report(root: Path) -> dict:
    tests, parse_errors = inventory(root)
    mappings, sources, domains, mapping_errors = load_mappings(root)
    rows, gaps = [], []
    for test in tests:
        explicit = mappings.get(test['id'], [])
        row = dict(test, status=disposition_status(explicit), dispositions=explicit)
        rows.append(row)
        if row['status'] == 'unmapped_pending':
            gaps.append(test['id'])
    counts = Counter(row['status'] for row in rows)
    files = Counter(row['id'].split('::')[0] for row in rows if row['status'] == 'unmapped_pending')
    identifiers = {row['id'] for row in rows}
    extra = sorted(key for key in mappings if key not in identifiers)
    return {
        'schema': 1, 'status': report_status(rows, gaps, domains, parse_errors + mapping_errors),
        'semantics': 'Mapped means an explicit disposition exists, not full conversion or a live PASS. '
                     'Partial and offline-only cases remain separate. No flight verdict is inferred.',
        'inventory_scope': 'Every AST test_* method/function in tests/**/test_*.py; files without '
                           'such methods/functions are standalone script entries. C++ mapping records are supplementary.',
        'totals': {'python_entries': len(rows), 'python_files': len({row['id'].split('::')[0] for row in rows}),
                   **dict(sorted(counts.items())), 'unmapped_files': len(files)},
        'missing_domain_mappings': sorted(EXPECTED - domains), 'mapping_sources': sources,
        'inventory_errors': parse_errors, 'mapping_errors': mapping_errors,
        'unmapped_files': dict(sorted(files.items())), 'unmapped_tests': gaps,
        'supplementary_or_stale_mapping_ids': extra, 'tests': rows,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=ROOT)
    parser.add_argument('--output', type=Path)
    args = parser.parse_args()
    root = args.root.resolve()
    report = build_report(root)
    output = args.output or root / DIRECTORY / 'all-systems-coverage.json'
    output.write_text(json.dumps(report, indent=2) + '\n', encoding='utf-8')
    print(json.dumps({'status': report['status'], 'totals': report['totals'],
                      'missing_domain_mappings': report['missing_domain_mappings'], 'output': str(output)}))
    return 1 if report['status'] == 'inventory_error' else 0


if __name__ == '__main__':
    raise SystemExit(main())
