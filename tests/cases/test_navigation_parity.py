"""Actual navigation owners, independent geometry/time/data-loss requirements.

Host ports supply observations, never expected controller outputs. These cases
do not simulate DCS RF reception, GPS satellite physics or aircraft calibration.
"""
import math
import unittest

from host import Host
from navigation_ports import avionics_sensors, seed_physical


def module(name):
    h = Host()
    h.env.subject = h.load('Systems/' + name + '.lua')
    return h


def navigation_device():
    h = Host()
    h.state.time = 10
    avionics_sensors(h)
    seed_physical(h, clock=10)
    h.lua.execute("package.preload['terrain']=function()return {GetHeight=function()return 0 end,"
                  "convertMetersToLatLon=function(n,e)return n/100000,e/100000 end,"
                  "convertLatLonToMeters=function(lat,lon)return lat*100000,lon*100000 end}end")
    h.execute("function get_mission_route()return {{x=0,y=0,alt=1000},"
              "{x=10000,y=0,alt=1000},{x=10000,y=10000,alt=1000},"
              "{x=20000,y=10000,alt=1000}}end;"
              "function sample(k)return get_param_handle(k):get()end;"
              "function put(k,v)get_param_handle(k):set(v)end;"
              "gins=dofile(LockOn_Options.script_path..'Systems/Gins_References.lua').new(sample,put,get_base_data());"
              "gins:reset(true)")
    h.load('Systems/Navigation_System.lua')
    h.env.post_initialize()
    h.seed({'F22_GPS_AID': 1, 'F22_NAV_SOURCE': 0, 'F22_NAV_REFERENCE': 0, 'HUD_FPM_VALID': 1})
    h.update()
    return h


