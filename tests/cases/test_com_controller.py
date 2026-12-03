"""Three-channel intent/UI owner: independent native result and malformed-input requirements."""
import unittest
from host import Host


def controller():
    h=Host(); h.seed({'MAIN_POWER':1}); h.load('Systems/COM_Controller.lua'); h.env.post_initialize()
    return h


def result(h, time=0, sequence=2, generation=1, ptt=1):
    h.seed({'F22_COM_RESULT_SEQUENCE':sequence,'F22_COM_RESULT_GENERATION':generation,
            'F22_COM_RESULT_TIME':time,'F22_COM_NATIVE_READY':1,'F22_COM_DIRECT_PTT_AVAILABLE':ptt,
            'F22_COM_INTERCOM_LINK_KNOWN':1,'F22_COM_INTERCOM_LINK_ID':1})
    for i,hz in enumerate((305000000,127500000,251000000),1):
        h.seed({f'F22_COM{i}_TUNED_HZ':hz,f'F22_COM{i}_NOMINAL_HZ':hz,f'F22_COM{i}_ACTUAL_ON':1,f'F22_COM{i}_READBACK_VALID':1,f'F22_COM{i}_ACTUAL_VOLUME':.8})


class ComController(unittest.TestCase):
    def test_atc_retune_is_adopted_but_pending_manual_entry_is_not_overwritten(self):
        h=controller(); result(h); h.update()
        h.seed({'F22_COM1_NOMINAL_HZ':132550000, 'F22_COM1_TUNED_HZ':132550000})
        h.update()
        self.assertEqual(h.get('F22_COM1_REQUEST_HZ'),132550000)
        self.assertEqual(h.get('F22_COM1_UI_HZ'),132550000)
        h.env.SetCommand(11461,327000); h.update()
        self.assertEqual(h.get('F22_COM1_REQUEST_HZ'),327000000)
        h.seed({'F22_COM1_NOMINAL_HZ':327000000,'F22_COM1_TUNED_HZ':327000000}); h.update()
        self.assertEqual(h.get('F22_COM1_UI_HZ'),327000000)

    def test_three_independent_channels_and_no_native_operations_in_lua(self):
        h=controller(); h.update()
        self.assertEqual(h.get('F22_COM_REQUEST_VALID'),1)
        for i,hz in enumerate((305000000,127500000,251000000),1):
            self.assertEqual(h.get(f'F22_COM{i}_REQUEST_HZ'),hz)
            self.assertEqual(h.get(f'F22_COM{i}_UI_VALID'),0)
        h.env.SetCommand(11460,3); h.env.SetCommand(11461,260000); h.update()
        self.assertEqual(h.get('F22_COM3_REQUEST_HZ'),260000000)
        self.assertEqual(h.get('F22_COM1_REQUEST_HZ'),305000000)
        self.assertEqual(h.get('F22_COM3_UI_HZ'),0)
        self.assertEqual(len(h.state.actions),0)

    def test_readback_is_achieved_frequency_and_expires(self):
        h=controller(); result(h); h.update()
        h.env.SetCommand(11461,306000); h.update()
        self.assertEqual(h.get('F22_COM1_REQUEST_HZ'),306000000)
        self.assertEqual(h.get('F22_COM1_UI_HZ'),305000000)
        h.state.time=.201; h.update()
        self.assertEqual(h.get('F22_COM_UI_VALID'),0)
        self.assertEqual(h.get('F22_COM1_UI_HZ'),0)

    def test_ptt_press_repeat_release_single_edge(self):
        h=controller(); result(h); h.update()
        for _ in range(4):h.env.SetCommand(11467,1)
        h.update(); self.assertEqual(h.get('F22_COM_PTT_SEQUENCE'),1)
        self.assertEqual(h.get('F22_COM_REQUEST_PTT'),1)
        h.env.SetCommand(11467,0);h.update()
        self.assertEqual(h.get('F22_COM_REQUEST_PTT'),0)
        h.env.SetCommand(11467,1);h.update()
        self.assertEqual(h.get('F22_COM_PTT_SEQUENCE'),2)

    def test_power_restoration_cannot_rekey_a_held_switch(self):
        h=controller();result(h);h.update();h.env.SetCommand(11467,1);h.update()
        h.seed({'MAIN_POWER':0});h.update();h.env.SetCommand(11467,1)
        h.seed({'MAIN_POWER':1});h.update();h.env.SetCommand(11467,1);h.update()
        self.assertEqual(h.get('F22_COM_REQUEST_PTT'),0)
        h.env.SetCommand(11467,0);h.env.SetCommand(11467,1);h.update()
        self.assertEqual(h.get('F22_COM_REQUEST_PTT'),1)

    def test_tune_select_off_and_stale_result_retire_hold(self):
        for command,value in [(11461,306000),(11460,2),(11463,0),(11468,1)]:
            h=controller();result(h);h.update();h.env.SetCommand(11467,1);h.update()
            h.env.SetCommand(command,value);h.update()
            self.assertEqual(h.get('F22_COM_REQUEST_PTT'),0)
            h.env.SetCommand(11467,1);h.update()
            self.assertEqual(h.get('F22_COM_REQUEST_PTT'),0)

    def test_malformed_domain_inputs_cannot_mutate_any_channel(self):
        h=controller();h.update()
        for cmd,value in [(None,1),(11460,4),(11460,1.5),(11461,170000),(11461,305001),
                          (11461,float('nan')),(11464,-1),(11464,1.1),(11467,'1'),(11463,2)]:
            h.env.SetCommand(cmd,value)
        h.update();self.assertEqual(h.get('F22_COM_REQUEST_SELECTED'),1)
        self.assertEqual(h.get('F22_COM1_REQUEST_HZ'),305000000)
        self.assertEqual(h.get('F22_COM1_REQUEST_ON'),1)
        self.assertEqual(h.get('F22_COM1_REQUEST_VOLUME'),.8)

    def test_presets_are_per_channel_bounded_and_recall_cancels_ptt(self):
        h=controller();h.env.SetCommand(11461,306000);h.env.SetCommand(11465,20)
        h.env.SetCommand(11461,307000);h.env.SetCommand(11462,20);h.update()
        self.assertEqual(h.get('F22_COM1_REQUEST_HZ'),306000000)
        h.env.SetCommand(11460,2);h.env.SetCommand(11462,20);h.update()
        self.assertEqual(h.get('F22_COM2_REQUEST_HZ'),127500000)
        h.env.SetCommand(11462,21);h.update();self.assertEqual(h.get('F22_COM2_PRESET'),20)

    def test_result_generation_odd_marker_and_nonfinite_data_rejected(self):
        for changes in [{'F22_COM_RESULT_GENERATION':2},{'F22_COM_RESULT_SEQUENCE':3},
                        {'F22_COM_RESULT_TIME':float('nan')},{'F22_COM_NATIVE_READY':0}]:
            h=controller();result(h);h.seed(changes);h.update()
            self.assertEqual(h.get('F22_COM_UI_VALID'),0)
        h=controller();result(h);h.seed({'F22_COM2_TUNED_HZ':float('nan')});h.update()
        self.assertEqual(h.get('F22_COM2_UI_VALID'),0)
        self.assertEqual(h.get('F22_COM1_UI_VALID'),1)

    def test_clock_reset_new_generation_retires_old_native_readback(self):
        h=controller();h.state.time=1;result(h,time=1);h.update()
        h.env.SetCommand(11467,1);h.update();h.state.time=.5;h.update()
        self.assertEqual(h.get('F22_COM_REQUEST_GENERATION'),2)
        self.assertEqual(h.get('F22_COM_REQUEST_PTT'),0)
        self.assertEqual(h.get('F22_COM_UI_VALID'),0)

    def test_config_generation_is_monotonic_and_does_not_wrap(self):
        h=Host();m=h.load('Systems/COM_Lifecycle.lua')
        self.assertEqual(m.begin('GEN'),1);self.assertEqual(m.begin('GEN'),2)
        h.seed({'GEN':4294967295});self.assertEqual(m.begin('GEN'),0)
        self.assertEqual(m.begin('GEN'),0)

    def test_invalid_clock_withdraws_ui_and_release_keeps_no_transmit_intent(self):
        h=controller();result(h);h.update();h.env.SetCommand(11467,1);h.update()
        h.state.time=float('nan');h.update()
        self.assertEqual(h.get('F22_COM_REQUEST_VALID'),0)
        self.assertEqual(h.get('F22_COM_UI_VALID'),0)
        self.assertEqual(h.get('F22_COM_REQUEST_PTT'),0)
        for i in range(1,4):self.assertEqual(h.get(f'F22_COM{i}_UI_VALID'),0)

    def test_observed_detuning_keeps_raw_frequency_and_qualified_nominal_ui_separate(self):
        h=controller();result(h)
        for offset,valid in [(-1001,0),(-1000,1),(461,1),(1000,1),(1001,0),(25000,0)]:
            h.seed({'F22_COM1_TUNED_HZ':305000000+offset})
            h.update()
            self.assertEqual(h.get('F22_COM1_UI_VALID'),valid)
            self.assertEqual(h.get('F22_COM1_UI_HZ'),305000000 if valid else 0)
            self.assertEqual(h.get('F22_COM1_TUNED_HZ'),305000000+offset)
        h.seed({'F22_COM1_TUNED_HZ':305000461,'F22_COM1_NOMINAL_HZ':305000461})
        h.update();self.assertEqual(h.get('F22_COM1_UI_VALID'),0)

    def test_native_config_schedules_native_receiver_without_lua_update_owner(self):
        for i in range(1,4):
            h=Host()
            h.execute("ranges={};local dev=GetSelf();function dev:push_frequency_range(a,b,c) ranges[#ranges+1]={a,b,c} end")
            h.load(f'Systems/COM{i}_Native.lua')
            self.assertEqual(h.state.period,.02)
            self.assertEqual(h.env.frequency_accuracy,1000)
            self.assertEqual(h.get(f'F22_COM{i}_GENERATION'),1)
            self.assertEqual(len(h.env.ranges),2)
            self.assertIsNone(h.env.update)
            self.assertEqual(len(h.state.actions),0)

    def test_encoded_physical_menu_next_and_selection_have_one_edge_per_press(self):
        h=controller();h.update()
        for _ in range(3):h.env.SetCommand(11466,35.375)
        h.update();self.assertEqual(h.get('F22_COM_MENU_SEQUENCE'),1)
        h.env.SetCommand(11466,35.25);h.env.SetCommand(11466,35.375);h.update()
        self.assertEqual(h.get('F22_COM_MENU_SEQUENCE'),2)
        for command,selected in [(11471,3),(11469,1),(11470,2)]:
            h.env.SetCommand(command,35.375);h.env.SetCommand(command,35.25);h.update()
            self.assertEqual(h.get('F22_COM_REQUEST_SELECTED'),selected)
        for _ in range(3):h.env.SetCommand(11468,35.375)
        h.update();self.assertEqual(h.get('F22_COM_REQUEST_SELECTED'),3)
        h.env.SetCommand(11468,35.25);h.env.SetCommand(11468,35.375);h.update()
        self.assertEqual(h.get('F22_COM_REQUEST_SELECTED'),1)

    def test_switch_release_while_unpowered_does_not_replay_a_menu(self):
        h=controller();h.env.SetCommand(11466,35.375);h.update()
        h.seed({'MAIN_POWER':0});h.env.SetCommand(11466,35.25);h.update()
        h.seed({'MAIN_POWER':1});h.update();self.assertEqual(h.get('F22_COM_MENU_SEQUENCE'),1)
        h.env.SetCommand(11466,35.375);h.update();self.assertEqual(h.get('F22_COM_MENU_SEQUENCE'),2)


if __name__=='__main__':unittest.main()
