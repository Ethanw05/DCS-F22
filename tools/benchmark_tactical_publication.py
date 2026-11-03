"""Actual tactical-picture updates, with explicit sensor and parameter ports."""
import argparse
import json
from pathlib import Path
import benchmark_hotpaths as bench

SETUP = '''
values={MAIN_POWER=1,F22_DATALINK_NATIVE_READY=1,F22_DL_RX_SCHEMA=2,
    F22_DL_RX_EPOCH=1,F22_DL_RX_OWN=999,F22_DL_RX_COUNT=__COUNT__,
    F22_RADAR_TACTICAL_SCHEMA=1,F22_RADAR_TACTICAL_SOURCE_EPOCH=1,F22_RADAR_RANGE_NM=160}
lookups,writes,packet_writes=0,0,0
local handles={}
local function handle(key)
    lookups=lookups+1
    if not handles[key] then
        local packet=key:match('^F22_TACTICAL_%d%d_')
        handles[key]={get=function()return values[key] or 0 end,
            set=function(_,value)
                writes=writes+1
                if packet then packet_writes=packet_writes+1 end
                values[key]=value
            end}
    end
    return handles[key]
end
local cached={}
function get(key)
    if not cached[key] then cached[key]=handle(key)end
    return cached[key]:get()
end
function put(key,value)
    if not cached[key] then cached[key]=handle(key)end
    cached[key]:set(value)
end
sensors={getSelfCoordinates=function()return 0,1000,0 end,getHeading=function()return 0 end,
    getPitch=function()return 0 end,getRoll=function()return 0 end}
picture=dofile(LockOn_Options.script_path..'Systems/Tactical_Picture.lua').new(get,put,sensors)
rf={}
for i=1,__COUNT__ do
    local prefix=string.format('F22_DL_RX_%02d_',i)
    local fields={SOURCE=200+i,REPORTER=800,LINK=2,TIME=100,OBSERVATION_KNOWN=0,
        OBSERVATION_TIME=0,RECEIVE_TIME=100,N=20000+i*2000,U=1000,E=i*2000,
        VN=100,VU=0,VE=0,AFFILIATION=-1,PPLI=0,FLIGHT=0}
    for key,value in pairs(fields)do values[prefix..key]=value end
    prefix=string.format('F22_RADAR_TACTICAL_%02d_',i)
    fields={VALID=1,SOURCE=i,AGE=0,AZ=math.atan2(i*2000,20000+i*2000),EL=0,RANGE=30000,
        MEASURED_RANGE=30000,QUALITY=1,POSITION_VALID=1,N=20000+i*2000,U=1000,E=i*2000,
        VN=100,VU=0,VE=0,MEASUREMENT_SOURCE=1,VELOCITY_VALID=1,ASSOCIATION_VALID=1,
        POSITION_SIGMA_M=10,VELOCITY_SIGMA_MPS=2}
    for key,value in pairs(fields)do values[prefix..key]=value end
    if i<=16 then
        local az=math.atan2(i*2000,20000+i*2000)
        rf[i]={source=100+i,age=0,az=-az,el=0,signal=1,power=.5,label='U',general=1,
            bearing_world={math.cos(az),0,math.sin(az)},bearing_origin={n=0,u=1000,e=0,time=100}}
    end
end
function step(i)
    local now=100+i*.05
    values.F22_DL_RX_SEQUENCE=i*2+2;values.F22_DL_RX_TIME=now
    values.F22_RADAR_TACTICAL_SEQUENCE=i*2+2;values.F22_RADAR_TACTICAL_TIME=now
    for j=1,__COUNT__ do
        local prefix=string.format('F22_DL_RX_%02d_',j)
        values[prefix..'TIME']=now;values[prefix..'RECEIVE_TIME']=now
    end
    for _,o in ipairs(rf)do o.bearing_origin.time=now end
    picture:update(now,rf,true)
end
'''


def workload(count, moving=False):
    setup = SETUP.replace('__COUNT__', str(count))
    if moving:
        setup += '''
local update=step
function step(i)
    for j=1,__COUNT__ do
        local n,e=20000+j*2000+i*5,j*2000+math.sin(i*.05+j)*100
        local az=math.atan2(e,n)
        local p=string.format('F22_RADAR_TACTICAL_%02d_',j)
        values[p..'N']=n;values[p..'E']=e;values[p..'AZ']=az
        values[p..'RANGE']=math.sqrt(n*n+e*e);values[p..'MEASURED_RANGE']=values[p..'RANGE']
        p=string.format('F22_DL_RX_%02d_',j)
        values[p..'N']=n;values[p..'E']=e
        if rf[j]then
            rf[j].az=-az;rf[j].bearing_world[1]=math.cos(az);rf[j].bearing_world[3]=math.sin(az)
        end
    end
    update(i)
end
'''.replace('__COUNT__', str(count))
    return setup


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--baseline', required=True)
    parser.add_argument('--candidate', default='7e55e1e', help='Historical Lua revision; current owner is native')
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    bench.MODULES = ('Tactical_Picture',)
    result = {'baseline': args.baseline, 'scope': 'Actual tactical-picture owner; Lua 5.1 ports; no DCS FPS timing',
              'cases': {}}
    for count, moving in ((0, False), (16, False), (64, False), (64, True)):
        case = {}
        for version, revision in [('before', args.baseline), ('after', args.candidate)]:
            setup = workload(count, moving)
            case[version] = bench.measure(setup, revision, 100)
            h = bench.host(revision);h.execute(setup)
            h.execute('step(1);writes=0;packet_writes=0;step(2)')
            case[version]['packet_writes_per_update'] = h.env.packet_writes
            case[version]['fused_contacts'] = len(h.env.picture.store.contacts)
        name = str(count) + ('_moving' if moving else '')
        result['cases'][name] = case
        print(name, case, flush=True)
    args.output.write_text(json.dumps(result, indent=2) + '\n')


if __name__ == '__main__':
    main()
