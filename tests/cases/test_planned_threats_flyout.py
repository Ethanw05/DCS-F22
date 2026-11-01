"""Mission intelligence and predictive flyout contracts; no real-aircraft claims."""
import math
import unittest
from host import Host


class PlannedThreats(unittest.TestCase):
    def host(self):
        h = Host()
        h.sensor('getSelfCoordinates', (0, 2000, 0))
        h.sensor('getHeading', 0)
        h.seed({'MAIN_POWER': 1, 'F22_DEF_DISPLAY_RANGE_NM': 40, 'F22_RADAR_RANGE_NM': 80})
        h.load('Systems/Planned_Threat_System.lua')
        h.env.post_initialize()
        return h

    def send(self, h, radius=10300, north=20000, east=0):
        for command, value in [(11280, 1), (11281, 17), (11282, north),
                               (11283, east), (11284, radius), (11285, 0),
                               (11286, 0), (11287, 2*math.pi), (11288, 17), (11289, 1)]:
            h.env.SetCommand(command, value)

    def test_real_import_filters_and_deduplicates(self):
        h = Host()
        result = h.execute("""
            local P = dofile(LockOn_Options.script_path..'Systems/Planned_Threat_Data.lua')
            local db = {Osa={attribute={2,16,102,23},ThreatRange=10300},
                Truck={attribute={'Vehicles'},ThreatRange=0}}
            local function unit(id,x) return {type='Osa',unitId=id,x=x,y=0,heading=0} end
            local groups = {
                {groupId=1,units={unit(1,1000),unit(2,1100)}},
                {groupId=2,hiddenOnMFD=true,units={unit(3,2000)}},
                {groupId=3,lateActivation=true,units={unit(4,3000)}},
            }
            local mission={coalition={red={country={{vehicle={group=groups}}}},
                blue={country={{vehicle={group={{units={unit(5,9000)}}}}}}}}}
            local rows,limited=P.collect(mission,db,2)
            return #rows,rows[1].radius,rows[2].id,limited
        """)
        self.assertEqual(result, (2, 10300, 4, False))

    def test_bounds_and_sector(self):
        h = Host()
        count, limited, a, b = h.execute("""
            local P=dofile(LockOn_Options.script_path..'Systems/Planned_Threat_Data.lua')
            local units={}
            for i=1,40 do units[i]={unitId=i,type='S',x=i*1000,y=0,heading=1} end
            local db={S={attribute={'SAM'},ThreatRange=12000,AuthoritySector={.5,-.5}}}
            local mission={coalition={red={country={{vehicle={group={{groupId=1,units=units}}}}}}}}
            local rows,limited=P.collect(mission,db,2)
            return #rows,limited,rows[1].a,rows[1].b
        """)
        self.assertEqual((count, limited), (32, True))
        self.assertAlmostEqual(a, -.5)
        self.assertAlmostEqual(b, .5)

    def test_atomic_transport_rejects_partial_and_stale(self):
        h = self.host()
        self.send(h)
        h.update()
        self.assertEqual(h.get('F22_PLANNED_COUNT'), 1)
        self.assertEqual(h.get('F22_PLAN_DEF_READY'), 1)
        h.env.SetCommand(11280, 1)
        h.env.SetCommand(11281, 99)
        h.env.SetCommand(11289, 1)
        h.update()
        self.assertEqual(h.get('F22_PLANNED_COUNT'), 1)
        h.state.time = 6
        h.update()
        self.assertEqual(h.get('F22_PLANNED_READY'), 0)
        self.assertEqual(h.get('F22_PLAN_DEF_READY'), 0)
        self.send(h)
        h.update()
        self.assertEqual(h.get('F22_PLANNED_READY'), 1)
        h.state.time = 0
        h.update()
        self.assertEqual(h.get('F22_PLANNED_COUNT'), 0)

    def test_range_heading_and_clipping(self):
        h = self.host()
        self.send(h, north=20000, east=10000)
        h.update()
        x, y = h.get('F22_PLAN_DEF_01_X'), h.get('F22_PLAN_DEF_01_Y')
        self.assertAlmostEqual(x, 10000*.84/(40*1852))
        self.assertAlmostEqual(y, .045+20000*.84/(40*1852))
        h.seed({'F22_DEF_DISPLAY_RANGE_NM': 80})
        h.sensor('getHeading', -math.pi/2)
        h.update()
        self.assertAlmostEqual(h.get('F22_PLAN_DEF_01_X'), -20000*.84/(80*1852))
        self.assertAlmostEqual(h.get('F22_PLAN_DEF_01_Y'), .045+10000*.84/(80*1852))
        drawn = 0
        for strip in range(1, 7):
            prefix = f'F22_PLAN_DEF_01_STRIP_{strip}_'
            if h.get(prefix+'VALID') != 1:
                continue
            drawn += 1
            for j in range(1, 25):
                px, py = h.get(prefix+'X'+str(j)), h.get(prefix+'Y'+str(j))
                self.assertLessEqual(abs(px), .860001)
                self.assertGreaterEqual(py, -.840001)
                self.assertLessEqual(py, .860001)
                self.assertLessEqual(px*px+(py-.045)**2, .84**2+1e-6)
        self.assertGreater(drawn, 0)

    def test_invalid_row_and_empty_commit(self):
        h = self.host()
        self.send(h, radius=-1)
        h.update()
        self.assertEqual(h.get('F22_PLANNED_READY'), 0)
        self.send(h)
        h.env.SetCommand(11280, 1)
        h.env.SetCommand(11289, 0)
        h.update()
        self.assertEqual(h.get('F22_PLANNED_COUNT'), 0)
        self.assertEqual(h.get('F22_PLAN_DEF_01_VALID'), 0)



