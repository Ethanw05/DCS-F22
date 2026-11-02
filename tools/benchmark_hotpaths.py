"""Compare actual Lua owners against a Git baseline; not a DCS FPS benchmark."""
import argparse
import json
from pathlib import Path
import statistics
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tests'))
from host import Host

MODULES = ('MFD_Controller', 'MFD_Controls', 'Tactical_Radar_History', 'Tactical_RF_Association')


def host(baseline=None):
    h = Host()
    if baseline:
        replacements = {}
        for name in MODULES:
            path = 'Cockpit/Scripts/Systems/' + name + '.lua'
            replacements[(ROOT / path).as_posix()] = subprocess.check_output(
                ['git', 'show', baseline + ':' + path], cwd=ROOT).decode('utf-8-sig')
        h.env.benchmark_sources = h.lua.table_from(replacements)
        h.execute('''
            local original=dofile
            function dofile(path)
                local source=benchmark_sources[path]
                if not source then return original(path) end
                local chunk=assert(loadstring(source));setfenv(chunk,getfenv(1));return chunk()
            end
        ''')
    return h


MFD = '''
values={HUD_MODE=2,F22_RADAR_SEARCH_HEIGHT_DEG=40,F22_RADAR_SEARCH_WIDTH_DEG=120}
lookups,writes=0,0
local slots={}
function parameter(key)
    lookups=lookups+1
    if not slots[key] then
        slots[key]={get=function()return values[key] or 0 end,
            set=function(_,v)writes=writes+1;values[key]=v end}
    end
    return slots[key]
end
controller=dofile(LockOn_Options.script_path..'Systems/MFD_Controller.lua').new(parameter,function()end,function()end)
controller:update(true,false)
function step(i) controller:update(true,false) end
'''

HISTORY = '''
history=dofile(LockOn_Options.script_path..'Systems/Tactical_Radar_History.lua')
store=history.new();batch={epoch=1,contacts={[1]={n=100,u=5000,e=0,position_sigma_m=10}}}
for i=1,256 do batch.contacts[1].time=i*.05;store:update(batch,i*.05) end
function step(i)
    for j=1,64 do
        local stamp=12.8-(j%8)*.1-.025
        assert(history.at(store.tracks[1],stamp))
    end
end
'''

FUSION = '''
A=dofile(LockOn_Options.script_path..'Systems/Tactical_Association.lua').new()
limits={radar=20,rf=12,mws=3,datalink=26,irst=2.5}
batches={radar={epoch=1,contacts={}},rf={contacts={}},datalink={contacts={}}}
for i=1,16 do
    local n,e=20000+i*2000,i*2000
    batches.radar.contacts[i]={source=i,time=100,epoch=1,az=math.atan2(e,n),el=0,
        n=n,u=0,e=e,vn=0,vu=0,ve=0,velocity_valid=true,position_sigma_m=10,velocity_sigma_mps=2}
    batches.rf.contacts[i]={source=100+i,time=100,epoch=1,az=math.atan2(e,n),el=0,general=1,
        world={n/math.sqrt(n*n+e*e),0,e/math.sqrt(n*n+e*e)},bearing_origin={n=0,u=0,e=0,time=100}}
    batches.datalink.contacts[i]={source=200+i,reporter=800,link=2,time=100,epoch=1,
        az=math.atan2(e,n),el=0,n=n,u=0,e=e,vn=0,vu=0,ve=0,
        observation_known=false,received=100}
end
for i=1,128 do
    local stamp=100+i*.05
    for _,o in pairs(batches.radar.contacts) do o.time=stamp end
    A.history:update(batches.radar,stamp)
end
function step(i)
    local now=106.4+i*.05
    for _,o in pairs(batches.radar.contacts) do o.time=now end
    for _,o in pairs(batches.rf.contacts) do o.time=now-.075;o.bearing_origin.time=now-.075 end
    for _,o in pairs(batches.datalink.contacts) do o.time=now;o.received=now end
    A:associate(batches,now,limits)
end
'''

MFD_CHANGING = MFD + '''
function step(i)
    values.F22_RADAR_SEARCH_HEIGHT_DEG=10*(i%4+1)
    controller:update(true,false)
end
'''


def measure(setup, baseline, count):
    h = host(baseline)
    h.execute(setup)
    h.execute('for i=1,100 do step(i) end')
    elapsed = []
    for trial in range(5):
        h.execute('collectgarbage("collect");lookups=0;writes=0')
        start = time.perf_counter()
        h.execute(f'for i=1,{count} do step({(trial+1)*count}+i) end')
        elapsed.append((time.perf_counter() - start) * 1000 / count)
    result = {'ms_per_update': statistics.median(elapsed),
              'handle_lookups_per_update': h.env.lookups / count,
              'parameter_writes_per_update': h.env.writes / count}
    # Separate bounded allocation probe; never changes the simulator collector.
    result['allocated_kib_per_update'] = h.execute('''
        collectgarbage('collect');collectgarbage('stop')
        local before=collectgarbage('count')
        for i=1,100 do step(10000+i) end
        local allocated=(collectgarbage('count')-before)/100
        collectgarbage('restart');return allocated
    ''')
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--baseline', required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    result = {'baseline': args.baseline, 'scope': 'Lua 5.1 host ports; no native DCS/render timing', 'cases': {}}
    for name, setup, count in [('mfd_idle', MFD, 2000), ('mfd_changing', MFD_CHANGING, 2000),
                                ('history_64_queries', HISTORY, 1000),
                                ('fusion_48_observations', FUSION, 300)]:
        result['cases'][name] = {version: measure(setup, revision, count)
                                for version, revision in [('before', args.baseline), ('after', None)]}
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2) + '\n')
    print(json.dumps(result, indent=2))


if __name__ == '__main__':
    main()
