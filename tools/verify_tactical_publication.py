"""Compare all tactical packet fields with the baseline during changing updates."""
import argparse
import json
from pathlib import Path
import benchmark_hotpaths as bench
from benchmark_tactical_publication import workload

SCENE = '''
function packet()
    local result={}
    for key,value in pairs(values)do
        if key:match('^F22_TACTICAL_')then result[key]=value end
    end
    return result
end
function change(i)
    values.F22_RADAR_TACTICAL_01_AZ=math.sin(i*.1)*.3
    values.F22_RADAR_TACTICAL_01_SELECTED=i%2
    values.F22_RADAR_TACTICAL_01_IDENTITY_KNOWN=1
    values.F22_RADAR_TACTICAL_01_IDENTITY_TIME=100+i*.05
    values.F22_RADAR_TACTICAL_01_FRIENDLY=i%3==1 and 1 or 0
    values.F22_RADAR_TACTICAL_01_HOSTILE=i%3==2 and 1 or 0
    for j,o in ipairs(rf)do o.signal=1+i%3;o.power=(i%10)/10 end
    if i%20==0 then picture:reset()end
    step(i)
    if i%30==0 then picture:update(100+i*.05,{},false)end
end
'''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--baseline', required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    bench.MODULES = ('Tactical_Picture',)
    updates = 0
    for count in (0, 16, 64):
        hosts = [bench.host(args.baseline), bench.host()]
        for h in hosts:
            # Control the unchanged fusion merger's GC-sensitive hash tie order.
            h.execute("collectgarbage('stop')")
            h.execute(workload(count) + SCENE)
        for frame in range(1, 101):
            for h in hosts:
                h.env.change(frame)
            old, new = [dict(h.env.packet()) for h in hosts]
            if old != new:
                changed = {k: (v, new.get(k)) for k, v in old.items() if new.get(k) != v}
                raise AssertionError((count, frame, changed))
            updates += 1
        print(count, '100 snapshots identical', flush=True)
    result = {'baseline': args.baseline, 'updates_compared': updates, 'fields_per_packet': len(old),
              'equal': True, 'scope': 'offline packet equivalence; collection controlled for existing merger ties'}
    args.output.write_text(json.dumps(result, indent=2) + '\n')


if __name__ == '__main__':
    main()
