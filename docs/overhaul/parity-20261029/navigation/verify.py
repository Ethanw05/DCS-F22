"""Navigation parity verification; original source is replayed in memory only."""
from pathlib import Path
import hashlib
import io
import json
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parents[4]
OUT = ROOT.parent / 'F22-Build/parity-20261029/navigation'
BASE = 'a9de889'
FILES = ['Cockpit/Scripts/Systems/' + name + '.lua' for name in (
    'Navigation_Kinematics', 'Navigation_System', 'Nav_Computer', 'Nav_Guidance',
    'Nav_Entry', 'INS_Model', 'Nav_Marks_Time')]
SUITES = ['test_navigation_parity', 'test_received_navigation', 'test_gins_admission',
          'test_ufc_numeric_submission', 'test_cni_menu_disposition', 'test_sdb_integration']
sys.path[:0] = [str(ROOT / 'tests'), str(ROOT / 'tests/cases')]
from host import Host  # noqa: E402
from lupa.lua51 import LuaRuntime  # noqa: E402


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run(names, filename):
    stream = io.StringIO()
    suite = unittest.defaultTestLoader.loadTestsFromNames(names)
    result = unittest.TextTestRunner(stream=stream, verbosity=2).run(suite)
    (OUT / filename).write_text(stream.getvalue(), encoding='utf-8')
    return result


def pre_edit():
    source = {}
    for relative in FILES:
        old = subprocess.run(['git', 'show', BASE + ':' + relative], cwd=ROOT, capture_output=True)
        if old.returncode == 0:
            source[(ROOT / relative).resolve().as_posix()] = old.stdout.decode('utf-8-sig')
    original = Host.__init__

    def original_owner(self):
        original(self)
        self.env.lookup_baseline = lambda path: source.get(Path(path).resolve().as_posix())
        self.execute('local actual=dofile;dofile=function(path) '
                     'local text=lookup_baseline(path);if not text then return actual(path)end;'
                     'local chunk=assert(loadstring(text,"@"..path));setfenv(chunk,getfenv(1));return chunk()end')

    Host.__init__ = original_owner
    try:
        result = run(['test_navigation_parity'], 'pre-edit-tests.txt')
    finally:
        Host.__init__ = original
    return {
        'base': BASE, 'original_modules_replayed': len(source), 'tests': result.testsRun,
        'failures': [test.id() for test, _ in result.failures],
        'errors': [test.id() for test, _ in result.errors],
        'note': 'New standalone kinematics owner has no old counterpart; current helper is retained for its direct case.',
    }


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    before = {path: digest(ROOT / path) for path in FILES}
    baseline = pre_edit()
    current = run(SUITES, 'current-tests.txt')
    lua = LuaRuntime(unpack_returned_tuples=True)
    compile_file = lua.eval('function(path)local chunk,reason=loadfile(path);return chunk~=nil,reason end')
    for path in FILES:
        ok, reason = compile_file(str(ROOT / path))
        if not ok:
            raise RuntimeError(f'{path}: {reason}')
    lint = subprocess.run([sys.executable, str(ROOT / 'tools/lint_navigation_lua.py'),
        '--luacheck-src', str(ROOT.parent / 'F22-Build/tools/luacheck-1.2.0/src'),
        '--base', BASE, '--files', *FILES], cwd=ROOT, text=True, capture_output=True)
    (OUT / 'lint.txt').write_text(lint.stdout + lint.stderr, encoding='utf-8')
    after = {path: digest(ROOT / path) for path in FILES}
    passed = current.wasSuccessful() and lint.returncode == 0 and before == after
    report = {
        'passed': passed, 'tests': current.testsRun, 'failures': len(current.failures),
        'errors': len(current.errors), 'suites': SUITES, 'lua_files_compiled': len(FILES),
        'lint_returncode': lint.returncode, 'lint_summary': lint.stdout.strip(),
        'source_stable': before == after, 'sha256': after, 'pre_edit': baseline,
        'DCS_operated': False, 'native_changed': False, 'installation_owner': 'root',
    }
    (OUT / 'RESULTS.json').write_text(json.dumps(report, indent=2) + '\n', encoding='utf-8')
    print(json.dumps({key: report[key] for key in ('passed', 'tests', 'failures', 'errors', 'source_stable')}))
    print('Pre-edit failures:', len(baseline['failures']), 'errors:', len(baseline['errors']))
    raise SystemExit(0 if passed else 1)


if __name__ == '__main__':
    main()
