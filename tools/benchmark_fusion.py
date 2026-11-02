"""Compare full association updates at source capacities; not a DCS FPS test."""
import argparse
import json
from pathlib import Path
import benchmark_hotpaths as bench

MODULES = ('Tactical_Association', 'Tactical_Association_Geometry', 'Tactical_RF_Association', 'Datalink_Tracks')
COUNTS = {48: (16, 16, 16, 0, 0), 96: (32, 16, 32, 8, 8), 176: (64, 16, 64, 16, 16)}


def workload(count, wingmen=False):
    radar, rf, dl, mws, irst = COUNTS[count]
    setup = bench.FUSION.replace('for i=1,16 do', 'for i=1,64 do') + f'''
for i={radar + 1},64 do batches.radar.contacts[i]=nil;A.history.tracks[i]=nil end
for i={rf + 1},64 do batches.rf.contacts[i]=nil end
for i={dl + 1},64 do batches.datalink.contacts[i]=nil end
batches.mws={{contacts={{}}}};batches.irst={{contacts={{}}}};limits.irst=2.5
for i=1,{mws} do batches.mws.contacts[i]={{source=300+i,epoch=1,time=106.4,az=i*.05,el=0}} end
for i=1,{irst} do batches.irst.contacts[i]={{source=400+i,epoch=1,time=106.4,az=i*.05,el=0}} end
local original=step
function step(i)
    local now=106.4+i*.05
    for _,o in pairs(batches.mws.contacts)do o.time=now end
    for _,o in pairs(batches.irst.contacts)do o.time=now end
    original(i)
end
'''
    if wingmen:
        setup += '''
-- Three distinct friendly participants plus their surveillance reports. This
-- models extra awareness reports, not three additional player cockpit VMs.
for i=1,3 do
    local p=batches.datalink.contacts[i]
    p.source=900+i;p.reporter=p.source;p.ppli=true;p.friendly=true
    batches.rf.contacts[i].source=p.source
    for j=4,#batches.datalink.contacts do
        batches.datalink.contacts[j].reporter=901+j%3
    end
end
'''
    return setup


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--baseline', required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    bench.MODULES = MODULES
    result = {'baseline': args.baseline, 'scope': 'Lua 5.1 actual association owner', 'cases': {}}
    for count, wingmen in [(48, False), (96, False), (176, False), (176, True)]:
        name = str(count) + ('_three_wingmen_reports' if wingmen else '')
        result['cases'][name] = {version: bench.measure(workload(count, wingmen), revision, 100)
                                 for version, revision in [('before', args.baseline), ('after', None)]}
        print(name, result['cases'][name], flush=True)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2) + '\n')


if __name__ == '__main__':
    main()
