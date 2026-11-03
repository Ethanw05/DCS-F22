"""Compare native geometry decisions with the retired Lua policy on admitted pairs."""
import argparse
import ctypes as ct
import itertools
import json
import math
from pathlib import Path
import random

import benchmark_hotpaths as bench

SENSORS = ('radar', 'rf', 'mws', 'datalink', 'irst')
LIMITS = (20, 12, 3, 26, 2.5)


def observation(sensor, source, rng, case):
    age = rng.uniform(0, min(LIMITS[sensor] - .01, 1 if case % 3 else LIMITS[sensor]))
    time = 100 - age
    position = (20000 + rng.uniform(-600, 600), rng.uniform(-100, 100), rng.uniform(-600, 600))
    velocity = (100 + rng.uniform(-80, 80), 0, rng.uniform(-30, 30))
    az, el = rng.uniform(-.08, .08), rng.uniform(-.02, .02)
    o = dict(source=source, epoch=1, time=time, az=az, el=el, signal=1,
             general=1 if case % 5 else rng.choice((2, 3)))
    if sensor in (0, 3):
        o.update(zip(('n', 'u', 'e'), position))
        o.update(zip(('vn', 'vu', 've'), velocity))
        o.update(velocity_valid=case % 7 != 0, position_sigma_m=rng.choice((0, 5, 100, 500)),
                 velocity_sigma_mps=rng.choice((0, 2, 25, 60)))
        if case % 19 == 0:
            o.pop('n')
    if sensor == 3:
        o.update(reporter=source if case % 4 == 0 else 800, link=2,
                 ppli=case % 4 == 0, friendly=case % 4 == 0, observation_known=case % 2 == 0)
        if case % 17:
            o['received'] = time
    if sensor == 1 and case % 11:
        o['world'] = (math.cos(az) * math.cos(el), math.sin(el), math.sin(az) * math.cos(el))
        o['bearing_origin'] = dict(n=0, u=0, e=0, time=time)
    return o


def flatten(sensor, o):
    missing = float('nan')
    values = [sensor, o['source'], o['epoch'], o.get('reporter', 0), o.get('link', 0), int(o.get('ppli', False)),
              o['time'], o.get('received', missing)]
    values.extend(o.get(k, missing) for k in ('n', 'u', 'e', 'vn', 'vu', 've'))
    values.extend((o['az'], o['el'], int(o.get('velocity_valid', False)), o.get('position_sigma_m', missing),
                   o.get('velocity_sigma_mps', missing), int(o.get('observation_known', False)),
                   int(o.get('friendly', False)), o.get('general', 0)))
    values.extend(o.get('world', (missing, missing, missing)))
    origin = o.get('bearing_origin', {})
    values.extend(origin.get(k, missing) for k in ('n', 'u', 'e', 'time'))
    return (ct.c_double * 29)(*values)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--library', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    dll = ct.CDLL(str(args.library.resolve()))
    score = dll.tactical_score
    score.argtypes = [ct.POINTER(ct.c_double)] * 3
    score.restype = None
    h = bench.host()
    h.execute('''
        geometry=dofile(LockOn_Options.script_path..'Systems/Tactical_Association_Geometry.lua')
        function pair(a,b,sa,sb)
            local left={sensor=sa,observation=a,identity=1,rf_estimate={},position_buffer={}}
            local right={sensor=sb,observation=b,identity=2,rf_estimate={},position_buffer={}}
            geometry.prepare(left,100);geometry.prepare(right,100)
            local value,ranked,veto,confirm=geometry.score(left,right,100)
            return value~=nil,not not ranked,not not veto,not not confirm,value or 0
        end
    ''')
    def lua(o):
        result = h.lua.table_from({k: v for k, v in o.items() if k not in ('world', 'bearing_origin')})
        if 'world' in o:
            result.world = h.lua.table_from(o['world'])
        if 'bearing_origin' in o:
            result.bearing_origin = h.lua.table_from(o['bearing_origin'])
        return result
    rng = random.Random(220120)
    count = 0
    for a, b in itertools.combinations(range(5), 2):
        for case in range(1000):
            left, right = observation(a, 900, rng, case), observation(b, 900 if case % 2 else 901, rng, case)
            expected = h.env.pair(lua(left), lua(right), SENSORS[a], SENSORS[b])
            output = (ct.c_double * 6)()
            score(flatten(a, left), flatten(b, right), output)
            assert output[5] == 2, ('admission', a, b, case)
            observed = tuple(bool(v) for v in output[:4])
            assert observed == expected[:4], (a, b, case, expected, list(output), left, right)
            if expected[0]:
                assert math.isclose(output[4], expected[4], rel_tol=1e-10, abs_tol=1e-10), (expected, list(output))
            count += 1
    result = {'pairs': count, 'scores_ranks_vetoes_confirmation': 'equal', 'seed': 220120}
    args.output.write_text(json.dumps(result, indent=2) + '\n')
    print(json.dumps(result, indent=2))


if __name__ == '__main__':
    main()
