"""Adopted SAM workflow through actual pilot, Lua and native radar owners."""
import unittest
from host import Host
from test_radar_source_contract import observation, system_host, current_frame
from test_radar_track_buttons import controller_host
from test_radar_interleave import OwnerBridge, sources


class RadarSAM(unittest.TestCase):
    def computer(self):
        h=Host();c=h.load('Systems/Radar_Computer.lua').new()
        c.clock,c.power=10,True
        c.update(c,0,h.lua.table_from([observation(h,42,0),observation(h,84,20)]),1,True)
        c.command(c,'sam');c.cursor_range=20000;c.cursor_az=0
        return h,c

    def test_first_designation_prioritizes_one_file_second_requests_stt(self):
        h,c=self.computer()
        c.command(c,'designate')
        self.assertEqual(c.mode,'SAM');self.assertEqual(c.search_mode,'SAM')
        self.assertFalse(c.acquire);self.assertFalse(c.locked)
        selected=c.tracks[c.selected]
        self.assertEqual(selected.native_id,42)
        self.assertTrue(selected.designated)
        self.assertIsNone(c.secondary)
        self.assertIsNotNone(c.search_plan(c,h.lua.table()))
        c.command(c,'secondary');self.assertIsNone(c.secondary)
        c.command(c,'designate')
        self.assertTrue(c.acquire);self.assertEqual(c.acquire_id,c.selected)
        self.assertFalse(c.locked) # Actual fresh native acquisition must still complete.
        c.command(c,'undesignate')
        self.assertEqual(c.mode,'SAM');self.assertIsNone(c.selected);self.assertFalse(c.acquire)

    def test_search_scale_target_changes_and_epoch_reset_do_not_invent_lock(self):
        h,c=self.computer();c.command(c,'designate')
        original=c.selected
        c.command(c,'range_down')
        self.assertEqual(c.selected,original)
        c.command(c,'next_track')
        self.assertNotEqual(c.selected,original)
        self.assertFalse(c.tracks[original].designated)
        c.command(c,'designate')
        self.assertFalse(c.acquire)
        self.assertEqual(sum(bool(t.designated) for t in c.tracks.values()),1)
        c.reset(c)
        self.assertEqual(c.mode,'SAM');self.assertIsNone(c.selected);self.assertFalse(c.acquire)
        c.command(c,'toggle');self.assertEqual(c.mode,'TWS')
        c.command(c,'toggle');self.assertEqual(c.mode,'RWS')

    def test_actual_bezel_entry_and_encoded_device_command(self):
        h=controller_host()
        self.assertEqual(h.get('F22_MFD_PMFD_KEY_10'),'SETUP')
        h.execute('controller:button(4,10,true);controller:button(4,10,false)')
        self.assertEqual(h.get('F22_MFD_PMFD_KEY_10'),'SAM')
        h.execute('controller:button(4,10,true)')
        self.assertEqual(h.env.computer.mode,'SAM')
        h=system_host();current_frame(h,10);h.update()
        h.env.SetCommand(10654,14.375);h.update()
        self.assertEqual(h.get('F22_RADAR_MODE_CODE'),10)
        self.assertEqual(h.get('F22_RADAR_SAM_SELECTED'),1)
        h.env.SetCommand(10654,14.25);h.update()
        self.assertEqual(h.get('F22_RADAR_MODE_CODE'),10)

    def test_saved_hotas_tms_short_edges_keep_the_same_sam_owner(self):
        h=system_host();current_frame(h,10);h.update()
        h.env.SetCommand(10654,1);h.env.SetCommand(10618,1);h.update()
        h.execute("""
            radar_command,radar_update=SetCommand,update
            dispatch_action=function(device,command,value)
                if device==14 then radar_command(command,value) end
            end
            dofile(LockOn_Options.script_path..'Systems/Combat_System.lua')
            post_initialize();update()
            combat_command=SetCommand
            SetCommand,update=radar_command,radar_update
        """)
        h.env.combat_command(10700,1);h.update()
        self.assertEqual(h.get('F22_RADAR_MODE_CODE'),10)
        self.assertGreater(h.get('F22_AESA_PRIORITY_01'),0)
        self.assertEqual(h.get('F22_AESA_CONTROL_FC_TARGET'),0)
        h.env.combat_command(10700,1);h.update()
        self.assertEqual(h.get('F22_RADAR_MODE_CODE'),10)
        h.env.combat_command(10700,0);h.update()
        self.assertEqual(h.get('F22_RADAR_MODE_CODE'),10)
        self.assertGreater(h.get('F22_AESA_PRIORITY_01'),0)
        self.assertEqual(h.get('F22_RADAR_STT_VALID'),0)
        h.env.combat_command(10702,1);h.update()
        self.assertGreater(h.get('F22_AESA_PRIORITY_01'),0)
        h.env.combat_command(10702,0);h.update()
        self.assertEqual(h.get('F22_RADAR_MODE_CODE'),10)
        self.assertEqual(h.get('F22_AESA_PRIORITY_01'),0)

    def test_native_search_continues_while_single_track_revisits_then_stt(self):
        h=system_host();bridge=OwnerBridge()
        try:
            h.env.SetCommand(10654,1)
            for tick in range(50): bridge.step(h,tick*.02)
            initial=set(sources(h));self.assertTrue(initial)
            h.env.SetCommand(10618,1);h.env.SetCommand(10606,1)
            bridge.step(h,1)
            selected=h.get('F22_AESA_PRIORITY_01');self.assertIn(selected,initial)
            first_search=h.get('F22_AESA_SEARCH_DWELLS')
            for tick in range(51,301):
                bridge.step(h,tick*.02)
                self.assertEqual(h.get('F22_AESA_CONTROL_FC_TARGET'),0)
                self.assertEqual(h.get('F22_AESA_CONTROL_TARGET'),0)
                self.assertEqual(h.get('F22_TWS_ACTIVE'),0)
                self.assertEqual(h.get('F22_RADAR_STT_VALID'),0)
            self.assertEqual(h.get('F22_RADAR_MODE_CODE'),10)
            self.assertGreater(h.get('F22_AESA_SEARCH_DWELLS'),first_search)
            self.assertGreater(h.get('F22_AESA_TRACK_DWELLS'),0)
            self.assertTrue(set(sources(h))-initial,'New object must enter after SAM designation')
            self.assertLess(sources(h)[selected],.5,'Selected source requires actual fresh revisit')
            h.env.SetCommand(10606,1)
            for tick in range(301,335): bridge.step(h,tick*.02)
            self.assertEqual(h.get('F22_RADAR_STT_VALID'),1)
            self.assertEqual(h.get('F22_RADAR_MODE_CODE'),5)
            h.env.SetCommand(10609,1);bridge.step(h,6.7)
            self.assertEqual(h.get('F22_RADAR_STT_VALID'),0)
            self.assertEqual(h.get('F22_RADAR_MODE_CODE'),10)
            self.assertEqual(h.get('F22_AESA_PRIORITY_01'),0)
            h.env.SetCommand(10618,1);h.env.SetCommand(10606,1)
            bridge.advance_source_epoch();bridge.step(h,6.72);bridge.step(h,6.74)
            self.assertEqual(h.get('F22_AESA_PRIORITY_01'),0)
            self.assertEqual(h.get('F22_RADAR_SELECTED_VALID'),0)
            h.seed({'MAIN_POWER':0});bridge.step(h,6.76)
            self.assertEqual(h.get('F22_AESA_REQUEST'),0)
        finally: bridge.close()


if __name__=='__main__':unittest.main()
