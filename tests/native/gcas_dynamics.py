"""Actual warning Lua -> terrain packet -> aircraft DLL -> rigid-body host port.

Offline acceptance with explicit fixed inertia, constant sea-level atmosphere,
flat terrain, no wind and no ground-contact response. Quaternion rigid-body
integration is this test's host; it does not qualify DCS or production aircraft.
Run with --build and --output pointing to an explicit external candidate build.
"""
import argparse
import ctypes as C
import hashlib
import json
import math
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'tests'))
from host import Host

D = C.c_double
P = C.POINTER(D)
BUILD = None

def bind(module, name, args=(), result=None):
    function = getattr(module, name)
    function.argtypes = args
    function.restype = result
    return function


class Port:
    def __init__(self):
        self.cockpit = C.CDLL(str(BUILD / 'flight/Release/CockpitBase.dll'))
        self.world_module = C.CDLL(str(BUILD / 'flight/Release/World.dll'))
        self.efm = C.CDLL(str(BUILD / 'artifacts/Release/f22.dll'))
        self.put = bind(self.cockpit, 'flight_set_number', [C.c_char_p, D])
        self.get = bind(self.cockpit, 'flight_get_number', [C.c_char_p], D)
        self.clear = bind(self.cockpit, 'flight_clear')
        self.clock = bind(self.world_module, 'flight_set_model_time', [D])
        self.release = bind(self.efm, 'ed_fm_release')
        self.start = bind(self.efm, 'ed_fm_hot_start_in_air')
        self.configure = bind(self.efm, 'ed_fm_configure', [C.c_char_p])
        self.fuel = bind(self.efm, 'ed_fm_set_internal_fuel', [D])
        self.mass = bind(self.efm, 'ed_fm_set_current_mass_state', [D]*7)
        self.atmosphere = bind(self.efm, 'ed_fm_set_atmosphere', [D]*8)
        self.surface = bind(self.efm, 'ed_fm_set_surface', [D, D, C.c_uint, D, D, D])
        self.world = bind(self.efm, 'ed_fm_set_current_state', [D]*19)
        self.body = bind(self.efm, 'ed_fm_set_current_state_body_axis', [D]*20)
        self.command = bind(self.efm, 'ed_fm_set_command', [C.c_int, C.c_float])
        self.simulate = bind(self.efm, 'ed_fm_simulate', [D])
        self.force = bind(self.efm, 'ed_fm_add_local_force', [P]*6)
        self.moment = bind(self.efm, 'ed_fm_add_local_moment', [P]*3)

    def spawn(self, mass, inertia):
        self.release()
        self.clear()
        self.clock(10000)
        self.fuel(5000)
        self.start()
        self.configure(b'.')
        for key, value in {'F22_AIRDATA_HEALTH_REQUEST': 0,
                           'F22_AIRDATA_CAS_BIAS_MPS': 0,
                           'F22_CANOPY_PROVIDER_VALID': 1,
                           'F22_CANOPY_POSITION': 0, 'F22_CANOPY_LOCKED': 1}.items():
            self.put(key.encode(), value)
        self.mass(mass, 0, 0, 0, 100000, 150000, inertia)
        self.surface(0, 0, 1, 0, 1, 0)


def product(a, b):
    w,x,y,z=a; v,i,j,k=b
    return (w*v-x*i-y*j-z*k,w*i+x*v+y*k-z*j,w*j-x*k+y*v+z*i,w*k+x*j-y*i+z*v)


def rotate(q, v):
    return product(product(q,(0,*v)),(q[0],-q[1],-q[2],-q[3]))[1:]


def inverse(q, v):
    return rotate((q[0],-q[1],-q[2],-q[3]),v)


def attitude(q):
    forward=rotate(q,(1,0,0)); up=rotate(q,(0,1,0)); right=rotate(q,(0,0,1))
    return (math.atan2(-forward[2],forward[0]),
            math.asin(max(-1,min(1,forward[1]))),math.atan2(-right[1],up[1]))