class LiveThreats(unittest.TestCase):
    def test_movement_activation_death_identity_and_surviving_launchers(self):
        h = Host()
        h.execute("""
            live=dofile(LockOn_Options.script_path..'Systems/Live_Threat_Data.lua')
            records={{id=1,group=7,radius=12000,a=0,b=2*math.pi,
                members={{id=1,name='One'},{id=2,name='Two'}}}}
            objects={
                [101]={UnitName='One',Type={level1=2},Flags={Born=true},Position={x=100,z=200},Heading=0},
                [102]={UnitName='Two',Type={level1=2},Flags={Born=false},Position={x=110,z=200},Heading=0}}
            function refresh() return live.refresh(records,function(id)return 100+id end,
                function(id)return objects[id] end)end
        """)
        rows, limited = h.env.refresh()
        self.assertEqual((len(rows), rows[1].n, limited), (1, 100, False))
        # Actual DCS Export heading for a north-facing unit, rounded to float32.
        h.execute('objects[101].Heading=6.2831854820251')
        rows, _ = h.env.refresh()
        self.assertAlmostEqual(rows[1].heading, 0, places=6)
        h.execute('objects[101].Position.x=1000;objects[102].Flags.Born=true')
        rows, _ = h.env.refresh()
        self.assertEqual((len(rows), rows[1].n), (2, 1000))
        h.execute('objects[101].Type.level1=6')
        rows, _ = h.env.refresh()
        self.assertEqual((len(rows), rows[1].id), (1, 2))
        h.execute("objects[102].UnitName='Reused ID'")
        rows, _ = h.env.refresh()
        self.assertEqual(len(rows), 0)

