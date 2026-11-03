"""Differential checks of the actual native tactical pipeline and cockpit Lua bridge."""
import argparse
import ctypes as ct
import json
import math
from pathlib import Path
import statistics
import sys

import benchmark_hotpaths as bench
from benchmark_tactical_publication import workload


class Native:
    def __init__(self, library):
        self.dll = ct.CDLL(str(library))
        signatures = {
            'create': (ct.c_void_p, []), 'destroy': (None, [ct.c_void_p]),
            'set': (None, [ct.c_void_p, ct.c_char_p, ct.c_double]),
            'text': (None, [ct.c_void_p, ct.c_char_p, ct.c_char_p]),
            'get': (ct.c_double, [ct.c_void_p, ct.c_char_p]),
            'update': (ct.c_int, [ct.c_void_p, ct.c_double]),
            'command': (None, [ct.c_void_p, ct.c_int]),
            'fault': (None, [ct.c_void_p, ct.c_char_p, ct.c_char_p]),
            'torn': (None, [ct.c_void_p, ct.c_char_p, ct.c_char_p]),
            'count': (ct.c_uint, [ct.c_void_p]),
            'name': (ct.c_char_p, [ct.c_void_p, ct.c_uint]),
            'tracks': (ct.c_uint, [ct.c_void_p]),
            'source': (ct.c_uint, [ct.c_void_p, ct.c_uint, ct.c_uint]),
            'measure': (ct.c_double, [ct.c_void_p, ct.c_uint]),
            'counter': (ct.c_uint64, [ct.c_void_p, ct.c_uint]),
        }
        for name, (result, arguments) in signatures.items():
            function = getattr(self.dll, 'tactical_' + name)
            function.restype, function.argtypes = result, arguments
            setattr(self, name, function)
        self.pointer = self.create()

    def close(self):
        if self.pointer:
            self.destroy(self.pointer)
            self.pointer = None

    def feed(self, values):
        for key, value in values.items():
            if isinstance(value, str):
                self.text(self.pointer, key.encode(), value.encode())
            elif isinstance(value, (int, float)):
                self.set(self.pointer, key.encode(), value)

    def outputs(self):
        result = {}
        for index in range(self.count(self.pointer)):
            key = self.name(self.pointer, index).decode()
            if key.startswith(('F22_TACTICAL_', 'F22_TSD_', 'F22_DONOR_', 'F22_DEFENSIVE_', 'F22_DEF_OV_')) and not key.startswith('F22_TACTICAL_INPUT_'):
                result[key] = self.get(self.pointer, key.encode())
        return result


def equivalent(old, new, allow_cluster_reordering=False):
    """Compare values after mapping stable observation memberships to native IDs.

    Native ordering is explicit; the old Lua owner used hash iteration for IDs
    and tied component merging. IDs are opaque, so compare the complete track
    payload by membership, then translate references in display publications.
    """
    result = []
    old_rows, new_rows = {}, {}
    for values, rows in ((old, old_rows), (new, new_rows)):
        for index in range(1, int(values.get('F22_TACTICAL_COUNT', 0)) + 1):
            prefix = f'F22_TACTICAL_{index:02d}_'
            row = {key[len(prefix):]: value for key, value in values.items() if key.startswith(prefix)}
            rows[row['SOURCE']] = row
    # SOURCE and radar provenance identify all radar-containing rows. Bearing-only
    # rows include direction/range/source mask in the key, avoiding numeric-ID guesses.
    def key(row):
        return (row['RADAR_SOURCE'], row['SOURCES'], round(row['AZ'], 8), round(row['EL'], 8),
                row['DATALINK_REPORTER'], row['LABEL_CODE'])
    available = {}
    for source, row in new_rows.items():
        available.setdefault(key(row), []).append((source, row))
    id_map = {0: 0}
    for source, row in old_rows.items():
        candidates = available.get(key(row), [])
        if not candidates:
            result.append(('missing membership', key(row)))
            continue
        native_source, peer = candidates.pop(0)
        id_map[source] = native_source
        for field, value in row.items():
            if field == 'SOURCE':
                continue
            other = peer.get(field)
            if other is None or not math.isclose(value, other, rel_tol=1e-10, abs_tol=1e-9):
                result.append((source, field, value, other))
    if len(old_rows) != len(new_rows):
        result.append(('count', len(old_rows), len(new_rows)))
    for key, value in old.items():
        if not key.startswith(('F22_TSD_', 'F22_DONOR_', 'F22_DEFENSIVE_', 'F22_DEF_OV_')) or key.startswith('F22_DONOR_CUE_') or key == 'F22_DONOR_HANDOFF_AVAILABLE':
            continue
        # Display lists have deterministic but different ID tie order; separately
        # compare per-source rows below. Aggregate counts still must agree.
        if any(key.startswith(prefix) for prefix in ('F22_TSD_DL_', 'F22_TSD_GEO_', 'F22_TSD_BEARING_')):
            suffix = key.rsplit('_', 1)[-1]
            if suffix not in ('TOTAL', 'SHOWN', 'OMITTED', 'COUNT', 'OVERFLOW') or any(c.isdigit() for c in key[4:]):
                continue
        if key.startswith('F22_DEF_OV_') and any(c.isdigit() for c in key[4:]):
            continue
        if allow_cluster_reordering and key in ('F22_TSD_BEARING_SHOWN', 'F22_TSD_BEARING_OMITTED'):
            continue  # Canonical IDs replace Lua hash-order ties; cluster representatives can change.
        other = new.get(key)
        if key in ('F22_DONOR_SOURCE', 'F22_DEFENSIVE_SOURCE'):
            value = id_map.get(value, value)
        if other is not None and not math.isclose(value, other, rel_tol=1e-10, abs_tol=1e-9):
            result.append((key, value, other))
    for family, size in (('F22_TSD_DL_', 24), ('F22_TSD_GEO_', 8), ('F22_DEF_OV_', 16)):
        for values, native in ((old, False), (new, True)):
            rows = {}
            for index in range(1, size + 1):
                prefix = f'{family}{index:02d}_'
                if values.get(prefix + 'VALID') != 1:
                    continue
                row = {key[len(prefix):]: value for key, value in values.items() if key.startswith(prefix)}
                source = row.pop('SOURCE')
                rows[source if native else id_map.get(source, source)] = row
            if not native:
                previous = rows
            else:
                for source, row in previous.items():
                    peer = rows.get(source)
                    if peer is None:
                        result.append((family, 'missing display', source))
                        continue
                    for field, value in row.items():
                        if not math.isclose(value, peer[field], rel_tol=1e-10, abs_tol=1e-9):
                            result.append((family, source, field, value, peer[field]))
    return result


