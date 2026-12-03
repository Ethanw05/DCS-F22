"""R-NAV-005 rebuilt for native COM: one request route, physical bindings preserved."""
import unittest
from host import Host


def cockpit():
    h=Host();h.seed({'MAIN_POWER':1})
    h.load('Systems/ICP_System.lua');h.env.post_initialize()
    return h


def actions(h):
    return [(row['command'],row['value']) for _,row in h.state.actions.items()]


class CniMenuDisposition(unittest.TestCase):
    def test_com1_selects_one_owned_channel_without_opening_or_keying(self):
        h=cockpit();h.env.SetCommand(3001,1);h.env.SetCommand(3001,1)
        self.assertEqual(h.get('F22_UFC_PAGE'),'COM1')
        self.assertEqual(actions(h),[(11460,1)])
        self.assertIn('FREQ ---',h.get('F22_UFC_ROW_1'))

    def test_menu_has_one_native_request_per_press_and_no_global_duplicate(self):
        h=cockpit();h.env.SetCommand(10041,1);h.env.SetCommand(10052,1)
        self.assertEqual(h.get('F22_UFC_PAGE'),'COM SETUP')
        h.env.SetCommand(3008,1);h.env.SetCommand(3008,1)
        self.assertEqual(sum(c==11466 and v==1 for c,v in actions(h)),1)
        self.assertNotIn(179,[c for c,v in actions(h)])
        self.assertNotIn(11467,[c for c,v in actions(h)])
        h.env.SetCommand(3008,0);h.env.SetCommand(3008,1)
        self.assertEqual(h.get('F22_UFC_PAGE'),'COM MENU')
        self.assertEqual(sum(c==11466 and v==1 for c,v in actions(h)),1)
        self.assertEqual(sum(c==11472 and v==1 for c,v in actions(h)),1)

    def test_com2_and_third_channel_accessible_through_existing_icp_controls(self):
        h=cockpit();h.env.SetCommand(10042,1)
        self.assertEqual(h.get('F22_UFC_PAGE'),'COM2')
        h.env.SetCommand(10052,1);h.env.SetCommand(10049,1)
        self.assertIn((11460,3),actions(h))
        h.env.SetCommand(10052,1)
        self.assertEqual(h.get('F22_UFC_PAGE'),'COM3')

    def test_saved_keyboard_aliases_remain_down_only_impulses(self):
        h=cockpit();h.env.SetCommand(10041,1);h.env.SetCommand(10041,1)
        self.assertEqual(h.get('F22_UFC_PAGE'),'')
        self.assertEqual(actions(h),[(11460,1)])

    def test_encoded_cockpit_press_release_preserves_mouse_ownership(self):
        h=cockpit();device=h.env.devices.ICP_SYSTEM
        h.env.SetCommand(3001,device+.375);h.env.SetCommand(3001,device+.25)
        self.assertEqual(h.get('F22_UFC_PAGE'),'COM1')
        self.assertEqual(actions(h),[(11460,1)])

    def test_power_loss_and_restart_do_not_replay_menu_or_ptt(self):
        h=cockpit();h.env.SetCommand(10041,1)
        h.seed({'MAIN_POWER':0});h.update();h.env.SetCommand(3008,1)
        h.seed({'MAIN_POWER':1});h.update();h.env.post_initialize();h.update()
        self.assertEqual(h.get('F22_UFC_PAGE'),'')
        self.assertEqual(actions(h),[(11460,1)])

    def test_malformed_events_do_not_open_or_request_radio(self):
        for command,value in [(10041,float('nan')),(10041,float('inf')),(10041,'1'),
                              (float('nan'),1),(None,1),(10041.5,1),(900000,1)]:
            h=cockpit();h.env.SetCommand(command,value);h.update()
            self.assertEqual(h.get('F22_UFC_PAGE'),'');self.assertEqual(actions(h),[])


if __name__=='__main__':unittest.main()
