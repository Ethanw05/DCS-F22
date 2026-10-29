"""Verify the current range and SAM changes without installing files or operating DCS."""
from collections import Counter
from pathlib import Path
import hashlib
import json
import os
import subprocess
import sys
import unittest

from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[4]
OUT = ROOT.parent / 'F22-Build/parity-20261029/radar'
OUT.mkdir(parents=True, exist_ok=True)
SOURCES = ['EFM/source/AesaRadar.cpp', 'EFM/source/AesaRadar.h',
           'EFM/source/NativeAesaRadar.cpp', 'EFM/source/NativeAesaRadar.h']
LUA = ['Radar_Computer', 'Radar_System', 'Radar_Data_Bridge', 'Radar_STT', 'Radar_Donor_Cue',
       'Radar_Commands', 'Radar_Sensor_Tasking', 'MFD_Controls', 'Radar_Velocity_View', 'AESA_Control']
SOURCES += ['Cockpit/Scripts/Systems/' + name + '.lua' for name in LUA]
SOURCES += ['tests/native/radar_range.cpp', 'tests/native/radar_range.cmake',
            'tests/cases/test_radar_range_parity.py', 'tests/cases/test_radar_sam.py',
            'tests/cases/test_radar_vsr.py', 'Cockpit/Scripts/PMFD_CENTER/radar_format.lua',
            'Cockpit/Scripts/Systems/Navigation_Kinematics.lua']


def hashes():
    return {name: hashlib.sha256((ROOT / name).read_bytes()).hexdigest() for name in SOURCES}


before = hashes()
head = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip()
lines = ['@echo off', 'call "C:\\Program Files\\Microsoft Visual Studio\\18\\Community\\VC\\Auxiliary\\Build\\vcvars64.bat"',
         'if errorlevel 1 exit /b 1']
for name in ('radar_range', 'radar_interleave', 'radar_model_service'):
    lines += [f'cl /nologo /std:c++latest /EHsc /W4 /WX /analyze /DNOMINMAX '
              f'/I"{ROOT / "EFM/include"}" "{ROOT / ("tests/native/" + name + ".cpp")}" '
              f'"{ROOT / "EFM/source/AesaRadar.cpp"}" /Fe:{name}.exe',
              'if errorlevel 1 exit /b 1', name + '.exe', 'if errorlevel 1 exit /b 1']
(OUT / 'build.cmd').write_text('\n'.join(lines) + '\n', encoding='ascii')
build = subprocess.run(['cmd', '/c', 'build.cmd'], cwd=OUT, capture_output=True, text=True)
(OUT / 'native.log').write_text(build.stdout + build.stderr, encoding='utf-8')
if build.returncode:
    raise RuntimeError(build.stdout + build.stderr)

os.environ['F22_RADAR_INTERLEAVE_EXE'] = str(OUT / 'radar_interleave.exe')
sys.path[:0] = [str(ROOT / 'tests'), str(ROOT / 'tests/cases')]
modules = ['test_radar_range_parity', 'test_radar_interleave', 'test_radar_source_contract',
           'test_radar_track_buttons', 'test_radar_cursor_cartesian',
           'test_radar_coalition_metadata', 'test_radar_geometry_controls',
           'test_radar_target_handoff', 'test_radar_sam', 'test_radar_vsr', 'test_radar_pilot_presentation']
suite = unittest.defaultTestLoader.loadTestsFromNames(modules)
with (OUT / 'lua-tests.log').open('w', encoding='utf-8') as stream:
    tests = unittest.TextTestRunner(stream=stream, verbosity=2).run(suite)

lua = LuaRuntime(unpack_returned_tuples=True)
lua.globals().lint_path = (ROOT / 'tools/vendor/luacheck/src').as_posix()
lua.execute('package.path=lint_path.."/?.lua;"..lint_path.."/?/init.lua;"..package.path')
lua.execute('checker=require("luacheck"); assert(checker._VERSION=="1.2.0")')
sys.path.insert(0, str(ROOT / 'tools'))
from lint_radar_lua import HOST
lua.globals().host_globals = lua.table_from(HOST)
lua.execute('function check(s) return checker.check_strings({s}, '
            '{std="lua51",globals=host_globals,max_line_length=120})[1] end')
lint_new = []
for name in LUA:
    relative = 'Cockpit/Scripts/Systems/' + name + '.lua'
    source = (ROOT / relative).read_text(encoding='utf-8-sig')
    lua.execute('assert(loadstring(...))', source)
    saved = subprocess.run(['git', 'show', head + ':' + relative], cwd=ROOT, capture_output=True)
    old = saved.stdout.decode('utf-8-sig') if saved.returncode == 0 else ''
    baseline = Counter((row['code'], row['name']) for row in lua.globals().check(old).values())
    for warning in lua.globals().check(source).values():
        key = warning['code'], warning['name']
        if baseline[key]:
            baseline[key] -= 1
        else:
            lint_new.append(dict(file=relative, line=warning['line'], code=warning['code'], name=warning['name']))
after = hashes()
result = dict(source_head=head, source_before=before, source_after=after,
              source_stable=before == after, native_passed=build.returncode == 0,
              python_cases=tests.testsRun, failures=len(tests.failures), errors=len(tests.errors),
              lua51_compiled=len(LUA), new_luacheck_findings=lint_new, dcs_operated=False,
              native_targets=['radar_range', 'radar_interleave', 'radar_model_service'],
              binaries={name: hashlib.sha256((OUT / (name + '.exe')).read_bytes()).hexdigest()
                        for name in ('radar_range', 'radar_interleave', 'radar_model_service')})
result['passed'] = tests.wasSuccessful() and not lint_new and before == after
(OUT / 'RESULTS.json').write_text(json.dumps(result, indent=2) + '\n', encoding='utf-8')
print(json.dumps({key: value for key, value in result.items() if not key.startswith('source_') and key != 'binaries'}, indent=2))
raise SystemExit(0 if result['passed'] else 1)
