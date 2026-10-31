"""Adopted closure/azimuth search through actual Lua and native owners."""
import math
import unittest
from host import Host
from test_radar_source_contract import system_host, current_frame, observation
from test_radar_interleave import OwnerBridge
from test_radar_track_buttons import controller_host
from test_radar_pilot_presentation import page_host, visible


def motion(h, now, vn=100):
    h.seed(dict(EFM_HUD_KINEMATICS_VALID=1, EFM_PHYSICAL_WORLD_CLOCK_KIND=2,
                EFM_PHYSICAL_WORLD_STAMP=now, EFM_HUD_VN=vn, EFM_HUD_VU=0, EFM_HUD_VE=0))


def vsr_host():
    h=system_host();current_frame(h,10);motion(h,10)
    h.env.SetCommand(10655,1);h.update()
    return h


class RadarVSR(unittest.TestCase):
    def test_closure_axis_uses_measured_relative_velocity_not_range(self):
        h=vsr_host()
        self.assertEqual(h.get('F22_RADAR_MODE_CODE'),11)
        self.assertEqual(h.get('F22_RADAR_VSR_READY'),1)
        self.assertEqual(h.get('F22_RADAR_DRAWN_COUNT'),1)
        expected=50*1.943844492
        self.assertAlmostEqual(h.get('F22_SCOPE_01_Y'),-.58+1.28*(expected+600)/2400)
        self.assertAlmostEqual(h.get('F22_SCOPE_01_X'),0)
        # Identical measured motion at another distance stays on the same velocity row.
        h.seed({'F22A_01_N':40000});h.update()
        self.assertAlmostEqual(h.get('F22_SCOPE_01_Y'),-.58+1.28*(expected+600)/2400)
        h.env.SetCommand(10618,1);h.update()
        self.assertAlmostEqual(h.get('F22_RADAR_SELECTED_CLOSURE_KTS'),expected)
        self.assertEqual(h.get('F22_TWS_ACTIVE'),0)
        self.assertEqual(h.get('F22_AESA_CONTROL_TARGET'),0)

    def test_scales_cursor_and_bezel_are_velocity_controls(self):
        h=vsr_host()
        self.assertEqual(h.get('F22_AESA_CONTROL_RANGE'),260*1852)
        h.env.SetCommand(10607,1);h.update() # Range-up becomes closure span-up in VSR.
        self.assertEqual(h.get('F22_RADAR_VSR_MAX_KTS'),3600)
        self.assertEqual(h.get('F22_AESA_CONTROL_RANGE'),260*1852)
        h.env.SetCommand(90,1);h.update()
        self.assertAlmostEqual(h.get('F22_RADAR_VSR_CURSOR_KTS'),120)
        h.env.SetCommand(10624,1);h.update()
        self.assertEqual(h.get('F22_RADAR_VSR_MAX_KTS'),1800)
        self.assertEqual(h.get('F22_RADAR_EXPANDED'),1)
        h.env.SetCommand(10624,1);h.update()
        self.assertEqual(h.get('F22_RADAR_VSR_MAX_KTS'),3600)
        self.assertEqual(h.get('F22_RADAR_EXPANDED'),0)
        b=controller_host();b.execute("computer.velocity_view=dofile(LockOn_Options.script_path..'Systems/Radar_Velocity_View.lua').new()")
        b.execute('controller:button(4,15,true);controller:button(4,15,false)')
        self.assertEqual(b.get('F22_MFD_PMFD_KEY_11'),'VSR')
        b.execute('controller:button(4,11,true)')
        self.assertEqual(b.env.computer.mode,'VSR')

    def test_missing_or_stale_own_motion_cannot_display_or_acquire(self):
        for fault in ('kinematics','world_age','world_kind','velocity','physical_age'):
            h=vsr_host();h.env.SetCommand(10618,1);h.update()
            patch={'kinematics':{'EFM_HUD_KINEMATICS_VALID':0},
                'world_age':{'EFM_PHYSICAL_WORLD_STAMP':9},
                'world_kind':{'EFM_PHYSICAL_WORLD_CLOCK_KIND':1},
                'velocity':{'EFM_HUD_VN':float('nan')},
                'physical_age':{'EFM_PHYSICAL_STAMP':9}}[fault]
            h.seed(patch);h.env.SetCommand(10606,1);h.update()
            self.assertEqual(h.get('F22_RADAR_VSR_READY'),0,fault)
            self.assertEqual(h.get('F22_RADAR_DRAWN_COUNT'),0,fault)
            self.assertEqual(h.get('F22_AESA_CONTROL_FC_TARGET'),0,fault)
            self.assertEqual(h.get('F22_RADAR_SELECTED_VALID'),0,fault)

    def test_new_physical_generation_retires_pending_acquisition(self):
        h=vsr_host();h.env.SetCommand(10618,1);h.env.SetCommand(10606,1);h.update()
        h.seed({'EFM_PHYSICAL_GENERATION':2});h.update()
        self.assertEqual(h.get('F22_AESA_CONTROL_FC_TARGET'),0)
        self.assertEqual(h.get('F22_RADAR_SELECTED_VALID'),0)
        self.assertEqual(h.get('F22_RADAR_STT_VALID'),0)

    def test_target_velocity_loss_stale_source_and_cancel_never_gain_stt(self):
        for fault in ('velocity','association','filter','age'):
            h=vsr_host();h.env.SetCommand(10618,1);h.env.SetCommand(10606,1);h.update()
            patch={'velocity':{'F22A_01_VELOCITY_VALID':0},
                   'association':{'F22A_01_ASSOCIATION_VALID':0},
                   'filter':{'F22A_01_FILTER_VALID':0},
                   'age':{'F22A_01_TIME':8.9}}[fault]
            if fault=='age':
                current_frame(h,11.1,4);motion(h,11.1);patch={'F22A_01_TIME':10}
            h.seed(patch);h.update()
            self.assertEqual(h.get('F22_AESA_CONTROL_FC_TARGET'),0,fault)
            self.assertEqual(h.get('F22_RADAR_STT_VALID'),0,fault)
            self.assertEqual(h.get('F22_RADAR_DRAWN_COUNT'),0,fault)

    def test_velocity_hit_test_distinguishes_same_azimuth_and_range(self):
        h=Host();c=h.load('Systems/Radar_Computer.lua').new()
        view=h.load('Systems/Radar_Velocity_View.lua').new();c.velocity_view=view
        c.clock,c.power=10,True;c.command(c,'vsr')
        first,second=observation(h,42,0),observation(h,84,0)
        first.vn,second.vn=50,-200
        c.update(c,0,h.lua.table_from([first,second]),1,True)
        pose=h.lua.table_from(dict(north=0,altitude=5000,east=0,heading=0,pitch=0,roll=0,time=10))
        own=h.lua.table_from(dict(vn=100,vu=0,ve=0,valid=True))
        c.geometry(c,h.load('Systems/Radar_Display.lua'),pose);view.refresh(view,c,pose,own,10)
        view.cursor=300*1.943844492;c.cursor_az=0;c.command(c,'designate')
        self.assertEqual(c.tracks[c.acquire_id].native_id,84)
        self.assertTrue(c.acquire);self.assertFalse(c.locked)

    def test_anonymous_legacy_reports_do_not_create_competing_lua_association(self):
        h=Host();c=h.load('Systems/Radar_Computer.lua').new();c.power,c.clock=True,10
        for source in (None,1):
            o=observation(h);o.measurement_source=1;o.native_id=source
            c.update(c,0,h.lua.table_from([o]),1,True)
            self.assertEqual(len(list(c.tracks.values())),0)
        first,second=observation(h,42,0),observation(h,84,0)
        c.update(c,0,h.lua.table_from([first,second]),1,True)
        self.assertEqual(len(list(c.tracks.values())),2)
        c.update(c,0,h.lua.table_from([second]),1,True)
        self.assertIsNone(c.source(c,42));self.assertIsNotNone(c.source(c,84))

    def test_velocity_page_hides_polar_overlays_and_retains_typed_labels(self):
        h,records=page_host()
        h.seed(dict(MFD_OPACITY=1,TEST_PMFD_PAGE=1,F22_AG_RADAR_PAGE=0,F22_RADAR_VSR_ACTIVE=1,
            F22_RADAR_VSR_READY=0,F22_TSD_NAV_VALID=1,F22_RDR_LAR_VISIBLE=1))
        for name in ('POLAR','WAYPOINT','DLZ'):
            self.assertFalse(visible(h,records,'TEST_F22_RDR_'+name),name)
        self.assertTrue(visible(h,records,'TEST_F22_RDR_VELOCITY'))
        self.assertTrue(visible(h,records,'TEST_F22_RDR_VELOCITY_UNAVAILABLE'))
        h.seed({'F22_RADAR_VSR_READY':1})
        self.assertFalse(visible(h,records,'TEST_F22_RDR_VELOCITY_UNAVAILABLE'))
        h.seed({'F22_RADAR_VSR_ACTIVE':0})
        self.assertFalse(visible(h,records,'TEST_F22_RDR_VELOCITY'))
        self.assertTrue(visible(h,records,'TEST_F22_RDR_POLAR'))

    def test_actual_native_collection_velocity_acquisition_and_return(self):
        h=system_host();bridge=OwnerBridge()
        try:
            h.env.SetCommand(10655,1)
            for tick in range(101):
                now=tick*.02;motion(h,now);bridge.step(h,now)
            self.assertGreater(h.get('F22_RADAR_DRAWN_COUNT'),0)
            self.assertEqual(h.get('F22_RADAR_MODE_CODE'),11)
            h.env.SetCommand(10618,1);h.env.SetCommand(10606,1)
            for tick in range(101,135):
                now=tick*.02;motion(h,now);bridge.step(h,now)
            self.assertEqual(h.get('F22_RADAR_STT_VALID'),1)
            self.assertEqual(h.get('F22_RADAR_VSR_ACTIVE'),0)
            h.env.SetCommand(10609,1);motion(h,2.7);bridge.step(h,2.7)
            self.assertEqual(h.get('F22_RADAR_MODE_CODE'),11)
            self.assertEqual(h.get('F22_RADAR_VSR_ACTIVE'),1)
            self.assertEqual(h.get('F22_AESA_CONTROL_FC_TARGET'),0)
            bridge.advance_source_epoch();motion(h,2.72);bridge.step(h,2.72)
            motion(h,2.74);bridge.step(h,2.74)
            self.assertEqual(h.get('F22_RADAR_SELECTED_VALID'),0)
        finally:bridge.close()


if __name__=='__main__':unittest.main()
