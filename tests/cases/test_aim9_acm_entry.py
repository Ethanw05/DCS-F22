"""Sidewinder selection must expose the actual radar ACM controls immediately."""
import unittest

from test_radar_hat import hat_host, press
from test_radar_source_contract import current_frame, selected_host


def attach_combat(h):
    h.execute('''
radar_command=SetCommand;radar_update=update
function dispatch_action(device,command,value)
 if device==4 and command==10800 then get_param_handle('HUD_MODE'):set(value)
 elseif device==14 then radar_command(command,value) end
end
''')
    h.load('Systems/Combat_System.lua')
    h.env.post_initialize()
    h.update()
    return h


class Aim9ACMEntry(unittest.TestCase):
    def test_weapon_hat_enters_boresight_and_hud_tms_controls_all_patterns(self):
        h = hat_host()
        press(h, 10729)
        h.env.radar_update()
        self.assertEqual(h.get('HUD_MODE'), 3)
        self.assertEqual(h.get('F22_ACM_MODE'), 1)
        self.assertEqual(h.get('F22_RADAR_ACM_CONTEXT'), 1)
        press(h, 10704)  # HUD focus, no MFD interaction required.
        for command, pattern in ((10702, 2), (10701, 3), (10700, 1)):
            press(h, command)
            h.env.radar_update()
            self.assertEqual(h.get('F22_ACM_MODE'), pattern)
        self.assertEqual(h.get('F22_RADAR_STT_VALID'), 0)

    def test_external_weapon_mode_and_mode_button_restore_enter_acm(self):
        h = hat_host()
        h.seed({'HUD_MODE': 3})
        h.env.radar_update()
        self.assertEqual(h.get('F22_ACM_MODE'), 1)
        h.update()  # Observe the external weapon selection.
        press(h, 10721)
        h.env.radar_update()
        h.env.SetCommand(10720, 16.375)
        for _ in range(40): h.update()
        h.env.SetCommand(10720, 16.25)
        h.env.radar_update()
        self.assertEqual(h.get('HUD_MODE'), 3)
        self.assertEqual(h.get('F22_ACM_MODE'), 1)

    def test_reselect_sidewinder_recovers_from_search_and_preserves_bvr_return(self):
        h = hat_host()
        h.env.radar_command(10602, 1)  # Save TWS as the BVR search.
        press(h, 10729)
        h.env.radar_update()
        h.env.radar_command(10661, 1)  # Explicitly leave acquisition.
        h.env.radar_update()
        self.assertEqual(h.get('F22_ACM_MODE'), 0)
        press(h, 10729)
        h.env.radar_update()
        self.assertEqual(h.get('F22_ACM_MODE'), 1)
        press(h, 10730)
        h.env.radar_update()
        self.assertEqual(h.get('F22_ACM_MODE'), 0)
        self.assertEqual(h.get('F22_RADAR_MODE_CODE'), 3)  # TWS retained.

    def test_srm_search_does_not_make_next_external_entry_inaccessible(self):
        h = hat_host()
        press(h, 10729); h.env.radar_update()
        h.env.radar_command(10661, 1); h.env.radar_update()
        h.seed({'HUD_MODE': 1}); h.env.radar_update()
        h.seed({'HUD_MODE': 3}); h.env.radar_update()
        self.assertEqual(h.get('F22_ACM_MODE'), 1)

    def test_confirmed_lock_survives_weapon_change_and_pinky_returns_to_boresight(self):
        h = selected_host()
        h.env.SetCommand(10632, 1)
        h.update()
        current_frame(h, 10.2, 6); h.update()
        self.assertEqual(h.get('F22N_RADAR_MODE'), 3)
        selected = h.get('F22_RADAR_SELECTED_ID')
        attach_combat(h)
        press(h, 10729)
        h.env.radar_update()
        self.assertEqual(h.get('F22_RADAR_STT_VALID'), 1)
        self.assertEqual(h.get('F22_RADAR_SELECTED_ID'), selected)
        self.assertEqual(h.get('F22_RADAR_ACM_CONTEXT'), 1)
        press(h, 10714)
        h.env.radar_update()
        self.assertEqual(h.get('F22_RADAR_STT_VALID'), 0)
        self.assertEqual(h.get('F22_ACM_MODE'), 1)

    def test_silent_radar_stays_silent_on_sidewinder_selection(self):
        h = hat_host()
        press(h, 10725); h.env.radar_update()
        self.assertEqual(h.get('RADAR_PWR'), 0)
        press(h, 10729); h.env.radar_update()
        self.assertEqual(h.get('RADAR_PWR'), 0)
        self.assertEqual(h.get('F22_RADAR_STT_VALID'), 0)
        press(h, 10725); h.env.radar_update()
        self.assertEqual(h.get('F22_ACM_MODE'), 1)


if __name__ == '__main__':
    unittest.main()
