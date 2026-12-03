"""Navigation validity, route attributes and explicit elevation at owner boundaries."""
import unittest
from host import Host
from test_navigation_parity import navigation_device
from navigation_ports import seed_physical
from test_radar_target_handoff import read_target
from test_ballistic_live_target import BallisticHost
from test_stores_coordinates import MissionCockpit


class NavigationStores(unittest.TestCase):
    def test_selected_ins_coasts_without_gps_but_position_failure_withdraws(self):
        h = navigation_device()
        packet = h.load('Systems/Nav_Position.lua')
        self.assertIsNotNone(packet.read(h.get, h.state.time))
        h.state.time += .1; seed_physical(h, clock=h.state.time)
        h.seed({'F22_GPS_FAILURE':1, 'F22_GPS_AID':0})
        h.env.gins.update(h.env.gins); h.update()
        self.assertIsNotNone(packet.read(h.get, h.state.time))
        h.seed({'F22_GINS_1_POSITION_FAILURE':1})
        h.env.gins.update(h.env.gins); h.update()
        self.assertIsNone(packet.read(h.get, h.state.time))

    def test_ballistic_uses_navigation_estimate_and_rejects_stale_or_torn_position(self):
        for invalid in ({'F22_NAV_POSITION_VALID':0}, {'F22_NAV_POSITION_TIME':8},
                        {'F22_NAV_POSITION_SEQUENCE':3}, {'F22_NAV_POSITION_GENERATION':99},
                        {'F22_NAV_POSITION_U':float('nan')}):
            h = BallisticHost()
            h.seed({'F22_NAV_POSITION_N':125, 'F22_NAV_POSITION_E':75})
            h.update()
            # Existing 50 ms prediction advances the supplied 200 m/s velocity.
            self.assertEqual(h.get('F22_AG_BOMB_REQUEST_N'),135)
            self.assertEqual(h.get('F22_AG_BOMB_REQUEST_E'),75)
            h.seed(invalid); h.update()
            self.assertEqual(h.get('F22_AG_BOMB_REQUEST_VALID'),0,invalid)
            self.assertEqual(h.get('F22_AG_SOLUTION_VALID'),0,invalid)

    def test_entered_waypoint_elevation_reaches_designation_without_terrain_replacement(self):
        h = navigation_device()
        h.seed({'F22_NAV_EDIT_ID':2,'F22_NAV_EDIT_LAT':.1,'F22_NAV_EDIT_LON':.01,'F22_NAV_EDIT_ALT_FT':1234})
        h.env.SetCommand(10839,1); h.update()
        self.assertEqual(h.get('F22_NAV_FIX_ELEV_TEXT'),'1234 FT MSL')
        nav_command = h.env.SetCommand
        h.load('Systems/AG_Mark_System.lua'); h.env.post_initialize()
        nav_command(10841,1)
        h.env.SetCommand(10843,1); h.update()
        point = read_target(h)
        self.assertIsNotNone(point)
        self.assertAlmostEqual(point.u,1234*.3048,places=6)

    def test_route_import_and_coordinate_edit_preserve_flyover_and_flight_altitude(self):
        h = Host()
        h.env.data = h.load('Systems/Mission_Data.lua').new()
        h.env.nav = h.load('Systems/Nav_Computer.lua')
        h.execute('''
            assert(data:replace('route',{schema=1,source='Mission',date='test',items={
                {x=0,y=0,alt=1000},{x=1000,y=1000,alt=3000,flyOver=true},
                {x=2000,y=2000,alt=1500,type='Land'}}}))
            route=nav.new(data.partitions.route.items,function()return 50 end)
            assert(route:edit(2,1200,1300,123))
        ''')
        p = h.env.route.route[1]
        self.assertEqual((p.alt,p.msl,p.elevation,p.fly_over),(3000,3000,123,True))
        self.assertTrue(h.env.route.route[2].fly_over)
        h.env.route.undo_edit(h.env.route)
        self.assertEqual(h.env.route.route[1].elevation,50)

    def test_navigation_loss_preserves_pp_memory_and_withdraws_release_permission(self):
        c = MissionCockpit(); h = c.h
        for option,digits in ((2,'4200000'),(3,'04300000'),(4,'100')): c.field(option,digits)
        c.save()
        revision = h.get('F22_SMS_MISSION_REVISION')
        h.navigation_valid = False
        h.command(10803,1); h.tick(solve=True)
        self.assertEqual(h.get('F22_SMS_MISSION_REVISION'),revision)
        self.assertEqual(h.get('F22_SMS_TARGET_VALID'),1)
        self.assertEqual(h.get('F22_AG_RELEASE_CONSENT'),0)
        self.assertEqual(h.env.launches,0)


if __name__ == '__main__': unittest.main()
