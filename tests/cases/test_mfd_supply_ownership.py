"""R-NAV-002/011: actual writer order and qualified supply/presentation chain."""
import unittest
from navigation_ports import altitude_host, seed_physical
from test_radar_pilot_presentation import page_host, visible


class MfdSupplyOwnership(unittest.TestCase):
    def test_avionics_cannot_erase_any_selected_engine_page(self):
        h,_=altitude_host()
        h.load('Systems/Avionics.lua')
        h.execute("routing=dofile(LockOn_Options.script_path..'Systems/Display_Routing.lua');controller=dofile(LockOn_Options.script_path..'Systems/MFD_Controller.lua').new(get_param_handle,function() end,function() end);controller:update(true)")
        for panel in range(1,5):
            h.execute(f'controller:select({panel},routing.pages.eng)')
        for order in ['controller:update(true);update()', 'update();controller:update(true)']:
            h.execute(order)
            for name in ['LMFD','RMFD','CMFD','PMFD']:
                self.assertEqual(h.get(name+'_ENG_PAGE'),1,name)

    def test_actual_supply_chain_preserves_selection_across_limited_apu(self):
        h,_=altitude_host()
        h.load('Systems/MFD_System.lua')
        h.update()
        self.assertEqual(h.get('LMFD_HSI_PAGE'),1)
        h.seed({'MAIN_POWER':0,'APU_RPM_STATE':2})
        h.update()
        self.assertEqual(h.get('LMFD_ENG_PAGE'),1)
        self.assertEqual(h.get('F22_LMFD_FORMAT'),7)
        self.assertEqual(h.get('F22_LMFD_PRESENTED_FORMAT'),8)
        for name in ['RMFD','CMFD','PMFD']:
            self.assertEqual(h.get(name+'_BLANK_PAGE'),1)
        h.seed({'MAIN_POWER':1});h.update()
        self.assertEqual(h.get('LMFD_HSI_PAGE'),1)
        self.assertEqual(h.get('LMFD_ENG_PAGE'),0)
        self.assertEqual(h.get('F22_MFD_LIMITED_SUPPLY'),0)

    def test_bezel_indicators_blank_and_page_selection_survives_power_loss(self):
        h, _ = altitude_host()
        h.load('Systems/MFD_System.lua')
        for command in (10073, 10103, 10123, 11213):
            h.env.SetCommand(command, 1)
        panels = ('LMFD', 'RMFD', 'CMFD', 'PMFD')
        for main, battery, apu in ((1, 1, 0), (0, 0, 0), (0, 1, 2), (1, 1, 0)):
            h.seed(dict(MAIN_POWER=main, BATTERY_POWER=battery, APU_RPM_STATE=apu))
            h.update()
            self.assertEqual(h.get('F22_MFD_CONTROLS_ENABLED'), main)
            for panel in panels:
                self.assertEqual(h.get(f'F22_{panel}_FORMAT'), 0, panel)
                self.assertEqual(h.get(f'F22_MFD_{panel}_KEY_13'), 'MENU' if main else '', panel)
                self.assertEqual(h.get(f'F22_MFD_{panel}_SEL_13'), main, panel)

    def test_outline_and_focus_lines_have_direct_visibility_gates(self):
        panels = (('LMFD', 'MFD_LEFT', 3), ('RMFD', 'MFD_RIGHT', 4),
                  ('CMFD', 'MFD_CENTER', 5), ('PMFD', 'PMFD_CENTER', 2))
        for panel, folder, focus in panels:
            h, _ = page_host()
            h.load('MFD_COMMON/bezel.lua')(panel)
            h.load(f'{folder}/sensor_control.lua')
            records = {r.name: r for _, r in h.state.elements.items() if r.added and r.name}
            outline = f'F22_BEZEL_{panel}_SEL_13_1'
            corner = f'F22_SCS_{focus}_CORNER_1'
            h.seed({'MFD_OPACITY': .18, 'F22_MFD_CONTROLS_ENABLED': 1, 'F22_SOI': focus,
                    f'F22_MFD_{panel}_SEL_13': 1})
            self.assertTrue(visible(h, records, outline), panel)
            self.assertTrue(visible(h, records, corner), panel)

            h.seed({'MFD_OPACITY': 0})
            for name in (outline, corner):
                self.assertFalse(visible(h, {name: records[name]}, name), name)

            h.seed({'MFD_OPACITY': .18, 'F22_MFD_CONTROLS_ENABLED': 0})
            self.assertFalse(visible(h, records, corner), panel)
            h.seed({'F22_MFD_CONTROLS_ENABLED': 1, 'F22_SOI': 1})
            self.assertFalse(visible(h, records, corner), panel)

    def test_stale_or_malformed_supply_withdraws_presentation(self):
        h,_=altitude_host();h.load('Systems/MFD_System.lua')
        for key,value in [('EFM_PHYSICAL_VALID',0),('F22_AP_CLOCK',3),('MAIN_POWER','1')]:
            seed_physical(h);h.seed({key:value});h.update()
            for name in ['LMFD','RMFD','CMFD','PMFD']:
                self.assertEqual(h.get('F22_'+name+'_PRESENTED_FORMAT'),-1,(key,name))
        seed_physical(h);h.update()
        self.assertEqual(h.get('F22_LMFD_PRESENTED_FORMAT'),7)

    def test_limited_supply_accepts_no_forwarded_bezel_request(self):
        h,_=altitude_host()
        h.execute("controller=dofile(LockOn_Options.script_path..'Systems/MFD_Controller.lua').new(get_param_handle,function(d,c,v) dispatch_action(nil,c,v) end,function() end);controller:update(false,true);controller:button(1,1,true)")
        self.assertEqual(len(h.state.actions),0)


if __name__=='__main__':
    unittest.main()
