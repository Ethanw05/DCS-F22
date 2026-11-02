"""Restore previous controls; keep the actual radar cursor/cone reachable."""
import unittest
from host import Host
from test_radar_pilot_presentation import page_host, visible, array

class Readability(unittest.TestCase):
    def controller(self):
        h=Host()
        h.seed({'HUD_MODE':2,'RADAR_PWR':1,'F22_RADAR_RANGE_NM':40})
        h.execute("c=dofile(LockOn_Options.script_path..'Systems/MFD_Controller.lua').new(get_param_handle,function()end,function()end); c:update(true,false)")
        return h

    def test_previous_default_layout_and_direct_controls(self):
        h=self.controller()
        for name,page in [('LMFD',7),('RMFD',13),('CMFD',6),('PMFD',1)]:
            self.assertEqual(h.get('F22_'+name+'_FORMAT'),page)
            self.assertEqual(h.get('F22_MFD_'+name+'_KEY_13'),'MENU')
        self.assertEqual(h.get('F22_MFD_RMFD_KEY_1'),'PROG')
        self.assertEqual(h.get('F22_MFD_RMFD_KEY_2'),'MODE')
        self.assertEqual(h.get('F22_MFD_PMFD_KEY_11'),'VSR')
        self.assertEqual(h.get('F22_MFD_PMFD_KEY_7'),'RWS/TWS')

    def test_no_duplicate_reference_options_for_any_panel(self):
        h=self.controller()
        controls=h.load('Systems/MFD_Controls.lua')
        get=h.lua.eval('function() return 0 end')
        for page in (0,1,6,7,8,9,10,11,12,13,14):
            for view in range(7):
                for row in controls.for_page(page,view,get).values():
                    self.assertFalse(row.action=='view' and row.value==9)

    def test_real_radar_page_contains_live_cone_and_cursor(self):
        h,records=page_host()
        h.seed({'TEST_PMFD_PAGE':1,'MFD_OPACITY':1,'F22_AG_RADAR_PAGE':0,
                'F22_RADAR_VSR_ACTIVE':0,'F22_RADAR_ZOOM':1,'RADAR_PWR':1,'F22_RADAR_COVERAGE_VALID':1,
                'F22N_RADAR_MODE':1,'F22_RADAR_COVERAGE_ROT':1.0472})
        self.assertTrue(visible(h,records,'TEST_F22_RDR_CURSOR_ICON'))
        self.assertTrue(visible(h,records,'TEST_F22_RDR_COVERAGE_-1'))
        self.assertTrue(visible(h,records,'TEST_F22_RDR_COVERAGE_1'))
        self.assertEqual(array(records['TEST_F22_RDR_CURSOR'].element_params)[:2],
                         ['F22_RADAR_CURSOR_X','F22_RADAR_CURSOR_Y'])
        for record in records.values():
            if record.material and str(record.material).startswith('F22_AA_FONT_'):
                self.assertEqual(record.kind,'ceStringSLine')
        h.seed({'RADAR_PWR':0,'F22_RADAR_COVERAGE_VALID':0})
        self.assertFalse(visible(h,records,'TEST_F22_RDR_CURSOR_ICON'))
        self.assertFalse(visible(h,records,'TEST_F22_RDR_COVERAGE_-1'))

if __name__=='__main__': unittest.main()
