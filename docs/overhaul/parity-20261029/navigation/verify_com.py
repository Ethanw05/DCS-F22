"""Reproducible COM checks; optional native target rebuild, no installation or DCS launch."""
from pathlib import Path
import argparse
import hashlib
import io
import json
import re
import subprocess
import sys
import unittest

ROOT=Path(__file__).resolve().parents[4]
OUT=ROOT.parent/'F22-Build/parity-20261029/navigation'
LUA=['Cockpit/Scripts/Systems/'+name+'.lua' for name in (
    'COM_Controller','COM_UFC','COM_Lifecycle','COM_Radio_Config','COM1_Native','COM2_Native',
    'COM3_Native','COM_Intercom','UFC_Controller','Equipment_Profile')]+[
    'Cockpit/Scripts/devices.lua','Cockpit/Scripts/device_init.lua',
    'Input/F-22A/keyboard/default.lua','Input/F-22A/joystick/default.lua']
NATIVE=['EFM/source/'+name for name in ('NativeRadios.cpp','NativeRadios.h','NativeRadiosHost.h',
    'RadioRequests.h','RadioPTTLease.h')]
TESTS=['tests/cases/test_com_controller.py','tests/cases/test_com_ufc.py',
    'tests/cases/test_cni_menu_disposition.py','tests/native/comms.cpp','tests/native/comms.cmake']
sys.path[:0]=[str(ROOT/'tests'),str(ROOT/'tests/cases')]
from lupa.lua51 import LuaRuntime


def sha(path):return hashlib.sha256(path.read_bytes()).hexdigest()


def bindings():
    import pefile
    source=(ROOT/NATIVE[0]).read_text()
    names=[]
    for match in re.finditer(r'BIND\([^,]+,\s*[^,]+,\s*((?:"[^"]*"\s*)+)\);',source):
        names.append(''.join(re.findall(r'"([^"]*)"',match[1])))
    image=Path('D:/DCS/bin-mt/CockpitBase.dll')
    pe=pefile.PE(str(image),fast_load=True);pe.parse_data_directories(directories=[0])
    exports={s.name.decode():s.address for s in pe.DIRECTORY_ENTRY_EXPORT.symbols if s.name}
    result={'image':str(image),'sha256':sha(image),'timestamp':hex(pe.FILE_HEADER.TimeDateStamp),
        'image_size':hex(pe.OPTIONAL_HEADER.SizeOfImage),
        'bindings':{name:hex(exports[name]) if name in exports else None for name in names}}
    assert names and all(result['bindings'].values())
    (OUT/'COM-NATIVE-BINDINGS.json').write_text(json.dumps(result,indent=2))
    return len(names)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--native-build',type=Path,help='Optional configured combined build; rebuilds only f22_native_comms')
    args=parser.parse_args();OUT.mkdir(parents=True,exist_ok=True)
    before={name:sha(ROOT/name) for name in LUA+NATIVE+TESTS}
    stream=io.StringIO()
    suite=unittest.defaultTestLoader.loadTestsFromNames(['test_com_controller','test_com_ufc','test_cni_menu_disposition'])
    result=unittest.TextTestRunner(stream=stream,verbosity=2).run(suite)
    (OUT/'COM-LUA-TESTS.txt').write_text(stream.getvalue())
    lua=LuaRuntime(unpack_returned_tuples=True)
    compile_file=lua.eval('function(path)local f,e=loadfile(path);return f~=nil,e end')
    for name in LUA:
        ok,error=compile_file(str(ROOT/name))
        if not ok:raise RuntimeError(f'{name}: {error}')
    lint=subprocess.run([sys.executable,str(ROOT/'tools/lint_navigation_lua.py'),'--luacheck-src',
        str(ROOT.parent/'F22-Build/tools/luacheck-1.2.0/src'),'--base','a9de889','--files',*LUA],
        cwd=ROOT,capture_output=True,text=True)
    (OUT/'COM-LINT.txt').write_text(lint.stdout+lint.stderr)
    native={'run_here':False,'independent_review':'docs/overhaul/parity-20261029/flight/COM_REVIEW.md'}
    if args.native_build:
        logs=[]
        for command in [['cmake','--build',str(args.native_build),'--config','Release','--target','f22_native_comms'],
                        ['ctest','--test-dir',str(args.native_build),'-C','Release','-R','^replacement_native_comms$',
                         '--output-on-failure']]:
            run=subprocess.run(command,cwd=ROOT,capture_output=True,text=True)
            logs.append(run.stdout+run.stderr)
            if run.returncode:
                (OUT/'COM-NATIVE-TESTS.txt').write_text('\n'.join(logs));raise RuntimeError('Native COM verification failed')
        (OUT/'COM-NATIVE-TESTS.txt').write_text('\n'.join(logs))
        native={'run_here':True,'passed':True,'build':str(args.native_build)}
    count=bindings()
    after={name:sha(ROOT/name) for name in LUA+NATIVE+TESTS}
    report={'passed':result.wasSuccessful() and lint.returncode==0 and before==after,
        'lua_tests':result.testsRun,'failures':len(result.failures),'errors':len(result.errors),
        'lua_compiled':len(LUA),'native_bindings_present':count,'native':native,
        'source_stable':before==after,'source_sha256':after,'dcs_operated':False}
    (OUT/'COM-RESULTS.json').write_text(json.dumps(report,indent=2))
    print(json.dumps({k:v for k,v in report.items() if k!='source_sha256'}))
    raise SystemExit(not report['passed'])


if __name__=='__main__':main()
