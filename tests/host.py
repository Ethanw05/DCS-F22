"""Explicit host inputs for new requirement cases; never imports legacy tests."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]


class Host:
    def __init__(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        module = self.lua.execute((ROOT / 'tests/host.lua').read_text(encoding='utf-8'))
        self.state = module.new((ROOT / 'Cockpit/Scripts').as_posix() + '/')
        self.env = self.state.env
        # Named retired owners remain available solely as offline behavioral
        # references. Active runtime files always win; there is no generic
        # missing-file fallback and the aircraft never loads this test tree.
        reference = ROOT / 'tests/reference/tactical'
        self.env.retired_tactical = self.lua.table_from({
            (ROOT / 'Cockpit/Scripts/Systems' / p.name).as_posix(): p.as_posix()
            for p in reference.glob('*.lua') if p.name != 'Tactical_Picture.lua'
            and not (ROOT / 'Cockpit/Scripts/Systems' / p.name).is_file()
        })
        self.execute('''
            local load=dofile
            function dofile(path)
                local normalized=path:gsub('\\\\','/')
                return load(retired_tactical[normalized] or path)
            end
        ''')

    def tactical_reference(self):
        """Opt into the retired complete Lua owner for a reference-only case."""
        key = (ROOT / 'Cockpit/Scripts/Systems/Tactical_Picture.lua').as_posix()
        self.env.retired_tactical[key] = (ROOT / 'tests/reference/tactical/Tactical_Picture.lua').as_posix()

    def seed(self, values):
        """Only the case author supplies sample provenance, validity and clocks."""
        for name, value in values.items():
            self.state['values'][name] = value

    def sensor(self, name, result):
        if isinstance(result, tuple):
            self.state.sensors[name] = lambda: result
        else:
            self.state.sensors[name] = lambda: result

    def load(self, relative):
        return self.env.dofile(str(ROOT / 'Cockpit/Scripts' / relative))

    def execute(self, source):
        execute = self.lua.eval('function(env, text) local f=assert(loadstring(text)); setfenv(f,env); return f() end')
        return execute(self.env, source)

    def update(self):
        self.env.update()

    def get(self, name):
        return self.state['values'][name]