def warning(port, state):
    host=Host()
    host.env.native_get=lambda name:port.get(name.encode())
    host.env.native_set=lambda name,value:port.put(name.encode(),value)
    host.env.native_dispatch=lambda command,value:port.command(command,value)
    host.execute("""
        function get_param_handle(name)
            if native_get(name)~=native_get(name) then native_set(name,0) end
            return {get=function() return native_get(name) end,
                set=function(_,value) if type(value)=='number' then native_set(name,value) end end}
        end
        function dispatch_action(_,command,value) native_dispatch(command,value) end
        local real_require=require
        function require(name)
            if name=='terrain' then return {GetHeight=function()return terrain_height() end,
                isVisible=function(_,u1,_,_,u2,_)return math.min(u1,u2)>0 end} end
            return real_require(name)
        end
    """)
    host.state.sensors.getSelfCoordinates=lambda:tuple(state['position'])
    host.state.sensors.getRoll=lambda:attitude(state['q'])[2]
    host.state.sensors.getHeading=lambda:attitude(state['q'])[0]
    host.state.sensors.getVerticalAcceleration=lambda:state['proper_g']
    host.env.terrain_height=lambda:float('nan') if state.get('terrain_invalid') else 0
    host.load('Systems/Pilot_Warning_System.lua')
    host.env.post_initialize()
    return host


def run(port,speed,bank,descent=-20,dt=.01,failure=None,ay_kind='net'):
    mass=25000; inertia=(100000,150000,200000)
    port.spawn(mass,inertia[2])
    pitch=math.radians(descent); roll=math.radians(bank)
    q=product((math.cos(pitch/2),0,0,math.sin(pitch/2)),
              (math.cos(roll/2),math.sin(roll/2),0,0))
    state=dict(position=[0,1000,0],velocity=[speed*math.cos(pitch),speed*math.sin(pitch),0],
               accel=[0,0,0],omega=[0,0,0],omega_dot=[0,0,0],q=q,proper_g=1.)
    host=warning(port,state)
    trace=[]; modes=set(); lowest=1000.; selected=False
    for i in range(round(16/dt)):
        now=(i+1)*dt; host.state.time=10000+now
        yaw,pitch,roll=attitude(state['q'])
        bv=inverse(state['q'],state['velocity']); ba=inverse(state['q'],state['accel'])
        if ay_kind=='proper': ba=tuple(a+b for a,b in zip(ba,inverse(state['q'],(0,9.80665,0))))
        alpha=math.atan2(-bv[1],bv[0]); beta=math.atan2(bv[2],math.hypot(bv[0],bv[1]))
        port.clock(10000+now)
        port.atmosphere(state['position'][1],288.15,340.294,1.225,101325,0,0,0)
        port.world(*state['accel'],*state['velocity'],*state['position'],
                   *rotate(state['q'],state['omega_dot']),*rotate(state['q'],state['omega']),
                   state['q'][1],state['q'][2],state['q'][3],state['q'][0])
        port.body(*ba,*bv,0,0,0,*state['omega_dot'],*state['omega'],yaw,pitch,roll,alpha,beta)
        if failure=='override' and now>=5: port.command(11611 if now<5.1 else 11612,1)
        if failure=='pilot_pitch' and now>=5: port.command(2001,.3 if now<5.1 else 0)
        if failure=='pilot_yaw' and now>=5: port.command(2003,.3 if now<5.1 else 0)
        if failure=='manual_trim' and now>=5: port.command(93 if now<5.1 else 215,1)
        if failure=='gear' and now>=5: port.command(431,1)
        if failure=='terrain' and now>=5: state['terrain_invalid']=True
        if failure=='competing_ap' and now>=.15:
            port.command(11601,1);port.command(11602,1)
        if failure=='power' and now>=5:
            port.put(b'F22_POWER_REQUEST_SEQUENCE',1)
            port.put(b'F22_POWER_REQUEST_VALID',1)
            port.put(b'F22_BATTERY_REQUEST',0)
            port.put(b'F22_L_GEN_REQUEST',1 if now>=6 else 0)
            port.put(b'F22_R_GEN_REQUEST',1 if now>=6 else 0)
        port.simulate(dt)
        if i==0: port.command(10850,.02)  # Resolve actual World clock adapter once.
        if i%max(1,round(.05/dt))==0 and not(failure=='stale' and now>=5):
            host.update()
        if not selected and port.get(b'F22_GCAS_TERRAIN_VALID')==1:
            host.env.SetCommand(11760,1);host.env.SetCommand(11760,0);selected=True
        force=[D()for _ in range(6)]; moment=[D()for _ in range(3)]
        port.force(*[C.byref(v)for v in force]);port.moment(*[C.byref(v)for v in moment])
        body_force=[force[j].value for j in range(3)]
        world_force=rotate(state['q'],body_force)
        state['accel']=[world_force[0]/mass,world_force[1]/mass-9.80665,world_force[2]/mass]
        w=state['omega']; iw=[w[j]*inertia[j] for j in range(3)]
        cross=[w[1]*iw[2]-w[2]*iw[1],w[2]*iw[0]-w[0]*iw[2],w[0]*iw[1]-w[1]*iw[0]]
        state['omega_dot']=[(moment[j].value-cross[j])/inertia[j]for j in range(3)]
        state['proper_g']=body_force[1]/mass/9.80665
        state['velocity']=[state['velocity'][j]+state['accel'][j]*dt for j in range(3)]
        state['position']=[state['position'][j]+state['velocity'][j]*dt for j in range(3)]
        state['omega']=[w[j]+state['omega_dot'][j]*dt for j in range(3)]
        dq=product(state['q'],(0,*state['omega']))
        q=[state['q'][j]+dq[j]*dt/2 for j in range(4)]
        norm=math.sqrt(sum(x*x for x in q));state['q']=[x/norm for x in q]
        mode=port.get(b'EFM_GCAS_STATE');modes.add(mode)
        if mode in (3,4) and port.get(b'EFM_FCS_VALID')==1:
            assert port.get(b'F22_AP_ACTIVE')==0 and port.get(b'F22_AP_AT')==0, 'Competing autopilot authority'
            assert port.get(b'EFM_TRIM_AUTO_ACTIVE')==0, 'Competing automatic trim integrator'
        lowest=min(lowest,state['position'][1])
        if i%max(1,round(.1/dt))==0:
            trace.append(dict(time=now,altitude=state['position'][1],bank=math.degrees(roll),
                              pitch=math.degrees(pitch),alpha=math.degrees(alpha),
                              mode=mode,packet=port.get(b'F22_GCAS_TERRAIN_VALID'),
                              impact=port.get(b'F22_GCAS_TERRAIN_IMPACT_SECONDS'),
                              cas=port.get(b'EFM_AIRDATA_CAS_MPS'),proper_g=state['proper_g']))
        if state['position'][1]<0: break
    return dict(speed=speed,bank=bank,dt=dt,failure=failure,ay_kind=ay_kind,modes=sorted(modes),
                minimum=lowest,final_altitude=state['position'][1],trace=trace)



