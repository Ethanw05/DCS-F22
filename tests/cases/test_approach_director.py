"""Pilot cues: intercept direction, independent axes, reacquisition and loss."""
import unittest
from host import Host


class ApproachDirector(unittest.TestCase):
    def test_intercept_capture_and_failures(self):
        h=Host()
        h.execute('''
        local d=dofile(LockOn_Options.script_path..'Systems/Approach_Director.lua').new()
        local s={enabled=true,powered=true,attitude_valid=true,now=10,generation=1,
          frequency=109100,course=0,track=0,roll=0,gs=90,vu=-90*math.tan(math.rad(3)),
          loc=0,glide=0,slope=3}
        local r=d:update(s)
        assert(r.lateral and r.vertical and math.abs(r.x)<1e-9 and math.abs(r.y)<1e-9)
        s.loc=.2;r=d:update(s);assert(r.x>0,'fly right toward right-hand localizer')
        s.loc=-.2;r=d:update(s);assert(r.x<0)
        s.loc=0;s.glide=.2;r=d:update(s);assert(r.y>0,'below beam: reduce descent')
        s.glide=-.2;r=d:update(s);assert(r.y<0,'captured above beam: increase descent')
        s.glide=nil;r=d:update(s);assert(r.lateral and not r.vertical and r.status=='LOC ONLY')
        s.glide=-.2;r=d:update(s);assert(not r.vertical,'no diving capture after signal loss')
        s.glide=.1;r=d:update(s);assert(r.vertical)
        s.loc=nil;r=d:update(s);assert(not r.lateral and not r.vertical)
        s.loc=0;s.glide=-.2;r=d:update(s);assert(r.lateral and not r.vertical)
        s.glide=0;assert(d:update(s).vertical)
        s.frequency=110300;s.glide=-.2;assert(not d:update(s).vertical,'retune retained capture')
        s.glide=0;assert(d:update(s).vertical)
        s.generation=2;s.glide=-.2;assert(not d:update(s).vertical,'restart retained capture')
        s.glide=0;assert(d:update(s).vertical)
        s.now=9;s.glide=-.2;assert(not d:update(s).vertical,'clock rewind retained capture')
        s.track=math.pi;assert(not d:update(s).lateral,'backcourse guidance must not appear')
        s.track=0;s.attitude_valid=false;assert(not d:update(s).lateral)
        s.attitude_valid=true;s.powered=false;assert(not d:update(s).lateral)
        s.powered=true;s.course=0/0;assert(not d:update(s).lateral)
        s.course=0;s.gs=0;assert(not d:update(s).lateral)
        ''')

    def test_tacan_and_waypoint_are_not_reported_as_ils_or_visual(self):
        h=Host()
        h.execute('''
        local r=dofile(LockOn_Options.script_path..'Systems/Recovery_Context.lua')
        local function get(k)return get_param_handle(k):get()end
        local function put(k,v)get_param_handle(k):set(v)end
        local s={powered=true,valid=true,ground=false,gear_down=true,vu=-4,cas=80}
        put('F22_NAV_SOURCE',1);put('F22_NAV_TCN_BRG_AVAILABLE',1);put('F22_NAV_TCN_RANGE_AVAILABLE',1)
        assert(r.update(s,get,put) and get('F22_RECOVERY_STATE_TEXT')=='TACAN APPROACH')
        put('F22_NAV_TCN_BRG_AVAILABLE',0)
        assert(r.update(s,get,put) and get('F22_RECOVERY_STATE_TEXT')=='DME ONLY / NO COURSE')
        put('F22_NAV_SOURCE',0);r.update(s,get,put)
        assert(get('F22_RECOVERY_STATE_TEXT')=='WAYPOINT / VISUAL FINAL')
        put('F22_NAV_SOURCE',2);r.update(s,get,put)
        assert(get('F22_RECOVERY_STATE_TEXT')=='ILS NO LOCALIZER')
        s.vu=4;assert(not r.update(s,get,put) and get('F22_RECOVERY_STATE_TEXT')=='GO AROUND')
        ''')

    def test_controls_and_independent_dme(self):
        from test_received_navigation import receiver
        from navigation_ports import avionics_sensors
        h=receiver();avionics_sensors(h)
        h.load('Systems/Flight_Guidance.lua');h.env.post_initialize()
        h.seed({'MAIN_POWER':1,'F22_NAV_REFERENCE':0})
        for c,v,k in [(11037,0,'F22_APPROACH_FD'),(11038,2,'F22_NAV_IDENT_MONITOR'),
                      (11039,3.5,'F22_APPROACH_SLOPE_DEG'),(10949,220,'F22_NAV_COURSE')]:
            h.env.SetCommand(c,v);self.assertEqual(h.get(k),v)
        self.assertEqual(h.get('F22_NAV_COURSE_SET'),1)
        h.env.SetCommand(11038,3);self.assertEqual(h.get('F22_NAV_IDENT_MONITOR'),2)
        h.env.SetCommand(11039,9);self.assertEqual(h.get('F22_APPROACH_SLOPE_DEG'),3.5)
        h=receiver()
        h.seed({'F22_TCN_RANGE_M':18520,'F22_TCN_CHANNEL':12,'F22_RADIONAV_TCN_CHANNEL':12,
                'F22_NAV_SOURCE':2,'F22_NAV_REFERENCE':1})
        h.execute('''received:update();draw_guidance(read_radio,put_radio,
          {heading=0,track=0,gs=90},nil,received)''')
        self.assertEqual(h.get('F22_NAV_DIST_TEXT'),'TCN DME 10.0NM')
        self.assertEqual(h.get('HUD_WP_INFO'),'ILS / TCN DME 10.0NM')
        h.seed({'F22_TCN_RANGE_VALID':0})
        h.execute('''received:update();draw_guidance(read_radio,put_radio,
          {heading=0,track=0,gs=90},nil,received)''')
        self.assertEqual(h.get('F22_NAV_DIST_TEXT'),'TCN DME --')
        self.assertEqual(h.get('HUD_ILS_LOC_VALID'),1)
