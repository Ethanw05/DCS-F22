"""Observed mission regressions through actual owners; synthetic inputs, no FPS claims."""
import math
import unittest
from host import Host
from test_radar_source_contract import selected_host, current_frame
from test_navigation_parity import navigation_device
import test_planned_threats_flyout as planned
from test_fusion_presentation import picture_host

class LongMissionFeedback(unittest.TestCase):
    def test_expansion_centers_distant_cursor_and_keeps_search_extent(self):
        h = selected_host()
        normal = h.get('F22_RADAR_RANGE_NM')
        for factor in (2,4,8,16,32,1):
            h.env.SetCommand(10624,1); h.update()
            self.assertEqual(h.get('F22_RADAR_ZOOM'),factor)
            self.assertAlmostEqual(h.get('F22_RADAR_RANGE_NM'),normal/factor)
            self.assertEqual(h.get('F22_SCOPE_01_VALID'),1)
            if factor > 1:
                self.assertAlmostEqual(h.get('F22_SCOPE_01_X'),0,places=6)
                self.assertAlmostEqual(h.get('F22_SCOPE_01_Y'),.1,places=6)
                self.assertAlmostEqual(h.get('F22_RADAR_CURSOR_Y'),.1,places=6)
        h.env.SetCommand(10624,1); h.update()
        h.env.SetCommand(10617,1); h.update()
        self.assertEqual(h.get('F22_RADAR_ZOOM'),1)
        self.assertEqual(h.get('F22_RADAR_PAN_Y'),0)

    def test_expansion_prioritizes_visible_cluster_over_nearer_offscreen_files(self):
        h=selected_host();current_frame(h,10.2,6)
        base={k:h.get('F22A_01_'+k) for k in ('VALID','TIME','U','VN','VU','VE',
            'ASSOCIATION_VALID','FILTER_VALID','VELOCITY_VALID','VELOCITY_SIGMA_MPS','RANGE_SIGMA_M','HITS')}
        h.seed({'F22A_01_N':60000})
        for i in range(2,34):
            values=dict(base,ID=100+i,N=10000+i*100,E=i*10)
            if i==33:values.update(N=60600,E=1000)
            h.seed({f'F22A_{i:02d}_'+k:v for k,v in values.items()})
        h.update()
        for _ in range(3):h.env.SetCommand(10624,1);h.update()
        plotted=[h.get(f'F22_SCOPE_{i:02d}_SOURCE') for i in range(1,25)
                 if h.get(f'F22_SCOPE_{i:02d}_VALID')==1]
        self.assertIn(42,plotted)
        self.assertIn(133,plotted)

    def test_ring_indicator_uses_fixed_width_continuous_strips(self):
        from test_radar_pilot_presentation import page_host
        h,records=page_host()
        rings=[r for n,r in records.items() if '_SITE_' in n and '_RING_' in n]
        self.assertEqual(len(rings),32*6)
        for ring in rings:
            self.assertEqual(ring.kind,'ceSimpleLineObject')
            self.assertEqual(len(ring.vertices),24)
            self.assertAlmostEqual(ring.width,.0035*.0932*.95)

    def test_zoom_anchor_is_world_fixed_through_ownship_turn_and_translation(self):
        h = selected_host(); h.env.SetCommand(10624,1); h.update()
        h.sensor('getSelfCoordinates',(1000,5000,2000));h.sensor('getHeading',-.3)
        h.update()
        self.assertAlmostEqual(h.get('F22_SCOPE_01_X'),0,places=6)
        self.assertAlmostEqual(h.get('F22_SCOPE_01_Y'),.1,places=6)
        self.assertEqual(h.get('F22_SCOPE_01_VALID'),1)

    def test_cluster_pick_uses_zoomed_distance_and_cursor_does_not_jump_home(self):
        h=Host(); c=h.load('Systems/Radar_Computer.lua').new()
        h.env.c=c
        h.execute("""c.mode='TWS';c.clock=10;c.zoom_factor=8;c.expand=true
            c.cursor_display_range=c:range()/8;c.cursor_range=100000;c.cursor_az=0
            c.tracks={[1]={id=1,range=100000,az=0,observed=10},
                      [2]={id=2,range=100000,az=.02,observed=10}}
            c:command('designate')""")
        self.assertEqual(c.selected,1)
        c.acquire=False;c.cursor_follow=False;c.cursor_az=.02
        c.command(c,'designate'); self.assertEqual(c.selected,2)
        c.move_cursor(c,.01,0)
        self.assertGreater(c.cursor_range,99000)
        c.cursor_az=.1;c.cursor_follow=False;c.acquire=False;c.selected=None
        c.command(c,'designate');self.assertIsNone(c.selected)

    def test_wingman_radar_metadata_colors_without_iff_authority(self):
        h=selected_host();current_frame(h,10.2,6)
        h.seed({'F22A_01_COALITION_KNOWN':1,'F22A_01_COALITION_AFFILIATION':3})
        h.update()
        self.assertEqual(h.get('F22_SCOPE_01_AFFILIATION'),3)
        self.assertNotEqual(h.get('F22_RADAR_STT_IFF'),1)
        metadata=h.load('Systems/Radar_Contact_Metadata.lua')
        self.assertEqual(metadata.affiliation(3,h.lua.table_from({'affiliation':1})),3)

    def test_donor_membership_survives_newer_nonmember_report_without_changing_iff(self):
        h=Host()
        affiliation,authority=h.execute("""
            local join=dofile(LockOn_Options.script_path..'Systems/Tactical_Track_Join.lua')
            local display=dofile(LockOn_Options.script_path..'Systems/Tactical_Display_Identity.lua')
            local rows={
                {picture_source=1,source=1,time=10,az=0,el=0,display_flight=true,display_affiliation=1},
                {picture_source=1,source=1,time=11,az=0,el=0,display_flight=false,display_affiliation=1}}
            local tracks=join.build({datalink={contacts=rows}},11,{datalink=26},{datalink=8})
            return display.affiliation(tracks[1],11),tracks[1].affiliation
        """)
        self.assertEqual((affiliation,authority),(3,-1))

    def test_nav_radar_route_does_not_change_when_nav_scale_changes(self):
        h=navigation_device()
        h.seed({'F22_RADAR_RANGE_NM':40})
        h.execute("""situation=dofile(LockOn_Options.script_path..'Systems/Tactical_Situation.lua').new(sample,put,get_base_data())
            situation:command(10915)""")
        outputs=[]
        # Existing command range in/out changes NAV page only.
        commands=h.load('Systems/Nav_Commands.lua')
        for _ in range(4):
            h.update();h.execute('situation:update(10,{},true)')
            outputs.append(tuple(h.get('F22_TSD_NAV_LEG_01_'+k) for k in ('VALID','X1','Y1','X2','Y2')))
            h.env.SetCommand(commands.range_in,1)
        self.assertEqual(outputs[0][0],1)
        self.assertTrue(all(o==outputs[0] for o in outputs))
        h.seed({'F22_NAV_STEER_STAMP':8});h.execute('situation:update(10,{},true)')
        self.assertEqual(h.get('F22_TSD_NAV_LEG_01_VALID'),0)

    def test_tws_launch_zone_survives_sensor_focus_and_retires_wrong_solution(self):
        h=Host();h.state.time=10
        for name in ('getHeading','getPitch','getRoll'):h.sensor(name,0)
        h.sensor('getSelfCoordinates',(0,5000,0))
        h.load('Systems/Engagement_System.lua');h.env.post_initialize();current_frame(h,10)
        h.seed({'MAIN_POWER':1,'RADAR_PWR':1,'HUD_MODE':2,'F22_RADAR_MODE_CODE':3,
                'F22_RADAR_WEAPON_TARGET_ID':42,'F22_DLZ_NATIVE_VALID':1,'F22_DLZ_TARGET_ID':42,
                'F22_DLZ_RMIN':1000,'F22_DLZ_RMAX':30000,'F22_DLZ_RTR':15000,'F22_RADAR_RANGE_NM':40})
        for soi in (2,0,1,3):
            h.seed({'F22_SOI':soi});h.update()
            self.assertEqual(h.get('F22_RDR_LAR_VISIBLE'),1,soi)
            self.assertEqual(h.get('F22_RDR_LAR_MAX_VALID'),1)
        h.seed({'F22_DLZ_TARGET_ID':99});h.update()
        self.assertEqual(h.get('F22_RDR_LAR_VISIBLE'),0)

    def test_dead_export_flags_remove_only_that_member(self):
        h=Host()
        h.execute("""live=dofile(LockOn_Options.script_path..'Systems/Live_Threat_Data.lua')
            records={{id=1,group=7,radius=12000,a=0,b=2*math.pi,members={{id=1,name='One'},{id=2,name='Two'}}}}
            objects={{UnitName='One',Position={x=100,z=200},Heading=0,Flags={Dead=true}},
                     {UnitName='Two',Position={x=500,z=200},Heading=0,Flags={Born=true}}}
            function refresh()return live.refresh(records,function(id)return id end,function(id)return objects[id]end)end""")
        rows,_=h.env.refresh();self.assertEqual(len(rows),1);self.assertEqual(rows[1].id,2)
        h.execute('objects[2]=nil');rows,_=h.env.refresh();self.assertEqual(len(rows),0)

    def test_ring_curves_are_bounded_continuous_and_reuse_buffers(self):
        h=Host();g=h.load('Systems/Threat_Ring_Geometry.lua');buffer=h.lua.table()
        for radius in (.02,.3,1,4,20,100):
            for cx,cy in ((0,0),(.8,.7),(-radius+.4,0)):
                count,overflow=g.build(buffer,cx,cy,radius,0,2*math.pi,1.25,-.4)
                self.assertFalse(overflow)
                for i in range(1,count+1):
                    row=buffer[i];self.assertLessEqual(row.count,24)
                    for j in range(1,row.count+1):
                        x,y=row[j][1],row[j][2]
                        self.assertLessEqual(abs(x),.860001)
                        self.assertTrue(-.840001<=y<=.860001)
                        # No spurious chord spanning the ring interior (clipping
                        # points can be at most one polygon chord inside the circle).
                        self.assertLessEqual(abs(math.hypot(x-cx,y-cy)-radius),max(.002,radius*.00031))

    def test_sam_and_donor_use_same_expansion_translation(self):
        h=planned.PlannedThreats().host();planned.PlannedThreats().send(h);h.update()
        x,y=h.get('F22_PLAN_RADAR_01_X'),h.get('F22_PLAN_RADAR_01_Y')
        h.seed({'F22_RADAR_PAN_X':.1,'F22_RADAR_PAN_Y':-.2,'F22_RADAR_ZOOM':2});h.update()
        self.assertAlmostEqual(h.get('F22_PLAN_RADAR_01_X'),x+.1)
        self.assertAlmostEqual(h.get('F22_PLAN_RADAR_01_Y'),y-.2)
        h=picture_host();h.execute('publish(100)');x,y=h.get('F22_TSD_DL_01_X'),h.get('F22_TSD_DL_01_Y')
        h.seed({'F22_RADAR_PAN_X':.1,'F22_RADAR_PAN_Y':.2,'F22_RADAR_ZOOM':2});h.execute('publish(100)')
        self.assertAlmostEqual(h.get('F22_TSD_DL_01_X'),x+.1)
        self.assertAlmostEqual(h.get('F22_TSD_DL_01_Y'),y+.2)

if __name__=='__main__':unittest.main()
