"""Flight-report regressions through actual Lua owners; no native flight claim."""
import math
import unittest
from host import Host
from test_com_ufc import Cockpit
from test_datalink_admission import receiver
from test_fusion_presentation import picture_host


class FlightFeedback(unittest.TestCase):
    def test_dl_color_and_motion_publish_on_both_displays(self):
        h=picture_host()
        h.execute('''
            track.affiliation=-1
            track.datalink.type_name='29'
            track.datalink.display_affiliation=1
            track.datalink.display_flight=true
            publish(100)
        ''')
        for prefix in ['F22_TSD_DL_01_', 'F22_DEF_OV_01_']:
            self.assertEqual(h.get(prefix+'AFFILIATION'),3)
        self.assertEqual(h.get('F22_TSD_DL_01_VECTOR_VALID'),1)
        h.execute('publish(114)')
        self.assertEqual(h.get('F22_TSD_DL_01_VECTOR_VALID'),0)

    def navigation(self, east=20000, speed=220):
        h = Host()
        h.execute('''
            nav=dofile(LockOn_Options.script_path..'Systems/Nav_Computer.lua')
            route=nav.new({{x=0,y=0},{x=20000,y=0},{x=20000,y=20000}},function()return 0 end)
            route.automatic=true
            own={x=0,y=0,alt=3000,heading=0,track=0,gs=220,stamp=1,generation=1}
        ''')
        h.env.route.route[2].y = east
        h.env.own.gs = speed
        return h

    def test_auto_turns_before_fix_on_both_sides(self):
        for east in [20000, -20000]:
            h = self.navigation(east)
            h.env.own.x = 19000
            s = h.execute('return nav.solution(route,own,true)')
            self.assertEqual(s.sequence_reason, 'TURN')
            self.assertEqual(s.selected, 2)
            self.assertAlmostEqual(s.course, math.pi / 2 if east > 0 else 3 * math.pi / 2)

    def test_faster_aircraft_begins_turn_earlier(self):
        for speed, selected in [(100, 1), (220, 2)]:
            h = self.navigation(speed=speed)
            h.env.own.x = 15000
            self.assertEqual(h.execute('return nav.solution(route,own,true)').selected, selected)

    def test_no_anticipation_for_direct_obs_manual_stale_or_off_course(self):
        for setup in ['route.automatic=false', 'route:direct({x=0,y=0})',
                      'route.route[1].fly_over=true', 'own.track=math.pi',
                      'own.y=3000', 'own.stamp=nil', 'own.gs=0/0']:
            h = self.navigation()
            h.env.own.x = 19000
            h.execute(setup)
            self.assertEqual(h.execute('return nav.solution(route,own,true)').selected, 1, setup)
        h = self.navigation()
        h.env.own.x = 19000
        self.assertEqual(h.execute('return nav.solution(route,own,false)').selected, 1)

    def test_com_native_menu_is_operable_with_cockpit_buttons(self):
        c = Cockpit()
        c.click(3002); c.click(3012); c.click(3008)
        self.assertEqual(c.h.get('F22_UFC_ROW_1'), 'NEXT ITEM')
        for button, native in [(3008,1919),(3009,1918),(3010,1920),(3011,1921)]:
            before=len(c.trace)
            c.click(button)
            self.assertEqual(sum(cmd==native and owner is None for owner,cmd,_ in c.trace[before:]),1)
        c.h.seed({'MAIN_POWER':0})
        before=len(c.trace);c.click(3010)
        self.assertFalse(any(cmd==1920 for _,cmd,_ in c.trace[before:]))

    def test_dl_type_and_display_identity_do_not_create_iff_evidence(self):
        h=receiver()
        h.seed({'F22_DL_RX_01_PPLI':0,'F22_DL_RX_01_AFFILIATION':-1,
                'F22_DL_RX_01_DISPLAY_SCHEMA':1,'F22_DL_RX_01_DISPLAY_AFFILIATION':1,
                'F22_DL_RX_01_DISPLAY_FLIGHT':1,'F22_DL_RX_01_TYPE_NAME':'F-22A'})
        h.execute('''
            tracks=dofile(LockOn_Options.script_path..'Systems/Tactical_Tracks.lua').new()
            tracks:update(100,{datalink=reader:update(100,true)},true)
            display=dofile(LockOn_Options.script_path..'Systems/Tactical_Display_Identity.lua')
        ''')
        track=h.env.tracks.contacts[1]
        self.assertEqual(track.label,'22')
        self.assertEqual(track.datalink.type_name,'F-22A')
        self.assertEqual(track.affiliation,-1)
        self.assertFalse(track.datalink.friendly)
        self.assertEqual(h.env.display.affiliation(track,100),3)
        self.assertEqual(h.env.display.affiliation(track,127),-1)
        track.display_flight_time=None
        track.datalink.display_flight=False
        track.datalink.display_affiliation=0
        self.assertEqual(h.env.display.affiliation(track,100),0)


if __name__ == '__main__':
    unittest.main()
