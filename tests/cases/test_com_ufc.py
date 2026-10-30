"""Actual ICP and COM owners, from digits through request and independent native result."""
import unittest
from host import Host
from test_com_controller import result


class Cockpit:
    def __init__(self):
        self.h=h=Host();h.seed({'MAIN_POWER':1})
        h.load('Systems/COM_Controller.lua');h.env.post_initialize()
        self.com_command=h.env.SetCommand;self.com_update=h.env.update
        result(h);self.com_update()
        h.load('Systems/ICP_System.lua');h.env.post_initialize()
        self.icp=h.env.SetCommand;self.icp_update=h.env.update;self.trace=[]
        def dispatch(owner,command,value):
            self.trace.append((owner,command,value))
            if owner==h.env.devices.COM_SYSTEM:self.com_command(command,value)
        h.env.dispatch_action=dispatch
    def click(self,command):
        self.icp(command,1);self.icp(command,0)
    def enter(self,option,text):
        self.click(3007+option)
        for digit in text:self.click(3027 if digit=='0' else 3016+int(digit))
        self.click(3007+option)


class ComUfc(unittest.TestCase):
    def test_frequency_submission_changes_request_once_and_waits_for_native_achievement(self):
        c=Cockpit();c.click(3001);c.enter(1,'306000');c.com_update();c.icp_update()
        self.assertEqual(c.h.get('F22_COM1_REQUEST_HZ'),306000000)
        self.assertEqual(c.h.get('F22_COM1_UI_HZ'),305000000)
        self.assertEqual(sum(command==11461 for _,command,_ in c.trace),1)
        self.assertNotEqual(c.h.get('F22_UFC_SCRATCH'),'ENTERED')
        result(c.h,sequence=4);c.h.seed({'F22_COM1_TUNED_HZ':306000011,'F22_COM1_NOMINAL_HZ':306000000});c.com_update();c.icp_update()
        self.assertEqual(c.h.get('F22_UFC_SCRATCH'),'ENTERED')
        self.assertIn('306.000',c.h.get('F22_UFC_ROW_1'))

    def test_invalid_frequency_has_no_native_or_controller_tune_request(self):
        for digits in ['170000','305001','999999']:
            c=Cockpit();c.click(3001);c.enter(1,digits);c.com_update()
            self.assertEqual(c.h.get('F22_COM1_REQUEST_HZ'),305000000)
            self.assertEqual(sum(command==11461 for _,command,_ in c.trace),0)

    def test_volume_and_radio_power_use_actual_native_readback(self):
        c=Cockpit();c.click(3001);c.enter(3,'50');c.com_update();c.icp_update()
        self.assertEqual(c.h.get('F22_COM1_REQUEST_VOLUME'),.5)
        self.assertIn('80%',c.h.get('F22_UFC_ROW_3'))
        result(c.h,sequence=4);c.h.seed({'F22_COM1_ACTUAL_VOLUME':.5});c.com_update();c.icp_update()
        self.assertIn('50%',c.h.get('F22_UFC_ROW_3'))
        c.click(3009);c.com_update();c.icp_update()
        self.assertEqual(c.h.get('F22_COM1_REQUEST_ON'),0)
        self.assertEqual(c.h.get('F22_UFC_ROW_2'),'RADIO ON')
        result(c.h,sequence=6);c.h.seed({'F22_COM1_ACTUAL_ON':0});c.com_update();c.icp_update()
        self.assertEqual(c.h.get('F22_UFC_ROW_2'),'RADIO OFF')

    def test_controller_loss_cannot_leave_an_unexpired_frequency_on_the_page(self):
        c=Cockpit();c.click(3001);c.com_update();c.icp_update()
        self.assertIn('305.000',c.h.get('F22_UFC_ROW_1'))
        c.h.state.time=.3;c.icp_update()
        self.assertIn('FREQ ---',c.h.get('F22_UFC_ROW_1'))
        self.assertEqual(c.h.get('F22_UFC_ROW_4'),'PTT UNAVAILABLE')

    def test_malformed_readback_never_reaches_native_text_formatter(self):
        c=Cockpit();c.click(3001)
        c.h.seed({'F22_COM1_UI_HZ':float('nan'),'F22_COM1_UI_VOLUME':float('nan'),'F22_COM1_UI_VALID':1})
        c.icp_update();self.assertIn('FREQ ---',c.h.get('F22_UFC_ROW_1'))
        self.assertEqual(c.h.get('F22_UFC_ROW_3'),'VOLUME ---')


if __name__=='__main__':unittest.main()