def scene(library, baseline, count, moving=False):
    bench.MODULES = ('Tactical_Picture',)
    old, new = bench.host(baseline), bench.host()
    native = Native(library)
    new.env.native_command = lambda command: native.command(native.pointer, int(command))
    new.execute('function dispatch_action(_, command, value) if command==10853 then native_command(value) end end')
    for host in (old, new):
        host.execute("collectgarbage('stop')")
        host.execute(workload(count, moving))
    old.execute('''
        legacy_defense=dofile(LockOn_Options.script_path..'Systems/EW_Defensive.lua').new(
            put,dofile(LockOn_Options.script_path..'Systems/RWR_Computer.lua').label_code,sensors)
        legacy_overview=dofile(LockOn_Options.script_path..'Systems/Defensive_Overview.lua').new(get,put,sensors)
        local update=step
        function step(i)
            update(i)
            legacy_defense.now=100+i*.05
            legacy_defense:update(picture.store.contacts,false)
            legacy_overview:update(100+i*.05,picture.store.contacts,true,false,legacy_defense.source)
        end
    ''')
    return old, new, native


def step(host, native, frame):
    host.env.step(frame)
    native.feed(dict(host.env['values']))
    assert native.update(native.pointer, 100 + frame * .05)
    outputs = native.outputs()
    for key, value in outputs.items():
        host.env['values'][key] = value
    host.env['values']['F22_TACTICAL_NATIVE_READY'] = 1
    host.env['values']['F22_TACTICAL_NATIVE_TIME'] = 100 + frame * .05
    host.env['values']['F22_TACTICAL_NATIVE_GENERATION'] = host.env.picture.generation
    return outputs


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--library', type=Path, required=True)
    parser.add_argument('--baseline', default='7e55e1e')
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    checked = 0
    for count, moving in ((0, False), (1, False), (16, False), (64, False), (64, True)):
        old, new, native = scene(args.library, args.baseline, count, moving)
        try:
            for frame in range(1, 101):
                old.env.step(frame)
                outputs = step(new, native, frame)
                differences = equivalent(dict(old.env['values']), outputs, allow_cluster_reordering=count > 1)
                if differences:
                    raise AssertionError((count, moving, frame, differences[:15]))
                checked += 1
            print(count, moving, '100 matched updates', flush=True)
        finally:
            native.close()
    args.output.write_text(json.dumps({'updates': checked, 'matched': True, 'cluster_tie_order': 'Intentional canonical-ID change; bearing total checked, tied cluster representatives/counts excluded'}, indent=2) + '\n')


if __name__ == '__main__':
    main()
