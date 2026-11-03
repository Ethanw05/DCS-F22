"""Separate native and Lua component timings; not a DCS frame-time guarantee."""
import argparse
import json
from pathlib import Path
import statistics
import time

from verify_native_tactical import scene, step


# Full sensor capacity, with three cooperative wingman reports among 64 donors.
# These are input packets, not simulations of three additional aircraft cockpits.
CAPACITY = '''
values.F22_MWS_EPOCH=1;values.F22_MWS_PUBLISH_SCHEMA=1
values.F22_IRST_READY=1;values.F22_IRST_EPOCH=1
values.F22_IRST_SCAN_AZ=0;values.F22_IRST_SCAN_EL=0
for j=1,16 do
    local p=string.format('F22_MWS_%02d_',j)
    values[p..'VALID']=1;values[p..'SOURCE']=500+j
    values[p..'AGE']=0;values[p..'AZ']=-1+j*.02;values[p..'EL']=.1
    p=string.format('F22_IRST_%02d_',j)
    values[p..'VALID']=1;values[p..'ID']=700+j
    values[p..'AZ']=-.5+j*.02;values[p..'EL']=.2
end
for j=1,64 do
    local p=string.format('F22_DL_RX_%02d_',j)
    values[p..'REPORTER']=800+j%3
    if j<=3 then
        values[p..'SOURCE']=values[p..'REPORTER'];values[p..'PPLI']=1
        values[p..'AFFILIATION']=1;values[p..'FLIGHT']=1
    end
end
local update=step
function step(i)
    local now=100+i*.05
    values.F22_MWS_PUBLISH_SEQUENCE=i*2+2;values.F22_MWS_PUBLISH_TIME=now
    values.F22_IRST_SEQ=i*2+2;values.F22_IRST_TIME=now
    for j=1,16 do values[string.format('F22_IRST_%02d_TIME',j)]=now end
    update(i)
end
'''


def lua_time(host, iterations):
    host.execute("collectgarbage('restart')")
    elapsed = []
    for trial in range(5):
        host.execute("collectgarbage('collect');writes=0;lookups=0")
        start = time.perf_counter()
        host.execute(f'for i=1,{iterations} do step({(trial+1)*iterations}+i) end')
        elapsed.append((time.perf_counter() - start) * 1000 / iterations)
    return {'median_ms': statistics.median(elapsed), 'trials_ms': elapsed,
            'writes_per_update': host.env.writes / iterations}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--library', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--baseline', default='7e55e1e')
    args = parser.parse_args()
    result = {'scope': __doc__, 'baseline': args.baseline, 'cases': {}}
    for count, full in ((0, False), (16, False), (64, False), (64, True)):
        old, new, native = scene(args.library, args.baseline, count, True)
        try:
            if full:
                for host in (old, new):
                    host.execute(CAPACITY)
            for frame in range(1, 101):
                old.env.step(frame)
                step(new, native, frame)
            samples = [native.measure(native.pointer, 1000) for _ in range(5)]
            counters = {key: native.counter(native.pointer, i) / 1000
                        for i, key in enumerate(('reads', 'writes', 'resolves'))}
            before, bridge = lua_time(old, 100), lua_time(new, 1000)
            name = '176_three_wingmen' if full else str(count*2+min(count, 16))
            case = {'old_lua': before, 'lua_bridge': bridge,
                    'native_median_ms': statistics.median(samples), 'native_trials_ms': samples,
                    'component_sum_ms': statistics.median(samples) + bridge['median_ms'],
                    'native_calls_per_update': counters}
            result['cases'][name] = case
            print(name, case['component_sum_ms'], 'ms component sum', flush=True)
        finally:
            native.close()
    args.output.write_text(json.dumps(result, indent=2) + '\n')


if __name__ == '__main__':
    main()
