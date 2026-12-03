"""Pilot actions across plan preparation, source changes and shared steering."""
import math
import unittest
from test_navigation_parity import navigation_device
from host import Host


def recovery_fixture():
    h = navigation_device()
    h.execute('''function get_mission_route() return {
        {x=0,y=0,alt=1000}, {x=10000,y=0,alt=1500},
        {x=20000,y=0,alt=1000}, {x=30000,y=0,alt=500},
        {x=40000,y=0,alt=1500}} end''')
    h.env.SetCommand(10836, 1)
    h.update()
    return h


def actions(h, *commands):
    for command, value in commands:
        h.env.SetCommand(command, value)
        h.update()


class NavigationTransitions(unittest.TestCase):
    def test_manual_go_around_disconnects_without_inventing_a_route(self):
        h = recovery_fixture()
        actions(h, (12039, 2), (12019, 1))
        self.assertEqual(h.get('F22_RECOVERY_GO_AROUND'), 1)
        self.assertEqual(h.get('F22_PROCEDURE_ACTIVE'), 0)
        self.assertEqual(h.get('F22_NAV_SOURCE'), 2)
        self.assertEqual(h.get('F22_NAV_STEER_VALID'), 0)
        self.assertEqual(h.get('HUD_ILS_FD_VALID'), 0)
        self.assertTrue(any(a.command == 11603 for a in h.state.actions.values()))
        self.assertTrue(any(a.command == 11037 and a.value == 0 for a in h.state.actions.values()))
        actions(h, (12015, 2), (12016, 3), (12017, 4), (12018, 1))
        self.assertEqual(h.get('F22_RECOVERY_GO_AROUND'), 0)

    def test_ils_support_selection_and_power_guard(self):
        h = recovery_fixture()
        actions(h, (12039, 2), (12041, 0))
        self.assertEqual(h.get('F22_NAV_SOURCE_TEXT'), 'ILS/NAV')
        self.assertEqual(h.get('F22_ILS_SUPPORT_SOURCE'), 0)
        actions(h, (12041, 1))
        self.assertEqual(h.get('F22_NAV_SOURCE_TEXT'), 'ILS/TCN')
        actions(h, (12041, 2))
        self.assertEqual(h.get('F22_ILS_SUPPORT_SOURCE'), 1)
        h.seed({'MAIN_POWER':0})
        actions(h, (12041, 0))
        self.assertEqual(h.get('F22_ILS_SUPPORT_SOURCE'), 1)

    def test_suspended_map_continues_inbound_instead_of_turning_back(self):
        h = Host()
        h.seed({'F22_INS_READY':1,'F22_NAV_SOURCE':0,'F22_NAV_REFERENCE':0,
                'HUD_FPM_VALID':1,'MAIN_POWER':1,'F22_PROCEDURE_SUSPENDED':1})
        h.execute('''local guide=dofile(LockOn_Options.script_path..'Systems/Nav_Guidance.lua')
            local function get(k)return get_param_handle(k):get()end
            local function put(k,v)get_param_handle(k):set(v)end
            local rx={powered=function()return false end,ils=function()end,range=function()end}
            guide(get,put,{heading=0,track=0,gs=100},
                {bearing=math.pi,distance=100,course=0,cross=0,along=3100,length=3000,waypoint={id=4}},rx)''')
        self.assertAlmostEqual(h.get('F22_NAV_STEER_TRACK'), 0)
        self.assertEqual(h.get('F22_NAV_STEER_VALID'), 1)

    def test_ils_localizer_is_independent_of_support_pointer_and_distance(self):
        from test_received_navigation import receiver
        h = receiver()
        h.seed({'F22_INS_READY':1,'F22_ILS_SUPPORT_SOURCE':0,'F22_NAV_COURSE_SCHEMA':1,
                'F22_NAV_COURSE_SET':1,'F22_ILS_COURSE_FREQ_KHZ':110300,
                'F22_NAV_COURSE_TRUE':30,'F22_ILS_LOC':.6*math.radians(1.25)})
        h.execute('''function draw()
            received:update();draw_guidance(read_radio,put_radio,{heading=0,track=0,gs=90},
                {bearing=math.pi/2,distance=3704,course=0,cross=999,waypoint={id=3}},received)
            end;draw()''')
        self.assertEqual(h.get('F22_NAV_DIST_TEXT'), 'W3 2.0NM')
        self.assertAlmostEqual(h.get('F22_NAV_BRG_ROT'), -math.pi/2)
        self.assertAlmostEqual(h.get('F22_NAV_COURSE_ROT'), -math.pi/6)
        self.assertAlmostEqual(h.get('F22_NAV_CDI'), .5)
        self.assertEqual(h.get('F22_NAV_STEER_VALID'), 0)
        self.assertEqual(h.get('HUD_NAV_BUG_VALID'), 0)
        self.assertEqual(h.get('F22_NAV_TO_FROM'), '')
        h.seed({'F22_INS_READY':0});h.env.draw()
        self.assertEqual(h.get('F22_NAV_GUIDANCE_VALID'), 0)
        self.assertEqual(h.get('F22_NAV_CDI_VALID'), 1)
        h.seed({'F22_INS_READY':1,'F22_ILS_LOC_VALID':0});h.env.draw()
        self.assertEqual(h.get('F22_NAV_GUIDANCE_VALID'), 1)
        self.assertEqual(h.get('F22_NAV_CDI_VALID'), 0)
        self.assertEqual(h.get('HUD_ILS_GS_VALID'), 1)

    def test_draft_approach_does_not_modify_flying_plan_and_commits_together(self):
        h = recovery_fixture()
        actions(h, (12001, 1), (12002, 1), (12015, 2), (12016, 3), (12017, 4))
        self.assertEqual(h.get('F22_PLAN_ACTIVE'), 1)
        self.assertEqual(h.get('F22_PROCEDURE_IAF'), 0)
        self.assertEqual(h.get('F22_PLAN_PROCEDURE_IAF'), 2)
        self.assertEqual(h.get('F22_PLAN_PROCEDURE_READY'), 1)
        actions(h, (12039, 2), (12018, 1))
        self.assertEqual(h.get('F22_PLAN_ACTIVE'), 2)
        self.assertEqual(h.get('F22_PROCEDURE_ACTIVE'), 1)
        self.assertEqual(h.get('F22_NAV_SOURCE'), 0)
        self.assertEqual(h.get('HUD_WP_INDEX'), 2)
        # An incomplete alternate cannot replace the flying recovery plan.
        actions(h, (12001, 1), (12018, 1))
        self.assertEqual(h.get('F22_PLAN_ACTIVE'), 2)
        self.assertEqual(h.get('F22_PROCEDURE_ACTIVE'), 1)

    def test_source_change_cancels_incompatible_maneuver_and_withdraws_old_steer(self):
        h = recovery_fixture()
        actions(h, (12026, 1))
        self.assertEqual(h.get('F22_MANEUVER_KIND'), 1)
        h.env.SetCommand(12039, 2)
        self.assertEqual(h.get('F22_NAV_STEER_VALID'), 0)
        self.assertEqual(h.get('HUD_NAV_STEER_VALID'), 0)
        h.update()
        self.assertEqual(h.get('F22_MANEUVER_KIND'), 0)
        actions(h, (12031, 1))
        self.assertEqual(h.get('F22_NAV_SOURCE'), 1)
        self.assertEqual(h.get('F22_MANEUVER_KIND'), 2)
        # Selecting the same source does not cancel the arc.
        actions(h, (12039, 1))
        self.assertEqual(h.get('F22_MANEUVER_KIND'), 2)
        actions(h, (12039, 0))
        self.assertEqual(h.get('F22_MANEUVER_KIND'), 0)

    def test_route_activation_selects_route_and_retires_arc(self):
        h = recovery_fixture()
        actions(h, (12001, 1), (12002, 1), (12031, 1), (12003, 1))
        self.assertEqual(h.get('F22_NAV_SOURCE'), 0)
        self.assertEqual(h.get('F22_PLAN_ACTIVE'), 2)
        self.assertEqual(h.get('F22_MANEUVER_KIND'), 0)

    def test_retuning_arc_station_or_selecting_obs_retires_old_path(self):
        h = recovery_fixture()
        actions(h, (12031, 1))
        h.seed({'F22_TCN_CHANNEL':12})
        h.update()
        self.assertEqual(h.get('F22_MANEUVER_KIND'), 0)
        actions(h, (12026, 1))
        h.seed({'F22_NAV_OBS':1})
        h.update()
        self.assertEqual(h.get('F22_MANEUVER_KIND'), 0)

    def test_browsing_alternate_runway_does_not_move_active_destination(self):
        h = Host()
        h.execute('''local A=dofile(LockOn_Options.script_path..'Systems/Airfield_Navigation.lua')
            local a=A.new({GetTerrainConfig=function()return {[1]={names={en='FIELD'},roadnet='r'}}end,
                getRunwayList=function()return {{edge1x=0,edge1y=0,edge2x=3000,edge2y=0,
                    edge1name='36',edge2name='18'}}end,GetHeight=function()return 0 end})
            local out={};local own={x=-1000,y=0,heading=0,position_valid=true}
            local get=function(k)return k=='MAIN_POWER' and 1 or 10 end
            local put=function(k,v)out[k]=v end
            a:nearest(own);assert(a:activate());a:publish(get,put,own)
            local active=out.F22_DEST_RUNWAY_TEXT
            a:step(0,1,own);a:publish(get,put,own)
            assert(out.F22_APP_RUNWAY_TEXT~=active and out.F22_DEST_RUNWAY_TEXT==active)
            assert(a:activate());a:publish(get,put,own)
            assert(out.F22_DEST_RUNWAY_TEXT==out.F22_APP_RUNWAY_TEXT)
        ''')

    def test_early_missed_keeps_map_route_but_changes_recovery_phase(self):
        h = recovery_fixture()
        actions(h, (12015, 2), (12016, 3), (12017, 4), (12018, 1),
                (12039, 2), (12019, 1))
        self.assertEqual(h.get('F22_NAV_SOURCE'), 0)
        self.assertEqual(h.get('HUD_WP_INDEX'), 2)
        self.assertEqual(h.get('F22_PROCEDURE_GO_AROUND'), 1)
        h.execute('''local r=dofile(LockOn_Options.script_path..'Systems/Recovery_Context.lua')
            assert(not r.update({powered=true,valid=true,gear_down=true,vu=-1,cas=90},sample,put))
            assert(sample('F22_RECOVERY_STATE_TEXT')=='GO AROUND')''')

    def test_curved_path_steering_is_identical_on_hud_map_and_afcs(self):
        h = Host()
        h.seed({'F22_INS_READY':1,'F22_NAV_SOURCE':0,'F22_NAV_REFERENCE':0,
                'HUD_FPM_VALID':1,'MAIN_POWER':1,'F22_AP_CLOCK':10})
        h.execute('''function get(k)return get_param_handle(k):get()end
            function put(k,v)get_param_handle(k):set(v)end
            guide=dofile(LockOn_Options.script_path..'Systems/Nav_Guidance.lua')
            rx={powered=function()return false end,ils=function()end,range=function()end}
            own={heading=0,track=0,gs=100,map_heading=math.pi/2}
            s={bearing=0,distance=1000,course=0,cross=100,waypoint={id=2}}
            guide(get,put,own,s,rx,1,{valid=true,track=.1,text='HOLD TURN OUT'})
            publication=dofile(LockOn_Options.script_path..'Systems/Nav_Publication.lua').new(get,put)
            publication.publish()''')
        self.assertAlmostEqual(h.get('HUD_NAV_STEER_ERROR'), .1)
        self.assertAlmostEqual(h.get('F22_NAV_STEER_ROT'), math.pi/2-.1)
        self.assertAlmostEqual(h.get('F22_NAV_SNAPSHOT_1_TRACK'), .1)
        self.assertEqual(h.get('F22_NAV_CDI_VALID'), 0)
        # Bearing still points at the fix, not the commanded turn.
        self.assertAlmostEqual(h.get('F22_NAV_BRG_ROT'), math.pi/2)
        h.execute("guide(get,put,own,s,rx,1,{valid=false,text='MANEUVER DATA LOST'});publication.publish()")
        self.assertEqual(h.get('HUD_NAV_STEER_VALID'), 0)
        self.assertEqual(h.get('F22_NAV_SNAPSHOT_0_VALID'), 0)

    def test_source_request_rejects_invalid_values_and_power_off(self):
        h = recovery_fixture()
        for value in [-1, 4, .5, float('nan')]:
            actions(h, (12039, value))
            self.assertEqual(h.get('F22_NAV_SOURCE'), 0)
        h.seed({'MAIN_POWER':0})
        h.env.SetCommand(12039, 2)
        self.assertEqual(h.get('F22_NAV_SOURCE'), 0)

    def test_ils_course_requires_entry_and_retuning_retires_its_association(self):
        from test_received_navigation import receiver
        from navigation_ports import avionics_sensors
        h=receiver();avionics_sensors(h)
        h.load('Systems/Flight_Guidance.lua');h.env.post_initialize()
        h.seed({'MAIN_POWER':1,'F22_NAV_REFERENCE':0,'F22_NAV_SOURCE':2})
        h.update()
        h.execute('''function draw()
            received:update();draw_guidance(read_radio,put_radio,
                {heading=math.rad(220),track=math.rad(220),gs=90},nil,received)
            end;draw()''')
        self.assertEqual(h.get('F22_NAV_CDI_VALID'),0)
        self.assertEqual(h.get('F22_ILS_COURSE_TEXT'),'SET INBD COURSE')
        self.assertEqual(h.get('HUD_ILS_GS_VALID'),1)
        h.env.SetCommand(10949,220);h.update();h.env.draw()
        self.assertEqual(h.get('F22_ILS_COURSE_VALID'),1)
        self.assertAlmostEqual(h.get('F22_NAV_COURSE_ROT'),0)
        self.assertEqual(h.get('F22_NAV_CDI_VALID'),1)
        old_frequency=h.get('F22_ILS_FREQ_KHZ')
        new_frequency=109100 if old_frequency!=109100 else 110300
        h.env.SetCommand(10947,new_frequency);h.update()
        self.assertEqual(h.get('F22_ILS_COURSE_VALID'),0)
        # Retuning invalidates the ILS association without erasing the entered number.
        self.assertEqual(h.get('F22_NAV_COURSE_SET'),1)
        self.assertEqual(h.get('F22_NAV_COURSE_TRUE'),220)
        h.env.SetCommand(10947,old_frequency);h.update();h.env.draw()
        self.assertEqual(h.get('F22_NAV_CDI_VALID'),0)
        # North is a valid deliberately entered course, never an implicit default.
        h.env.SetCommand(10949,0);h.update();h.env.draw()
        self.assertEqual(h.get('F22_NAV_CDI_VALID'),1)

    def test_glideslope_labels_describe_aircraft_position_and_fail_independently(self):
        from test_received_navigation import receiver
        h=receiver()
        for raw,text,sign in [(.6*math.radians(.35),'ABOVE GS',-1),
                              (-.6*math.radians(.35),'BELOW GS',1),(0,'ON GS',0)]:
            h.seed({'F22_ILS_GS':raw});h.env.consume_radio()
            self.assertEqual(h.get('F22_ILS_GS_TEXT'),text)
            self.assertAlmostEqual(h.get('HUD_ILS_GS'),sign*.5)
        h.seed({'F22_ILS_GS_VALID':0});h.env.consume_radio()
        self.assertEqual(h.get('F22_ILS_GS_TEXT'),'NO GS')
        self.assertEqual(h.get('HUD_ILS_GS_VALID'),0)
        self.assertEqual(h.get('HUD_ILS_LOC_VALID'),1)

    def test_hud_glideslope_reference_does_not_move_with_attitude_or_fpm(self):
        from test_hud_ground_designation import hud, shown
        h=Host();nodes=hud(h)
        h.seed({'HUD_POWER':1,'HUD_ILS_DISPLAY_ENABLE':1,'HUD_ILS_GS_VALID':1,
                'HUD_FPM_VALID':0,'HUD_ROLL':1,'HUD_FPM_Y_SLOPE':.1})
        diamond=nodes['HUD_GLIDESLOPE_DIAMOND']
        self.assertTrue(shown(h,nodes,diamond['name']))
        current=diamond
        while current:
            parameters=list(current['element_params'].values()) if current['element_params'] else []
            self.assertNotIn('HUD_ROLL',parameters)
            self.assertNotIn('HUD_FPM_Y_SLOPE',parameters)
            current=nodes.get(current['parent_element'])
        h.seed({'HUD_ILS_GS_VALID':0})
        self.assertFalse(shown(h,nodes,diamond['name']))


if __name__ == '__main__':
    unittest.main()
