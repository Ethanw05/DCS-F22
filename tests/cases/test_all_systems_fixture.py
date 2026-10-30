"""Fixture actor roles, physical geometry and failed-build cleanup contracts."""
import math
from pathlib import Path
import unittest

from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[2]


class AllSystemsFixture(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute("""
            spawned={};destroyed=0;fail_spawn=0;forward_x=1;forward_z=0
            country={id={USA=2,RUSSIA=0}}
            Group={Category={AIRPLANE=0,GROUND=2,SHIP=3}}
            AI={Option={Air={id={ROE=1},val={ROE={WEAPON_HOLD=4}}},
                Ground={id={ALARM_STATE=2,ROE=3},val={ALARM_STATE={RED=2},
                ROE={OPEN_FIRE=2,WEAPON_HOLD=4}}}}}
            own={getTypeName=function()return 'F-22A'end,
                getPoint=function()return {x=1000,y=3000,z=2000}end,
                getPosition=function()return {x={x=forward_x,z=forward_z}}end}
            coalition={side={BLUE=2},getPlayers=function()return {own}end,
                addGroup=function(side,category,definition)
                    if #spawned+1==fail_spawn then return nil end
                    local g={side=side,category=category,definition=definition,alive=true,options={},commands={}}
                    function g:isExist()return self.alive end
                    function g:destroy()self.alive=false;destroyed=destroyed+1 end
                    function g:getController()return {
                        setOption=function(_,id,value)g.options[id]=value end,
                        setCommand=function(_,value)g.commands[#g.commands+1]=value end}end
                    spawned[#spawned+1]=g;return g
                end}
            land={getSurfaceType=function()return 1 end,getHeight=function()return 100 end}
            coord={LOtoLL=function(p)return p.x/100000,p.z/100000 end}
            env={info=function()end,error=function()end}
            world={event={S_EVENT_SHOT=1,S_EVENT_SHOOTING_START=2},
                addEventHandler=function(h)event_receiver=h end}
        """)
        self.lua.execute((ROOT / 'tools/diagnostics/AllSystemsFixture.lua').read_text())
        self.g = self.lua.globals()
        self.fixture = self.g.F22SuiteFixture

    def test_tanker_role_and_tacan_parameters_match_installed_editor_contract(self):
        self.assertTrue(self.fixture.ready)
        self.assertEqual(self.fixture.activate('navigation'), 'OK')
        actor = self.g.spawned[1]
        self.assertEqual(actor.definition.task, 'Refueling')
        tasks = actor.definition.route.points[1].task.params.tasks
        self.assertEqual(len(tasks), 1)
        self.assertEqual(tasks[1].id, 'Tanker')
        beacon = actor.commands[1]
        self.assertEqual(beacon.id, 'ActivateBeacon')
        self.assertEqual((beacon.params.type, beacon.params.system), (4, 4))
        self.assertEqual((beacon.params.channel, beacon.params.modeChannel), (47, 'X'))
        self.assertFalse(beacon.params.AA)
        self.assertEqual(beacon.params.frequency, 1008000000)

    def test_awacs_donor_and_approaching_target_are_separate_nonfiring_actors(self):
        self.assertEqual(self.fixture.activate('air'), 'OK')
        self.assertEqual(len(self.g.spawned), 3)
        hostile, approaching, donor = [self.g.spawned[i] for i in (1, 2, 3)]
        self.assertEqual((hostile.side, donor.side), (0, 2))
        self.assertEqual(donor.definition.task, 'AWACS')
        tasks = donor.definition.route.points[1].task.params.tasks
        self.assertEqual(tasks[1].id, 'AWACS')
        self.assertEqual(tasks[2].params.action.id, 'EPLRS')
        route = approaching.definition.route.points
        self.assertLess(route[2].x, route[1].x)
        self.assertAlmostEqual(approaching.definition.units[1].heading, math.pi)
        self.assertTrue(all(g.options[1] == 4 for g in self.g.spawned.values()))

    def test_pitch_does_not_shrink_planned_horizontal_target_distance(self):
        self.g.forward_x = .5
        self.assertEqual(self.fixture.activate('air'), 'OK')
        unit = self.g.spawned[1].definition.units[1]
        self.assertEqual((unit.x, unit.y), (15000, -500))

    def test_failed_second_spawn_retires_first_instead_of_leaving_partial_scene(self):
        self.g.fail_spawn = 2
        self.assertEqual(self.fixture.activate('air'), 'FIXTURE_ERROR')
        self.assertEqual(self.g.destroyed, 1)
        self.assertFalse(self.g.spawned[1].alive)
        self.g.fail_spawn = 0
        self.assertEqual(self.fixture.activate('air'), 'OK')
        self.assertEqual(len(self.g.spawned), 4)

    def test_reset_rebuilds_approaching_geometry_but_idempotent_call_does_not(self):
        self.fixture.activate('air')
        self.fixture.activate('air')
        self.assertEqual(len(self.g.spawned), 3)
        self.fixture.activate('air', True)
        self.assertEqual(len(self.g.spawned), 6)
        self.assertEqual(self.g.destroyed, 3)

    def test_sea_fixture_rejects_outside_cone_even_when_it_is_only_water(self):
        self.lua.execute("land.getSurfaceType=function(p)return p.x<12000 and p.y<-6000 and 3 or 1 end")
        self.assertEqual(self.fixture.activate('sea'), 'UNAVAILABLE_NO_WATER')
        self.assertEqual(len(self.g.spawned), 0)

    def test_readiness_is_not_published_if_event_receiver_registration_fails(self):
        self.lua.execute("world.addEventHandler=function()error('registration failed')end")
        with self.assertRaises(Exception):
            self.lua.execute((ROOT / 'tools/diagnostics/AllSystemsFixture.lua').read_text())
        self.assertFalse(self.g.F22SuiteFixture.ready)


if __name__ == '__main__':
    unittest.main()
