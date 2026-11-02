"""Compare complete association state against a Git baseline over changing scenes."""
import argparse
import json
from pathlib import Path
import benchmark_hotpaths as bench
from benchmark_fusion import MODULES, workload

SCENE = '''
local function sorted_keys(t)
    local keys={};for key in pairs(t)do keys[#keys+1]=key end
    table.sort(keys);return keys
end
function signature()
    local result={tostring(A.next_id)}
    for _,key in ipairs(sorted_keys(A.identities))do
        result[#result+1]=key..'='..A.identities[key]
        local evidence=A.evidence[key]
        for _,peer in ipairs(sorted_keys(evidence.links))do result[#result+1]='link:'..peer end
    end
    for _,key in ipairs(sorted_keys(A.stale.records))do
        local r=A.stale.records[key]
        result[#result+1]=key..':'..r.first..':'..r.last..':'..r.count
    end
    return table.concat(result,'|')
end
function evolve(frame,scenario)
    local now=106.4+frame*.25
    if frame==80 or frame==160 then A:reset() end
    batches.radar.epoch=1+math.floor(frame/80)
    for id,o in pairs(batches.radar.contacts)do
        o.epoch=batches.radar.epoch
        o.time=now-(id%4==0 and .4 or 0)
        o.n=20000+id*650+frame*25;o.e=id*500+math.sin(frame*.1+id)*300
        o.vn=100;o.ve=50;o.position_sigma_m=5+(id%5)*15
        o.az=math.atan2(o.e,o.n)
        if scenario==2 then o.e=id%2*100;o.az=0 end
        if scenario==3 and id%7==0 then o.vn=0/0 end
    end
    for id,o in pairs(batches.datalink.contacts)do
        local last=frame-frame%48
        if frame%48==0 or frame==1 then
            o.time=106.4+last*.25;o.received=o.time
            o.n=20000+id*650+last*25;o.e=id*500+math.sin(last*.1+id)*300
        end
        o.vn=100;o.ve=50;o.az=math.atan2(o.e,o.n)
        o.observation_known=scenario==3 and id%2==0
        if scenario==2 then o.e=id%2*100;o.az=0 end
        if scenario==3 and id%9==0 then o.received=nil end
        if scenario==4 and frame%120>60 then o.time=now-20;o.received=now-20 end
    end
    for id,o in pairs(batches.rf.contacts)do
        local unique=scenario==3 and id*.004 or 0
        o.time=now-.075-unique;o.bearing_origin.time=o.time
        o.bearing_origin.e=frame*10
        o.az=math.atan2(id*500+math.sin(frame*.1+id)*300-frame*10,20000+id*650+frame*25)
        if scenario==2 then o.az=0 end
        o.world[1]=math.cos(o.az);o.world[3]=math.sin(o.az)
        o.general=id%5==0 and (frame%40<20 and 2 or 3) or 1
    end
    for id,o in pairs(batches.mws.contacts)do o.time=now;o.az=id*.03 end
    for id,o in pairs(batches.irst.contacts)do o.time=now;o.az=id*.03 end
    A:associate(batches,now,limits)
end
'''


def compare_scores(baseline):
    checks = 0
    for scenario in range(1, 5):
        h = bench.host(baseline)
        h.execute('''
            reference=dofile(LockOn_Options.script_path..'Systems/Tactical_Association_Geometry.lua')
            benchmark_sources={}
            candidate=dofile(LockOn_Options.script_path..'Systems/Tactical_Association_Geometry.lua')
            function compare_scores(now)
                local count=A:prepare(batches,now,limits);local checked=0
                for i=1,count do for j=i+1,count do
                    local a,b=A.entries[i],A.entries[j]
                    local s,r,v,c=reference.score(a,b,now)
                    local ns,nr,nv,nc=candidate.score(a,b,now)
                    assert(s==ns and r==nr and v==nv and c==nc,a.key..'/'..b.key)
                    checked=checked+1
                end end
                return checked
            end
        ''')
        h.execute(workload(176, wingmen=True) + SCENE)
        # Collection is active here. Both scorers receive exactly the same
        # prepared inputs, independently of unordered merge tie decisions.
        for frame in (1, 32, 64, 80, 127, 160, 185, 199):
            h.env.evolve(frame, scenario)
            checks += h.env.compare_scores(106.4 + frame * .25)
        print('pair scores', scenario, 'identical', flush=True)
    return checks


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--baseline', required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    bench.MODULES = MODULES
    checks = 0
    for count in (48, 96, 176):
        for scenario in range(1, 5):
            hosts = [bench.host(args.baseline), bench.host()]
            for h in hosts:
                # The original merger iterates hash tables with pairs(). GC can
                # reclaim cleared string keys and alter tie iteration order.
                # Keep both comparison VMs on the same lifetime schedule; the
                # performance benchmark separately uses ordinary collection.
                h.execute("collectgarbage('stop')")
                h.execute(workload(count, wingmen=True) + SCENE)
            for frame in range(1, 201):
                for h in hosts:
                    h.env.evolve(frame, scenario)
                if hosts[0].env.signature() != hosts[1].env.signature():
                    raise AssertionError(f'Association differs: count={count}, scenario={scenario}, frame={frame}')
                checks += 1
            print(count, scenario, '200 updates identical', flush=True)
    pair_checks = compare_scores(args.baseline)
    result = {'baseline': args.baseline, 'updates_compared': checks,
              'pair_decisions_compared_with_normal_gc': pair_checks,
              'checked': ['all source-to-fused-ID mappings', 'next ID', 'direct pair evidence', 'stale confirmation records'],
              'equal': True, 'gc': 'stopped only in equivalence VMs to control existing unordered merge ties',
              'scope': 'synthetic offline scenes, not DCS AI simulation'}
    args.output.write_text(json.dumps(result, indent=2) + '\n')


if __name__ == '__main__':
    main()
