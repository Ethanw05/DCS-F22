"""User-specified pilot intents through the real radar, CM and MFD owners."""
import unittest
from host import Host
from test_radar_source_contract import observation, current_frame
from test_radar_hat import ground_host, hat_host, press
from test_hotas_task_controls import joined_weapon_host
from test_cm_lifecycle import CMHost


def radar():
    h = Host()
    c = h.load('Systems/Radar_Computer.lua').new()
    c.power, c.clock, c.cursor_range = True, 10, 20000
    c.update(c, 0, h.lua.table_from([observation(h, 42, 0), observation(h, 84, 20)]), 0)
    p = h.load('Systems/Radar_Pilot_Control.lua')
    return h, c, p


class PilotLayoutOwners(unittest.TestCase):
    def test_short_designation_bugs_without_acquisition_in_rws_or_tws(self):
        for mode in ('RWS', 'TWS', 'SAM'):
            h, c, p = radar()
            c.command(c, mode.lower())
            self.assertTrue(p.bug(c))
            selected = c.selected
            self.assertEqual(c.tracks[selected].native_id, 42)
            self.assertTrue(c.tracks[selected].designated)
            self.assertFalse(c.acquire)
            self.assertIsNone(c.acquire_id)
            self.assertTrue(p.bug(c))
            self.assertEqual(c.selected, selected)
            self.assertFalse(c.acquire)

    def test_stt_uses_selected_file_even_when_cursor_is_over_another(self):
        h, c, p = radar()
        p.bug(c)
        selected = c.selected
        c.cursor_az = .3490658504
        p.stt_selected(c)
        self.assertTrue(c.acquire)
        self.assertEqual(c.acquire_id, selected)

    def test_stt_without_selection_or_with_stale_selection_never_uses_cursor(self):
        h, c, p = radar()
        p.stt_selected(c)
        self.assertFalse(c.acquire)
        p.bug(c)
        c.clock = 40
        p.stt_selected(c)
        self.assertFalse(c.acquire)

    def test_undesignate_retains_acm_but_return_search_restores_prior_search(self):
        h, c, p = radar()
        c.command(c, 'tws')
        c.command(c, 'boresight')
        c.selected, c.acquire, c.acquire_id, c.locked = 1, True, 1, True
        c.command(c, 'undesignate')
        self.assertEqual(c.mode, 'BORE')
        c.selected, c.acquire, c.acquire_id, c.locked = 1, True, 1, True
        p.return_search(c)
        self.assertEqual((c.mode, c.return_mode, c.search_mode), ('TWS', 'TWS', 'TWS'))
        self.assertIsNone(c.selected)
        self.assertIsNone(c.acquire_id)
        self.assertFalse(c.acquire)
        self.assertFalse(c.locked)

    def test_priority_step_retires_previous_acquisition(self):
        h, c, p = radar()
        p.bug(c)
        old = c.selected
        c.acquire, c.acquire_id, c.locked = True, old, True
        self.assertTrue(p.next_track(c))
        self.assertNotEqual(c.selected, old)
        self.assertFalse(c.acquire)
        self.assertFalse(c.locked)
        self.assertIsNone(c.acquire_id)

    def test_reject_selected_preserves_secondary_designation_and_measured_files(self):
        h, c, p = radar()
        ids = {t.native_id: key for key, t in c.tracks.items()}
        c.selected, c.secondary = ids[42], ids[84]
        for t in c.tracks.values(): t.designated = True
        c.acquire, c.acquire_id, c.locked = True, ids[42], True
        p.reject_selected(c)
        self.assertEqual(c.selected, ids[84])
        self.assertFalse(c.tracks[ids[42]].designated)
        self.assertTrue(c.tracks[ids[84]].designated)
        self.assertEqual(len(list(c.tracks.keys())), 2)
        self.assertFalse(c.acquire)
        self.assertIsNone(c.acquire_id)

    def test_rejected_file_remains_visible_without_instant_acm_reacquisition(self):
        h, c, p = radar()
        c.command(c, 'boresight')
        o = observation(h, 42, 0)
        o.range, o.north = 5000, 5000
        c.update(c, 0, h.lua.table_from([o]), 1)
        self.assertTrue(c.acquire)
        p.reject_selected(c)
        c.update(c, 0, h.lua.table_from([o]), 1)
        self.assertFalse(c.acquire)
        self.assertIsNotNone(c.source(c, 42))
        p.reset_rejections(c)
        c.update(c, 0, h.lua.table_from([o]), 1)
        self.assertTrue(c.acquire)

    def test_ground_return_search_stops_tracking_without_deleting_coordinate(self):
        h = ground_host()
        g = h.env.ground
        g.model.mode, g.selected_id, g.track_requested = 3, 42, True
        h.seed({'F22_AG_DESIGNATION_VALID': 1, 'F22_AG_DESIGNATION_SEQUENCE': 8})
        g.command(g, 'return_search', 1, True, 10)
        self.assertEqual(g.model.mode, 2)
        self.assertFalse(g.track_requested)
        self.assertIsNone(g.selected_id)
        self.assertEqual(h.get('F22_AG_DESIGNATION_VALID'), 1)
        self.assertEqual(h.get('F22_AG_DESIGNATION_SEQUENCE'), 8)
        g.command(g, 'undesignate', 1, True, 10)
        self.assertEqual(h.get('F22_AG_DESIGNATION_VALID'), 0)

    def test_tms_soft_bug_and_stt_use_system_command_path(self):
        h = hat_host()
        current_frame(h, 10.1, 4)
        h.seed({'F22A_01_N': 20 * 1852})  # Target under the initial 20-NM cursor.
        h.env.radar_update()
        press(h, 10700)
        h.env.radar_update()
        self.assertGreater(h.get('F22_RADAR_SELECTED_ID'), 0)
        self.assertEqual(h.get('F22_ACM_MODE'), 0)
        self.assertEqual(h.get('F22_AESA_CONTROL_FC_TARGET'), 0)
        h.env.SetCommand(10700, 16.375)
        for _ in range(40): h.update()
        self.assertEqual(h.get('F22_AESA_CONTROL_FC_TARGET'), 0)
        h.env.SetCommand(10700, 16.25)
        h.env.radar_update()
        h.env.radar_update()  # The next mailbox publication carries the new acquire request.
        self.assertEqual(h.get('F22_AESA_CONTROL_FC_TARGET'), 42)
        # Native acquisition is requested, never fabricated as a confirmed lock.
        self.assertEqual(h.get('F22_RADAR_STT_VALID'), 0)
        press(h, 10702)
        h.env.radar_update()
        self.assertEqual(h.get('F22_AESA_CONTROL_FC_TARGET'), 0)

    def test_cms_previous_next_choose_normal_bank_and_stop_actual_execution(self):
        h = CMHost()
        h.execute('''ew_command=SetCommand;ew_update=update
function dispatch_action(owner,command,value)
 if owner==devices.EW_SYSTEM then ew_command(command,value) end
end''')
        h.load('Systems/Combat_System.lua')
        h.env.post_initialize()
        press(h, 10711)
        self.assertEqual(h.get('F22_CM_NORMAL_BANK'), 10)
        self.assertEqual(h.get('F22_CM_PROGRAM_SELECTED'), 1)
        self.assertEqual(h.env.calls, 0)
        press(h, 10709)
        self.assertEqual(h.get('F22_CM_NORMAL_BANK'), 1)
        press(h, 10708)
        h.env.ew_update()
        self.assertGreater(h.env.calls, 0)
        before = h.env.calls
        press(h, 10709)
        self.assertEqual(h.get('F22_CM_NORMAL_BANK'), 2)
        press(h, 10710)
        for _ in range(10): h.env.ew_update()
        self.assertEqual(h.env.calls, before)
        self.assertEqual(h.get('F22_CM_PROGRAM_RUNNING'), 0)

    def test_tms_iff_intents_reach_existing_provider_in_air_and_ground(self):
        h = hat_host()
        for ground in (False, True):
            if ground:
                press(h, 10732)
                h.env.radar_update()
            press(h, 10703)
            self.assertEqual(h.get('F22_RADAR_IFF_REQUEST'), 1)
            self.assertEqual(h.get('F22_RADAR_IFF_ON'), 0)  # Host has no native reply.
            h.env.SetCommand(10703, 16.375)
            for _ in range(30): h.update()
            h.env.SetCommand(10703, 16.25)
            self.assertEqual(h.get('F22_RADAR_IFF_REQUEST'), 2)
            if ground: self.assertEqual(h.get('F22_AG_INTERLEAVE'), 0)

    def test_aa_stores_buttons_select_weapon_through_combat_and_weapon_owners(self):
        h = joined_weapon_host()
        h.execute('''weapon_dispatch=dispatch_action;combat_command=SetCommand
ui=dofile(LockOn_Options.script_path..'Systems/MFD_Controller.lua').new(get_param_handle,
 function(owner,command,value)
  if owner=='COMBAT_SYSTEM' then combat_command(command,value)
  elseif owner=='WEAPON_SYSTEM' then weapon_command(command,value) end
 end,function()end)
ui:update(true,false)''')
        for button, mode in ((1, 5), (2, 3), (3, 2)):
            h.env.ui.button(h.env.ui, 3, button, True)
            h.env.ui.button(h.env.ui, 3, button, False)
            self.assertEqual(h.get('HUD_MODE'), mode)
            self.assertEqual(h.env.launches, 0)

    def test_aim9_acm_is_entered_from_radar_setup_then_tms_selects_patterns(self):
        h = hat_host()
        press(h, 10729)
        h.env.radar_update()
        self.assertEqual(h.get('F22_ACM_MODE'), 0)
        h.execute('''combat_command=SetCommand
ui=dofile(LockOn_Options.script_path..'Systems/MFD_Controller.lua').new(get_param_handle,
 function(owner,command,value)
  if owner=='RADAR_COMPUTER' then radar_command(command,value)
  elseif owner=='COMBAT_SYSTEM' then combat_command(command,value) end
 end,function()end)
ui:update(true,false)
ui:button(4,10,true);ui:button(4,10,false)
ui:button(4,4,true);ui:button(4,4,false)''')
        h.env.radar_update()
        self.assertEqual(h.get('F22_ACM_MODE'), 2)
        press(h, 10701)
        h.env.radar_update()
        self.assertEqual(h.get('F22_ACM_MODE'), 3)
        press(h, 10702)
        h.env.radar_update()
        self.assertEqual(h.get('F22_ACM_MODE'), 2)


if __name__ == '__main__':
    unittest.main()