def main():
    global BUILD
    parser = argparse.ArgumentParser()
    parser.add_argument('--build', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    BUILD = args.build.resolve()
    assert BUILD != REPO and args.output.parent.is_dir()
    port = Port()
    results = [run(port, speed, bank) for speed in (120, 200, 350) for bank in (-60, 0, 60)]
    for result in results:
        assert result['minimum'] > 15.24, 'Nominal recovery struck protected flat terrain'
        assert 4 in result['modes'] and 5 in result['modes'], 'Recovery lacked pull or handoff'
        if result['bank']: assert 3 in result['modes'], 'Banked recovery lacked roll phase'
        released = False
        for sample in result['trace']:
            if sample['mode'] == 5: released = True
            if released: assert sample['mode'] == 5, 'Completed recovery replayed'
    for failure in ('override', 'pilot_pitch', 'pilot_yaw', 'manual_trim',
                    'stale', 'terrain', 'power', 'competing_ap'):
        result = run(port, 200, 60, failure=failure)
        results.append(result)
        if failure != 'competing_ap':
            assert any(row['mode'] in (3, 4) and row['time'] < 5 for row in result['trace'])
            assert all(row['mode'] == 5 for row in result['trace'] if row['time'] >= 5.4), failure
        else:
            assert result['minimum'] > 15.24 and 4 in result['modes']
    reference = next(r for r in results if r['speed']==200 and r['bank']==60 and r['failure'] is None)
    for dt, ay in ((.005, 'net'), (.01, 'proper')):
        result=run(port,200,60,dt=dt,ay_kind=ay);results.append(result)
        assert abs(result['minimum']-reference['minimum'])<1.0, 'Refinement or AY hypothesis changed recovery'
    port.release()
    output = dict(aircraft_sha256=hashlib.sha256((BUILD/'artifacts/Release/f22.dll').read_bytes()).hexdigest(),
                  limitation='Explicit six-DOF host ports; not DCS acceptance', results=results)
    args.output.write_text(json.dumps(output, indent=2))
    print(f'PASS: {len(results)} actual Lua/DLL recovery scenarios, ownership, stale/terrain/power/override and refinement')
    print('DLL SHA256:', output['aircraft_sha256'])


if __name__ == '__main__':
    main()
