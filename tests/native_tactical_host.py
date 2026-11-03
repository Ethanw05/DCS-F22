"""Connect explicit Lua device fixtures to the compiled native tactical owner."""
import os
from pathlib import Path
import sys
import unittest
import weakref

from host import ROOT
sys.path.insert(0, str(ROOT / 'tools'))
from verify_native_tactical import Native


def connect(host):
    library = os.environ.get('F22_TACTICAL_TEST_DLL')
    if not library:
        raise unittest.SkipTest('Build f22_tactical_test and set F22_TACTICAL_TEST_DLL')
    native = Native(Path(library))
    weakref.finalize(host, native.close)
    reference = weakref.ref(host)
    original = host.env.dispatch_action

    def command(device, code, value):
        current = reference()
        if code == 10853:
            native.command(native.pointer, int(value))
        elif code == 10852:
            values = current.state['values']
            native.feed(dict(values))
            okay = native.update(native.pointer, current.state.time)
            for key, number in native.outputs().items():
                values[key] = number
            values['F22_TACTICAL_NATIVE_READY'] = int(okay)
            values['F22_TACTICAL_NATIVE_TIME'] = current.state.time
            values['F22_TACTICAL_NATIVE_GENERATION'] = values['F22_TACTICAL_INPUT_GENERATION']
        else:
            original(device, code, value)

    host.env.native_dispatch = command
    host.execute('function dispatch_action(d,c,v) native_dispatch(d,c,v) end')
    return native