class MissileFlyout(unittest.TestCase):
    def host(self):
        h = Host()
        h.execute("""
            model=dofile(LockOn_Options.script_path..'Systems/Missile_Flyout.lua')
            fly=model.new(function(n)return get_param_handle(n):get()end,
                function(n,v)get_param_handle(n):set(v)end)
            shot={target=123,mode=2,visual=false,born=10,estimate_time=10,flyout_source_valid=true,
                launch_tof=40,launch_act=25,sequence=1}
            shots={shot}
            pose={north=0,east=0,heading=0}
            tracks={[123]={position={40000,3000,10000},age=0},
                [456]={position={-40000,3000,-10000},age=0}}
            function lookup(id) return tracks[id] end
        """)
        h.seed({'F22_LAUNCH_FRAME_SEQUENCE': 2, 'F22_LAUNCH_FRAME_SCHEMA': 1,
                'F22_LAUNCH_FRAME_TIME': 20, 'F22_LAUNCH_EVENTS_READY': 1,
                'F22_RADAR_RANGE_NM': 40, 'F22_DEF_DISPLAY_RANGE_NM': 80})
        return h

    def test_progress_rotation_and_launch_target(self):
        h = self.host()
        h.execute('fly:update(shots,lookup,pose,20,true,2)')
        self.assertEqual(h.get('F22_FLY_01_RADAR_VALID'), 1)
        self.assertAlmostEqual(h.get('F22_FLY_01_RADAR_X'), 10000*.25*1.25/(40*1852))
        self.assertAlmostEqual(h.get('F22_FLY_01_ROT'), -math.atan2(10000,40000))
        self.assertEqual(h.get('F22_FLY_01_PHASE'), 1)
        self.assertEqual(h.get('F22_FLY_01_SECONDS'), 15)
        h.seed({'F22_RADAR_WEAPON_TARGET_ID': 456})
        h.execute('fly:update(shots,lookup,pose,20,true,2)')
        self.assertGreater(h.get('F22_FLY_01_RADAR_X'), 0)

    def test_predicted_activation_is_not_seeker_or_hit(self):
        h = self.host()
        h.seed({'F22_LAUNCH_FRAME_TIME': 40})
        h.execute('fly:update(shots,lookup,pose,40,true,2)')
        self.assertEqual(h.get('F22_FLY_01_PHASE'), 2)
        self.assertEqual(h.get('F22_FLY_01_SECONDS'), 10)
        self.assertIsNone(h.get('F22_MSL_01_ACTIVE'))
        h.seed({'F22_LAUNCH_FRAME_TIME': 51})
        h.execute('fly:update(shots,lookup,pose,51,true,2)')
        self.assertEqual(h.get('F22_FLY_01_RADAR_VALID'), 0)

    def test_missing_target_visual_shot_and_bad_solution(self):
        for alteration in ['shot.visual=true', 'shot.flyout_source_valid=false', 'shot.launch_tof=0/0',
                           'shot.target=999', 'shot.estimate_time=100',
                           'shot.launch_tof=-1', 'tracks[123].age=21']:
            h = self.host()
            h.execute(alteration+';fly:update(shots,lookup,pose,20,true,2)')
            self.assertEqual(h.get('F22_FLY_01_RADAR_VALID'), 0, alteration)

    def test_partial_stale_power_and_reset(self):
        for values, call in [
            ({'F22_LAUNCH_FRAME_SEQUENCE': 3}, '20,true,2'),
            ({'F22_LAUNCH_FRAME_TIME': 19}, '20,true,2'),
            ({}, '20,false,2'),
            ({'F22_LAUNCH_EVENTS_READY': 0}, '20,true,2'),
        ]:
            h = self.host()
            h.seed(values)
            h.execute('fly:update(shots,lookup,pose,'+call+')')
            self.assertEqual(h.get('F22_FLY_01_RADAR_VALID'), 0)
        h = self.host()
        h.execute('fly:update(shots,lookup,pose,20,true,2);fly:update(shots,lookup,pose,19,true,2)')
        self.assertEqual(h.get('F22_FLY_01_RADAR_VALID'), 0)

    def test_coasting_target_qualifies_display(self):
        h = self.host()
        h.execute('tracks[123].age=8;fly:update(shots,lookup,pose,20,true,2)')
        self.assertEqual(h.get('F22_FLY_01_LOST'), 1)


if __name__ == '__main__':
    unittest.main()
