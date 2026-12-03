"""Route identity, approach sequencing, and timer behavior across pilot actions."""
import unittest
import math
from host import Host


class Planning(unittest.TestCase):
    def setUp(self):
        self.h=Host()
        self.h.execute('''
        N=dofile(LockOn_Options.script_path..'Systems/Nav_Computer.lua')
        P=dofile(LockOn_Options.script_path..'Systems/Flight_Plans.lua')
        A=dofile(LockOn_Options.script_path..'Systems/Approach_Plan.lua')
        p=N.new({{x=0,y=0},{x=1000,y=0,alt=1500},{x=3000,y=0,alt=1000},
            {x=6000,y=0,alt=500},{x=9000,y=0,alt=1200}},function()return 50 end)
        ''')

    def test_edit_order_identity_and_independent_banks(self):
        self.h.execute('''
        local b=P.new(p);b:cycle();assert(b:copy());assert(b:activate())
        local r=b.banks[2];assert(r~=p and r.route[1]~=p.route[1])
        assert(r:move(3));assert(r.route[3].id==2 and p.route[1].id==2)
        assert(r:insert());assert(r.route[4].id==6)
        assert(r:constraint(8000));assert(r.route[4].elevation==50)
        assert(math.abs(r.route[4].msl-2438.4)<.01)
        assert(r:undo_edit());assert(r.route[4].alt==1500)
        assert(r:remove());assert(r:undo_edit());assert(#r.route==5)
        assert(not r:move(0) and not r:move(99) and not r:constraint(0/0))
        assert(p.route[1].msl==1500 and #p.route==4)
        ''')

    def test_map_requires_explicit_missed_and_early_request_keeps_map(self):
        self.h.execute('''
        local a=A.new()
        assert(a:configure('iaf',2,p));assert(a:configure('faf',3,p));assert(a:configure('map',4,p))
        assert(a:activate(p));p.automatic=true
        assert(a:go_missed());a:update(p,{distance=1});assert(p.selected==1)
        p:select_id(4);assert(a:sequencing(p)==false)
        a:update(p,{distance=1000,along=2000,length=3000,cross=0});assert(p.selected==3)
        a:update(p,{distance=50,along=2950,length=3000,cross=0})
        assert(p.selected==3 and not a.missed,'must not turn before MAP')
        a:update(p,{distance=1,along=3001,length=3000,cross=0});assert(p.selected==4 and a.missed)
        a:cancel();assert(a:activate(p));p:select_id(4)
        a:update(p,{distance=1,along=3001,length=3000,cross=0});assert(p.selected==3 and a.suspended and not a.missed)
        assert(a:go_missed());a:update(p,{distance=2000,along=4500,length=3000,cross=1000});assert(p.selected==4)
        ''')

    def test_procedure_rejects_bad_order_missing_missed_and_altitude(self):
        self.h.execute('''
        local a=A.new();a.iaf,a.faf,a.map=3,2,4;assert(not a:activate(p))
        a.iaf,a.faf,a.map=2,3,5;assert(not a:activate(p))
        a.map=4;p.route[2].msl=nil;assert(not a:activate(p))
        ''')

    def test_timer_pause_expiry_reset_and_clock_rewind(self):
        self.h.execute('''
        local t=dofile(LockOn_Options.script_path..'Systems/Navigation_Timer.lua').new()
        assert(t:set(60,0));t:toggle(0);t:update(30);t:toggle(40);t:update(80)
        assert(t.elapsed==40 and not t.running)
        t:toggle(80);t:update(110);assert(t.elapsed==70)
        local out={};t:publish(function(k,v)out[k]=v end,110)
        assert(out.F22_NAV_TIMER_EXPIRED==1 and out.F22_NAV_TIMER_TEXT:find('+00:00:10',1,true))
        t:update(1);assert(not t.running)
        t:reset(2);assert(t.elapsed==0 and t.duration==60)
        assert(not t:set(0/0,2))
        ''')

    def test_map_orientation_does_not_change_navigation_geometry(self):
        self.h.execute('''
        local own={x=0,y=0,alt=1000,heading=math.pi/2,track=math.pi/4,stamp=1,generation=1,gs=100}
        local s=N.solution(p,own,false);local bearing=s.bearing;local x=s.points[1].x
        own.map_heading=0;s=N.solution(p,own,false)
        assert(math.abs(s.bearing-bearing)<1e-9 and math.abs(s.points[1].x)<1e-9)
        assert(math.abs(x)>0 and s.points[1].y>0)
        ''')

    def test_inactive_plan_edits_do_not_redirect_active_guidance(self):
        from test_navigation_parity import navigation_device
        h=navigation_device()
        original=h.get('HUD_WP_INDEX')
        for command,value in [(12001,1),(12002,1),(12009,3),(12006,1),(12007,7000)]:
            h.env.SetCommand(command,value);h.update()
        self.assertEqual(h.get('HUD_WP_INDEX'),original)
        self.assertEqual(h.get('F22_PLAN_FIX_ID'),3)
        self.assertEqual(h.get('F22_PLAN_FIX_INDEX'),1)
        h.env.SetCommand(12003,1);h.update()
        self.assertEqual(h.get('HUD_WP_INDEX'),3)
        self.assertEqual(h.get('F22_PLAN_ACTIVE'),2)

    def test_dme_arc_direction_and_loss_of_received_data(self):
        self.h.execute('''
        local m=dofile(LockOn_Options.script_path..'Systems/Nav_Maneuver.lua').new()
        m:arc()
        local own={stamp=1,gs=100,track=math.pi,position_valid=true,x=0,y=18520}
        local r=m:update(own,1,3*math.pi/2,18520)
        assert(r.valid and math.abs(N.wrap(r.track-math.pi))<1e-8)
        r=m:update(own,1,3*math.pi/2,20000);assert(N.wrap(r.track-math.pi)>0)
        r=m:update(own,1,nil,18520);assert(not r.valid)
        r=m:update(own,0,3*math.pi/2,18520);assert(not r.valid)
        m:cancel();m:configure('right',1);m:arc()
        r=m:update(own,1,3*math.pi/2,20000);assert(r.valid and N.wrap(r.track)<0)
        ''')

    def test_hold_requires_inbound_entry_and_does_not_sequence_on_data_loss(self):
        self.h.execute('''
        local m=dofile(LockOn_Options.script_path..'Systems/Nav_Maneuver.lua').new()
        assert(m:hold({x=0,y=0,id=2}))
        local own={stamp=1,gs=100,track=math.pi,position_valid=true,x=0,y=0}
        assert(not m:update(own,0).valid and m.phase=='ENTRY')
        own.track=0;own.stamp=2;m:update(own,0);assert(m.phase=='TURN OUT')
        own.stamp=3;local r=m:update(own,0);assert(r.valid)
        own.position_valid=false;assert(not m:update(own,0).valid)
        own.position_valid=true;assert(m:exit_hold() and m.exit)
        own.stamp=1;m:update(own,0);assert(m.kind==0)
        ''')

    def test_landing_estimate_weight_wind_surface_and_invalid_data(self):
        self.h.execute('''
        local L=dofile(LockOn_Options.script_path..'Systems/Landing_Performance.lua')
        local s={mass=24000,elevation=564,temperature=15,wind=0,direction=220,course=220,
            length=3000,condition=0,brakes=1,slope=3}
        local dry=assert(L.calculate(s));assert(dry.eas>150 and dry.eas<210)
        s.condition=1;local wet=assert(L.calculate(s));assert(wet.distance>dry.distance)
        s.condition=0;s.wind=20;local head=assert(L.calculate(s));assert(head.distance<dry.distance)
        s.direction=40;local tail=assert(L.calculate(s));assert(tail.distance>dry.distance)
        s.wind=0;s.mass=30000;local heavy=assert(L.calculate(s));assert(heavy.eas>dry.eas and heavy.distance>dry.distance)
        s.brakes=0;assert(not L.calculate(s));s.brakes=1;s.mass=0/0;assert(not L.calculate(s))
        ''')

    def test_runway_aid_database_discriminates_parallel_and_reciprocal_runways(self):
        self.h.execute('''
        local A=dofile(LockOn_Options.script_path..'Systems/Airfield_Navigation.lua')
        local t={GetTerrainConfig=function()return {[4]={names={en='Test'},roadnet='r'}}end,
            getRunwayList=function()return {
              {edge1x=0,edge1y=0,edge2x=3000,edge2y=0,edge1name='36L',edge2name='18R'},
              {edge1x=0,edge1y=300,edge2x=3000,edge2y=300,edge1name='36R',edge2name='18L'}}end,
            GetHeight=function()return 0 end,
            getBeacons=function()return {
              {beaconId='airfield4_0',type=16640,position={3300,0,0},direction=180,frequency=109100000,callsign='TEST'},
              {beaconId='airfield4_1',type=4,position={1500,0,100},channel=12,callsign='TCN'}}end}
        local a=A.new(t);local count=0
        for _,r in ipairs(a.fields[1].runways)do
            assert(r.tacan and r.tacan.channel==12)
            if r.ils then count=count+1;assert(r.name=='36L') end
        end
        assert(count==1)
        ''')

    def test_saved_plans_round_trip_and_reject_cross_theater_and_executable_data(self):
        self.h.execute('''
        local S=dofile(LockOn_Options.script_path..'Systems/Nav_Storage.lua')
        local plans=P.new(p);p.approach_spec={iaf=2,faf=3,map=4}
        plans:cycle();plans:copy();plans.banks[2]:move(3)
        local text=S.encode(plans,'Nevada');local loaded=assert(S.decode(text,'Nevada'))
        assert(loaded.banks[2].route[3].id==2 and loaded.banks[1].approach_spec.map==4)
        assert(not S.decode(text,'Caucasus'))
        assert(not S.decode(text..'os.execute("wrong")','Nevada'))
        assert(not S.decode(text:gsub('END',''),'Nevada'))
        assert(not S.decode(text:gsub('FIX|2|','FIX|1|'),'Nevada'))
        ''')

    def test_terrain_query_budget_orientation_and_withdrawal(self):
        self.h.execute('''
        local calls=0;local out={};local put=function(k,v)out[k]=v end
        local t=dofile(LockOn_Options.script_path..'Systems/Nav_Terrain.lua').new({GetHeight=function()calls=calls+1;return 1800 end})
        t:toggle();local own={x=0,y=0,heading=0,map_heading=math.pi/2,position_valid=true}
        t:publish(put,own,10,true);assert(calls==8 and out.F22_NAV_TERRAIN_ROT==math.pi/2)
        for _=1,11 do t:publish(put,own,10,true)end
        assert(calls==81 and out.F22_NAV_TERRAIN_VALID==1)
        t:publish(put,own,10,false);assert(out.F22_NAV_TERRAIN_VALID==0)
        own.position_valid=false;t:publish(put,own,10,true);assert(out.F22_NAV_TERRAIN_VALID==0)
        ''')