class NavigationParity(unittest.TestCase):
    def test_analytic_route_geometry_and_rotation(self):
        h = module('Nav_Computer')
        h.execute('c=subject.new({{x=0,y=0},{x=10000,y=0,alt=500}})')
        for heading in [0, math.pi/2, -math.pi, 5*math.pi]:
            h.env.heading = heading
            h.execute('s=subject.solution(c,{x=4000,y=300,alt=1000,heading=heading,gs=200})')
            s = h.env.s
            self.assertAlmostEqual(s.distance, math.hypot(6000, 300))
            self.assertAlmostEqual(s.cross, 300)
            self.assertAlmostEqual(s.along, 4000)
            self.assertAlmostEqual(s.course, 0)
            self.assertAlmostEqual(s.ttg, math.hypot(6000, 300)/200)
        # East/right of a northbound leg requires left correction on both
        # route guidance and the HUD flight-path arrow, including heading wrap.
        h.execute("guide=dofile(LockOn_Options.script_path..'Systems/Nav_Guidance.lua');"
                  "function get(k)return get_param_handle(k):get()end;"
                  "function put(k,v)get_param_handle(k):set(v)end;"
                  "rx={powered=function()return false end,ils=function()end,range=function()end}")
        h.seed({'F22_INS_READY':1,'F22_NAV_REFERENCE':0,'F22_NAV_SOURCE':0,
                'F22_NAV_OBS':0,'HUD_FPM_VALID':1,'MAIN_POWER':1,'F22_AP_HEADING':0})
        for east in (300,-300):
            h.env.east=east
            h.execute("own={x=4000,y=east,alt=1000,heading=0,track=0,gs=200};"
                      "s=subject.solution(c,own);guide(get,put,own,s,rx)")
            expected=-math.atan(east/5000)
            self.assertAlmostEqual(h.get('HUD_NAV_STEER_ERROR'),expected)
            self.assertAlmostEqual(h.get('F22_NAV_STEER_TRACK')%(2*math.pi),expected%(2*math.pi))

    def test_auto_sequences_once_per_original_observation(self):
        h = module('Nav_Computer')
        h.execute('c=subject.new({{x=0,y=0},{x=10000,y=0},{x=10000,y=0},{x=20000,y=0}});'
                  'c.automatic=true;own={x=10000,y=0,alt=1000,heading=0,gs=200,stamp=10,generation=1};'
                  'subject.solution(c,own)')
        self.assertEqual(h.env.c.selected, 2)
        for _ in range(10):
            h.execute('subject.solution(c,own)')
        self.assertEqual(h.env.c.selected, 2)
        h.execute('own.stamp=10.1;subject.solution(c,own)')
        self.assertEqual(h.env.c.selected, 3)
        self.assertEqual(h.env.c.sequence_count, 2)

    def test_auto_requires_clock_generation_speed_and_selected_source(self):
        for patch in ['own.stamp=nil', 'own.generation=nil', 'own.gs=0', 'own.stamp=0/0']:
            h = module('Nav_Computer')
            h.execute('c=subject.new({{x=0,y=0},{x=10000,y=0},{x=20000,y=0}});c.automatic=true;'
                      'own={x=10000,y=0,alt=1000,heading=0,gs=200,stamp=10,generation=1};' + patch + ';'
                      'assert(subject.solution(c,own));assert(c.selected==1)')
        h = module('Nav_Computer')
        h.execute('c=subject.new({{x=0,y=0},{x=10000,y=0},{x=20000,y=0}});c.automatic=true;'
                  'own={x=10000,y=0,alt=1000,heading=0,gs=200,stamp=10,generation=2};'
                  'subject.solution(c,own,false);assert(c.selected==1);'
                  'own.stamp=11;own.generation=1;subject.solution(c,own);assert(c.selected==1);'
                  'own.generation=2;own.stamp=9;subject.solution(c,own);assert(c.selected==1);'
                  'own.stamp=12;subject.solution(c,own);assert(c.selected==2)')

    def test_invalid_route_commands_never_corrupt_selection_or_geometry(self):
        h = module('Nav_Computer')
        h.execute('c=subject.new({{x=0,y=0},{x=10000,y=0}})')
        for bad in [float('nan'), float('inf'), '1', .5]:
            h.env.bad = bad
            h.execute('assert(not c:step(bad));assert(not c:scale(bad));assert(not c:select_id(bad));'
                      'assert(c.selected==1 and c.range_index==4)')
        for north in [float('nan'), 1e200, 10000001]:
            h.env.north = north
            h.execute('assert(not c:edit(2,north,0,100));assert(not c:direct({x=north,y=0}));'
                      'assert(c.route[1].x==10000 and c.direct_origin==nil)')
        h.execute('assert(not c:edit(257,0,0,100));assert(not subject.solution(c,{x=1e200,y=0,alt=0,heading=0}))')

    def test_edit_undo_is_atomic_and_retires_designation(self):
        h = module('Nav_Computer')
        h.execute('c=subject.new({{x=0,y=0},{x=10000,y=0,alt=100}});'
                  'assert(c:edit(2,20000,3000,200));c.designation={id=2};'
                  'assert(not c:edit(4,1,1,1));assert(c:undo_edit());'
                  'assert(c.route[1].x==10000 and c.route[1].alt==100);assert(c.designation==nil);'
                  'assert(not c:undo_edit());assert(c:edit(3,30000,0,500));assert(#c.route==2);'
                  'assert(c:undo_edit());assert(#c.route==1)')

    def test_route_capacity_does_not_grow_and_missing_terrain_does_not_become_zero(self):
        h = module('Nav_Computer')
        h.execute('raw={};for i=1,300 do raw[i]={x=i,y=0,alt=200,alt_type="RADIO"}end;'
                  'c=subject.new(raw,function()error("terrain missing")end);'
                  'assert(#c.route==255);assert(c.route[1].msl==nil);'
                  'assert(not c:edit(257,0,0,0));assert(c:edit(256,0,0,0))')

    def test_coordinate_entry_boundaries_and_atomic_invalid_input(self):
        h = module('Nav_Entry')
        h.execute('e=subject.new(2,0,0,0,false);e:choose(2);'
                  'for _,d in ipairs({9,0,0,0,0,0,0})do assert(e:digit(d))end;assert(e:accept());'
                  'e:choose(3);for _,d in ipairs({1,8,0,0,0,0,0,0})do e:digit(d)end;'
                  'assert(e:ready());assert(e.lat==90 and e.lon==180);e:hemisphere();assert(e.lon==-180);'
                  'e:choose(2);for _,d in ipairs({9,0,0,0,0,0,1})do e:digit(d)end;'
                  'assert(not e:accept());assert(e.lat==90)')
        for bad in [float('nan'), 10, -1, .5, '1']:
            h.env.bad = bad
            h.execute('e:choose(2);assert(not e:digit(bad));assert(e.buffer=="");'
                      'assert(not e:choose(bad));assert(e.field==2)')
        h.execute('assert(not subject.new(2,1000,0,0,true):ready());'
                  'assert(not subject.new(2,0,0,0,0):ready());assert(not subject.new(nil,nil,nil,nil,false):ready())')

    def test_ins_coasts_from_own_velocity_and_slews_returning_aid(self):
        h = module('INS_Model')
        h.execute('i=subject.new();s={generation=1,now=0,powered=true,aligned=true,aided=true,'
                  'n=0,e=0,alt=1000,velocity_valid=true,vn=100,ve=20,vu=2};i:update(s);'
                  's.aided=false;for k=1,10 do s.now=k;i:update(s)end;'
                  'assert(i.n==1000 and i.e==200 and i.alt==1020);'
                  's.aided=true;s.now=11;s.n=2100;s.e=220;s.alt=1022;i:update(s)')
        self.assertAlmostEqual(h.env.i.n, 1150)
        self.assertAlmostEqual(h.env.i.e, 220)
        self.assertTrue(h.env.i.correcting)
        self.assertAlmostEqual(h.env.i.error, 950)

    def test_ins_generation_loss_and_bad_velocity_cannot_replay_previous_position(self):
        for change in ['s.generation=2', 's.powered=0', 's.aligned=0', 's.vn=1e200',
                       's.velocity_valid=0', 's.now=4', 's.now=-1', 's.now=0/0']:
            h = module('INS_Model')
            h.execute('i=subject.new();s={generation=1,now=1,powered=true,aligned=true,aided=true,'
                      'n=0,e=0,alt=1000,velocity_valid=true,vn=100,ve=0,vu=0};i:update(s);'
                      's.aided=false;s.now=2;' + change + ';i:update(s);assert(not i.valid)')
        h = module('INS_Model')
        h.execute('i=subject.new();s={generation=2,now=1,powered=true,aligned=true,aided=true,n=0,e=0,alt=0};'
                  'i:update(s);s.generation=1;s.now=2;s.n=100;i:update(s);assert(not i.valid);'
                  's.generation=2;i:update(s);assert(i.valid and i.n==100)')

    def test_velocity_snapshot_survives_adc_loss_but_rejects_stale_torn_and_nonfinite(self):
        h = module('Navigation_Kinematics')
        h.state.time = 10
        seed_physical(h, clock=10)
        h.execute('k=subject.new(function(n)return get_param_handle(n):get()end);k:update();assert(k.valid)')
        h.seed({'EFM_HUD_VALID': 0, 'EFM_AIRDATA_VALID': 0})
        h.execute('k:update();assert(k.valid and k.gs==100)')
        h.seed({'EFM_HUD_VE': float('nan')})
        h.execute('k:update();assert(not k.valid and k.track==nil)')
        h.seed({'EFM_HUD_VE': 0})
        h.state.time = 10.3
        h.execute('k:update();assert(not k.valid)')
        seed_physical(h, clock=10.3)
        h.execute('k:update();assert(k.valid);local original=k.physical.get;local once=true;'
                  'k.physical.get=function(n)local v=original(n);if n=="EFM_HUD_VN" and once then '
                  'once=false;get_param_handle("EFM_PHYSICAL_STAMP"):set(10.4)end;return v end;'
                  'k:update();assert(not k.valid)')

    def test_actual_device_rejects_malformed_commands_and_reload_cancels_pending_target(self):
        h = navigation_device()
        h.env.SetCommand(10841, 1)
        self.assertEqual(h.get('F22_NAV_TARGET_REQUEST_VALID'), 1)
        for command, value in [(10836, float('nan')), (10836, None), ('10836', 1), (float('inf'), 1)]:
            h.env.SetCommand(command, value)
            self.assertEqual(h.get('F22_NAV_TARGET_REQUEST_VALID'), 1)
        h.env.SetCommand(10836, 1)
        self.assertEqual(h.get('F22_NAV_TARGET_REQUEST_VALID'), 0)
        self.assertEqual(h.get('F22_NAV_DESIGNATE_STATUS'), 0)

    def test_actual_device_routes_and_coasts_with_adc_failed_but_current_kinematics(self):
        h = navigation_device()
        self.assertEqual(h.get('F22_NAV_OWN_VALID'), 1)
        self.assertEqual(h.get('F22_NAV_STEER_VALID'), 1)
        h.state.time = 10.1
        seed_physical(h, clock=10.1)
        h.seed({'F22_GPS_AID': 0, 'EFM_HUD_VALID': 0, 'EFM_AIRDATA_VALID': 0})
        h.execute('gins:update()')
        h.update()
        self.assertEqual(h.get('F22_NAV_OWN_VALID'), 1)
        self.assertAlmostEqual(h.get('F22_NAV_OWN_N'), 10)
        self.assertEqual(h.get('F22_INS_COASTING'), 1)
        h.seed({'EFM_HUD_VN': float('nan')})
        h.update()
        self.assertEqual(h.get('F22_NAV_OWN_VALID'), 0)
        self.assertEqual(h.get('F22_NAV_STEER_VALID'), 0)
        self.assertEqual(h.get('HUD_NAV_STEER_VALID'), 0)

    def test_actual_guidance_never_formats_invalid_selected_heading_or_uses_raw_velocity(self):
        h = navigation_device()
        h.seed({'F22_AP_HEADING': float('nan'), 'EFM_HUD_VE': float('nan')})
        h.update()
        self.assertEqual(h.get('HUD_HDG_BUG_VALID'), 0)
        self.assertEqual(h.get('HUD_NAV_STEER_VALID'), 0)
        self.assertTrue(math.isfinite(h.get('HUD_HDG_BUG_DEG')))
        self.assertTrue(math.isfinite(h.get('HUD_NAV_STEER_ERROR')))
        self.assertEqual(h.get('F22_NAV_GUIDANCE_VALID'), 1)

    def test_tacan_heading_guidance_survives_independent_inertial_position_failure(self):
        h = navigation_device()
        h.seed({'F22_GINS_1_POSITION_FAILURE': 1, 'F22_NAV_SOURCE': 1,
                'F22_TCN_CHANNEL': 55, 'F22_TCN_BAND': 0, 'F22_TCN_MODE': 2, 'F22_ILS_FREQ_KHZ': 110300,
                'F22_RADIONAV_SEQUENCE': 2, 'F22_RADIONAV_SCHEMA': 1, 'F22_RADIONAV_VALID': 1,
                'F22_RADIONAV_GENERATION': 3, 'F22_RADIONAV_CLOCK_KIND': 2, 'F22_RADIONAV_STAMP': 10,
                'F22_RADIONAV_TCN_CHANNEL': 55, 'F22_RADIONAV_TCN_BAND': 0, 'F22_RADIONAV_TCN_MODE': 2,
                'F22_RADIONAV_ILS_FREQ_KHZ': 110300, 'F22_TCN_POWER': 1, 'F22_ILS_POWER': 1,
                'F22_TCN_BRG_VALID': 1, 'F22_TCN_RANGE_VALID': 1, 'F22_TCN_BRG_MAG': math.pi/2,
                'F22_TCN_RANGE_M': 18520, 'F22_MAG_SCHEMA': 1, 'F22_MAG_SEQUENCE': 2,
                'F22_MAG_VALID': 1, 'F22_MAG_CLOCK_KIND': 2, 'F22_MAG_GENERATION': 3,
                'F22_MAG_STAMP': 10, 'F22_MAG_DECL': 0})
        h.execute('gins:update()')
        h.update()
        self.assertEqual(h.get('F22_INS_READY'), 0)
        self.assertEqual(h.get('F22_NAV_OWN_VALID'), 0)
        self.assertEqual(h.get('F22_NAV_STEER_VALID'), 1)
        self.assertAlmostEqual(h.get('F22_NAV_STEER_TRACK'), math.pi/2)
        h.seed({'F22_TCN_BRG_VALID': 0})
        h.update()
        self.assertEqual(h.get('F22_NAV_STEER_VALID'), 0)

    def test_manual_utc_rollover_and_clock_rewind_retire_absolute_arrival(self):
        h = module('Nav_Marks_Time')
        h.execute('t=subject.new();assert(t:set_clock(235959,10));assert(t:set_day(1,10));'
                  'assert(t:set_arrival(100,10));assert(t:utc(11)==86400);'
                  'speed=t:required_speed(6000,11);assert(speed==100);'
                  'assert(t:utc(20));assert(t:utc(19)==nil);assert(t.arrival==nil);'
                  'assert(t:utc(21)==nil);assert(t:set_clock(0,21));assert(t:utc(22)==1)')


if __name__ == '__main__':
    unittest.main()
