"""Current ballistic owner and native envelope checks; no installation/DCS operation."""
from pathlib import Path
import hashlib
import io
import json
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parents[4]
OUT = ROOT.parent/'F22-Build/parity-20261029/navigation/ballistic-live-target'
BUILD = ROOT.parent/'F22-Build/parity-20261029/build'
LUA = ['Cockpit/Scripts/Systems/AG_Ballistic_Computer.lua',
       'Cockpit/Scripts/Systems/AG_Ballistic_Height.lua']
FILES = LUA + ['EFM/source/NativeAGWeapons.cpp', 'tests/native/weapons_bomb_flight.cpp',
               'tests/cases/test_ballistic_live_target.py']
sys.path[:0] = [str(ROOT/'tests'), str(ROOT/'tests/cases')]
from lupa.lua51 import LuaRuntime


def hashes():
    return {name:hashlib.sha256((ROOT/name).read_bytes()).hexdigest() for name in FILES}


def command(arguments, filename):
    result = subprocess.run(arguments, cwd=ROOT, text=True, capture_output=True)
    (OUT/filename).write_text(result.stdout+result.stderr)
    if result.returncode:
        raise RuntimeError(f'{filename}: {result.returncode}')
    return result.stdout


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    before = hashes()
    stream = io.StringIO()
    suite = unittest.defaultTestLoader.loadTestsFromNames(['test_ballistic_live_target',
        'test_radar_target_handoff', 'test_weapon_release', 'test_sdb_integration'])
    result = unittest.TextTestRunner(stream=stream, verbosity=2).run(suite)
    (OUT/'current-tests.txt').write_text(stream.getvalue())
    compile_file = LuaRuntime(unpack_returned_tuples=True).eval(
        'function(path)local f,e=loadfile(path);return f~=nil,e end')
    for name in LUA:
        valid, error = compile_file(str(ROOT/name))
        if not valid:
            raise RuntimeError(error)
    lint = command([sys.executable, str(ROOT/'tools/lint_navigation_lua.py'), '--luacheck-src',
        str(ROOT.parent/'F22-Build/tools/luacheck-1.2.0/src'), '--base', 'HEAD', '--files', *LUA], 'lint.txt')
    command(['cmake', '--build', str(BUILD), '--config', 'Release', '--target',
             'f22_weapons_bomb_flight', '--', '/p:EnablePREfast=true', '/p:TreatWarningAsError=true'], 'native-build.txt')
    command(['ctest', '--test-dir', str(BUILD), '-C', 'Release', '-R',
             '^replacement_weapons_bomb_flight$', '-V'], 'native-tests.txt')
    after = hashes()
    report = dict(passed=result.wasSuccessful() and before == after,
        lua_tests=result.testsRun, failures=len(result.failures), errors=len(result.errors),
        lua_compiled=len(LUA), lint=lint.strip(), native_passed=True,
        source_stable=before == after, sha256=after, DCS_operated=False)
    (OUT/'RESULTS.json').write_text(json.dumps(report, indent=2))
    print(json.dumps({k:v for k,v in report.items() if k != 'sha256'}))
    raise SystemExit(not report['passed'])


if __name__ == '__main__':
    main()
