"""Offline IFF owner/consumer verification, with external build outputs only."""
from collections import Counter
from pathlib import Path
import hashlib
import json
import subprocess
import sys
import unittest
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[4]
OUT = ROOT.parent / 'F22-Build/parity-20261029/radar'
LUA = ['Systems/' + name + '.lua' for name in ('IFF_Provider', 'IFF_Native_State',
       'Radar_IFF', 'Radar_System', 'Radar_Tactical', 'Identification_State', 'UFC_Controller')]
LUA += ['PMFD_CENTER/radar_format.lua']
FILES = ['Cockpit/Scripts/' + name for name in LUA]
FILES += ['EFM/source/' + name for name in ('NativeIFF.cpp', 'NativeIFF.h', 'NativeIFFCore.h',
          'NativeIFFCandidates.h', 'NativeAesaRadar.cpp', 'NativeAesaRadar.h')]
FILES += ['tests/native/iff_owner.cpp', 'tests/native/iff.cmake', 'tests/native/radar_packet_admission.cpp',
          'tests/cases/test_iff_provider.py', 'tests/cases/test_radar_iff_consumer.py']
def hashes():
    return {name: hashlib.sha256((ROOT / name).read_bytes()).hexdigest() for name in FILES}
before = hashes()
lines = ['@echo off', 'call "C:\\Program Files\\Microsoft Visual Studio\\18\\Community\\VC\\Auxiliary\\Build\\vcvars64.bat"',
         'if errorlevel 1 exit /b 1']
for name in ('iff_owner', 'radar_packet_admission'):
    extra = f' "{ROOT / "EFM/source/AesaRadar.cpp"}"' if name == 'radar_packet_admission' else ''
    lines += [f'cl /nologo /std:c++latest /EHsc /W4 /WX /analyze /DNOMINMAX '
              f'/I"{ROOT / "EFM/include"}" "{ROOT / ("tests/native/" + name + ".cpp")}"'
              f'{extra} /Fe:{name}.exe', 'if errorlevel 1 exit /b 1', name + '.exe', 'if errorlevel 1 exit /b 1']
(OUT / 'iff-build.cmd').write_text('\n'.join(lines) + '\n', encoding='ascii')
build = subprocess.run(['cmd', '/c', 'iff-build.cmd'], cwd=OUT, capture_output=True, text=True)
(OUT / 'iff-native.log').write_text(build.stdout + build.stderr, encoding='utf-8')
if build.returncode:
    raise RuntimeError(build.stdout + build.stderr)
sys.path[:0] = [str(ROOT / 'tests'), str(ROOT / 'tests/cases')]
suite = unittest.defaultTestLoader.loadTestsFromNames(['test_iff_provider', 'test_radar_iff_consumer',
    'test_radar_coalition_metadata', 'test_radar_source_contract', 'test_datalink_admission', 'test_cm_native_events'])
with (OUT / 'iff-lua-tests.log').open('w', encoding='utf-8') as stream:
    tests = unittest.TextTestRunner(stream=stream, verbosity=2).run(suite)
lua = LuaRuntime(unpack_returned_tuples=True)
lua.globals().lint_path = (ROOT / 'tools/vendor/luacheck/src').as_posix()
lua.execute('package.path=lint_path.."/?.lua;"..lint_path.."/?/init.lua;"..package.path; '
            'checker=require("luacheck"); assert(checker._VERSION=="1.2.0")')
sys.path.insert(0, str(ROOT / 'tools'))
from lint_radar_lua import HOST
lua.globals().host = lua.table_from(HOST)
lua.execute('function check(s)return checker.check_strings({s}, '
            '{std="lua51",globals=host,max_line_length=120})[1]end')
findings = []
for name in LUA:
    relative = 'Cockpit/Scripts/' + name
    source = (ROOT / relative).read_text(encoding='utf-8-sig')
    lua.execute('assert(loadstring(...))', source)
    old = subprocess.run(['git', 'show', 'HEAD:' + relative], cwd=ROOT, capture_output=True).stdout.decode('utf-8-sig')
    baseline = Counter((row['code'], row['name']) for row in lua.globals().check(old).values())
    for row in lua.globals().check(source).values():
        key = row['code'], row['name']
        if baseline[key]: baseline[key] -= 1
        else: findings.append(dict(file=relative, line=row['line'], code=row['code'], name=row['name']))
after = hashes()
result = dict(passed=tests.wasSuccessful() and not findings and before == after,
    source_before=before, source_after=after, source_stable=before == after,
    native_targets=['iff_owner', 'radar_packet_admission'], native_passed=True,
    python_cases=tests.testsRun, failures=len(tests.failures), errors=len(tests.errors),
    lua51_compiled=len(LUA), new_lint_findings=findings, dcs_operated=False)
(OUT / 'IFF-RESULTS.json').write_text(json.dumps(result, indent=2) + '\n', encoding='utf-8')
print(json.dumps({k:v for k,v in result.items() if not k.startswith('source_')}, indent=2))
raise SystemExit(0 if result['passed'] else 1)
