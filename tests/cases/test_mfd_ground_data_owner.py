"""Saved DATA and bezel inputs share the real ground radar control owner."""
import unittest

from test_ground_radar_packets import ground_host
from test_ground_radar_workflow import tick, command


def owners():
    h = ground_host()
    h.seed({'HUD_MODE': 7, 'MAIN_POWER': 1})
    tick(h)
    h.execute("""
        data_inputs=0
        routing=dofile(LockOn_Options.script_path..'Systems/Display_Routing.lua')
        local commands=dofile(LockOn_Options.script_path..'Systems/Radar_Commands.lua')
        local reverse={};for name,id in pairs(commands)do reverse[id]=name end
        controller=dofile(LockOn_Options.script_path..'Systems/MFD_Controller.lua').new(
            get_param_handle,function(device,id,value)
                if device=='RADAR_COMPUTER' then
                    if id==10640 and value==1 then data_inputs=data_inputs+1 end
                    ground:command(reverse[id],value,true,10)
                end
            end,function()end)
        controller:update(true)
    """)
    return h


class MFDGroundDataOwner(unittest.TestCase):
    def test_publish_and_update_do_not_revoke_saved_data_toggle(self):
        h = owners()
        command(h, 'data')
        for _ in range(10):
            tick(h)
            h.execute('controller:update(true);controller:publish()')
        self.assertEqual(h.get('F22_AG_DATA'), 1)
        self.assertEqual(h.env.data_inputs, 0)
        command(h, 'declutter')
        tick(h)
        self.assertEqual(h.get('F22_AG_DECLUTTER'), 1)

    def test_data_bezel_and_return_issue_only_one_control_edge(self):
        h = owners()
        h.execute('controller:button(4,15,true);controller:button(4,15,false);controller:button(4,11,true);controller:button(4,11,false)')
        tick(h)
        self.assertEqual(h.get('F22_AG_DATA'), 1)
        self.assertEqual(h.env.data_inputs, 1)
        for _ in range(10):
            h.execute('controller:update(true)')
        self.assertEqual(h.env.data_inputs, 1)
        h.execute('controller:button(4,12,true);controller:button(4,12,false)')
        tick(h)
        self.assertEqual(h.get('F22_AG_DATA'), 0)
        self.assertEqual(h.env.data_inputs, 2)

    def test_leaving_one_panel_does_not_cancel_other_data_panel(self):
        h = owners()
        h.execute('controller:select(1,routing.pages.tsd);'
                  'controller:button(1,5,true);controller:button(1,5,false);controller:button(1,11,true);controller:button(1,11,false)')
        tick(h)
        h.execute('controller:button(4,15,true);controller:button(4,15,false);controller:button(4,11,true);controller:button(4,11,false)')
        tick(h)
        self.assertEqual(h.env.data_inputs, 1)
        h.execute('controller:button(4,12,true);controller:button(4,12,false)')
        tick(h)
        self.assertEqual(h.get('F22_AG_DATA'), 1)
        h.execute('controller:select(1,routing.pages.nav)')
        tick(h)
        self.assertEqual(h.get('F22_AG_DATA'), 0)
        self.assertEqual(h.env.data_inputs, 2)

    def test_power_refresh_does_not_generate_radar_toggle(self):
        h = owners()
        command(h, 'data')
        tick(h)
        h.execute('controller:update(false);controller:update(true);controller:publish()')
        tick(h)
        self.assertEqual(h.env.data_inputs, 0)
        self.assertEqual(h.get('F22_AG_DATA'), 1)


if __name__ == '__main__':
    unittest.main()
