"""Actual mission Lua against explicit road/AI-truth ports, not DCS AI claims."""
import math
from pathlib import Path
import unittest
from zipfile import ZipFile

from lupa.lua51 import LuaRuntime, LuaError

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "tools/missions/convoy_stress.lua"


def host():
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute("""
groups={}; logs={}; errors={}; messages={}; objects={}; scheduled={};
land={getClosestPointOnRoads=function(_,x,y)return x,y end,
 findPathOnRoads=function(_,x,y,ex,ey)return {{x=x,y=y},{x=ex,y=ey}}end}
Group={Category={GROUND=2}}
coalition={addGroup=function(country,category,g)
 assert(country==0 and category==2)
 groups[#groups+1]=g
 for _,u in ipairs(g.units) do
  local unit={x=u.x,z=u.y,alive=true,speed=5}
  function unit:isExist()return self.alive end
  function unit:getPoint()return {x=self.x,z=self.z}end
  function unit:getVelocity()return {x=self.speed,y=0,z=0}end
  objects[u.name]=unit
 end
 return g
end}
Unit={getByName=function(name)return objects[name]end}
env={info=function(s)logs[#logs+1]=s end,error=function(s)errors[#errors+1]=s end}
trigger={action={outText=function(s)messages[#messages+1]=s end}}
timer={getTime=function()return 100 end,
 scheduleFunction=function(f,state,t)scheduled={f=f,state=state,t=t};return 1 end}
""")
    module = lua.execute(SOURCE.read_text())
    return lua, module


def path(lua, coords):
    return lua.table_from([lua.table_from(dict(x=x, y=y)) for x, y in coords])


class ConvoyFormation(unittest.TestCase):
    def build(self, coords):
        lua, module = host()
        return module.build(lua.table_from(dict(index=1, speed=5)), path(lua, coords))

    def test_leader_ahead_followers_behind_and_route_starts_at_leader(self):
        group = self.build([(0, 0), (1000, 0)])
        self.assertEqual([u.x for _, u in group.units.items()], [220, 165, 110, 55, 0])
        self.assertEqual((group.x, group.y), (220, 0))
        self.assertEqual([p.x for _, p in group.route.points.items()], [220, 1000])
        self.assertTrue(all(u.heading == 0 for _, u in group.units.items()))

    def test_cornered_road_uses_arc_length_not_straight_line_offsets(self):
        group = self.build([(0, 0), (100, 0), (100, 100), (300, 100), (600, 100)])
        expected = [(120, 100), (100, 65), (100, 10), (55, 0), (0, 0)]
        for index, (x, y) in enumerate(expected, 1):
            self.assertAlmostEqual(group.units[index].x, x)
            self.assertAlmostEqual(group.units[index].y, y)
        self.assertAlmostEqual(group.units[2].heading, math.pi/2)
        self.assertEqual([(p.x, p.y) for _, p in group.route.points.items()],
                         [(120, 100), (300, 100), (600, 100)])

    def test_exact_corner_faces_outgoing_segment_and_skips_duplicate_prefix(self):
        group = self.build([(0, 0), (0, 0), (220, 0), (220, 0), (220, 300)])
        self.assertAlmostEqual(group.units[1].heading, math.pi/2)
        self.assertEqual([(p.x, p.y) for _, p in group.route.points.items()],
                         [(220, 0), (220, 300)])

    def test_short_degenerate_invalid_and_excessive_paths_are_rejected(self):
        invalid = [[(0, 0), (319, 0)], [(0, 0), (0, 0)],
                   [(0, 0), (float('nan'), 0)], [(0, 0), (float('inf'), 0)],
                   [(0, 0), (20000001, 0)], [(i, 0) for i in range(4097)]]
        for coords in invalid:
            with self.subTest(coords=coords[:2]), self.assertRaises(LuaError):
                self.build(coords)

    def test_actual_road_ports_normalize_reversed_path_and_spawn_once(self):
        lua, module = host()
        lua.execute("land.findPathOnRoads=function(_,x,y,ex,ey)return {{x=ex,y=ey},{x=x,y=y}}end")
        module.run()
        module.run()
        self.assertEqual(len(lua.globals().groups), 8)
        for _, group in lua.globals().groups.items():
            lead, tail = group.units[1], group.units[5]
            dx, dy = lead.x-tail.x, lead.y-tail.y
            self.assertAlmostEqual(math.hypot(dx, dy), 220)
            self.assertGreater(dx*math.cos(lead.heading)+dy*math.sin(lead.heading), 219)
            self.assertEqual((group.route.points[1].x, group.route.points[1].y), (lead.x, lead.y))
        self.assertEqual(lua.globals().scheduled.t, 102)

    def test_bad_road_and_failed_spawn_report_without_diagnostic_fake_units(self):
        for code in ["land.findPathOnRoads=function()return {{x=0,y=0},{x=10,y=0}}end",
                     "land.getClosestPointOnRoads=function()return nil,nil end",
                     "coalition.addGroup=function()return nil end"]:
            lua, module = host()
            lua.execute(code)
            module.run()
            self.assertEqual(len(lua.globals().errors), 8)
            self.assertEqual(len(lua.globals().groups), 0)
            self.assertIsNone(lua.globals().scheduled.f)

    def test_truth_logging_reads_units_not_commanded_speed_and_expires(self):
        lua, module = host()
        module.run()
        scheduled = lua.globals().scheduled
        self.assertEqual(scheduled.f(scheduled.state, 102), 104)
        self.assertIn('observed=40 missing=0 speed_mps=5.00..5.00', lua.globals().logs[1])
        self.assertEqual(len(lua.globals().logs), 9)  # One summary and eight group lines.
        lua.execute("for _,u in pairs(objects)do u.speed=0 end; objects['Convoy 01 Vehicle 1'].alive=false")
        scheduled.f(scheduled.state, 162)
        self.assertIn('observed=39 missing=1 speed_mps=0.00..0.00', lua.globals().logs[10])
        self.assertEqual(len(lua.globals().logs), 10)  # Detailed logs stop after60s.
        self.assertIsNone(scheduled.f(scheduled.state, 99))
        self.assertIsNone(scheduled.f(scheduled.state, 1901))
        scheduled.state.ticks = 900
        self.assertIsNone(scheduled.f(scheduled.state, 164))

    def test_missing_truth_is_unavailable_not_zero_speed(self):
        lua, module = host()
        module.run()
        lua.execute("for _,u in pairs(objects)do u.speed=0/0 end")
        scheduled = lua.globals().scheduled
        scheduled.f(scheduled.state, 102)
        self.assertIn('observed=0 missing=40 speed_mps=-1.00..-1.00 nearest_m=-1.00',
                      lua.globals().logs[1])

    def test_embedded_mission_runs_exact_current_source(self):
        lua, _ = host()
        with ZipFile(ROOT/'Missions/QuickStart/F-22A_Convoy_Stress_40.miz') as archive:
            lua.execute(archive.read('mission').decode('utf-8'))
        lua.execute('function a_do_script(s)embedded=s;assert(loadstring(s))()end')
        lua.execute(lua.globals().mission.trig.actions[1])
        self.assertIn(SOURCE.read_text(), lua.globals().embedded)
        self.assertEqual(len(lua.globals().groups), 8)
        for _, group in lua.globals().groups.items():
            self.assertEqual(len(group.units), 5)


if __name__ == '__main__':
    unittest.main()
