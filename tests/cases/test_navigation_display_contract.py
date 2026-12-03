"""Actual LCD declarations and bezel routing, evaluated without a DCS renderer."""
import unittest
from host import Host
from test_hud_ground_designation import shown
from test_ufc_presentation import cockpit


def display(path, parameter, prefix):
    h = Host()
    h.execute('function SetScale()end;function GetScale()return 1 end;'
              'function MakeMaterial(path,color)return path or color end;'
              'function MakeFont(name)return name end;MILLYRADIANS=1;FOV=1;'
              'h_clip_relations={REWRITE_LEVEL=1,INCREASE_IF_LEVEL=2,COMPARE=3}')
    original = h.env.dofile
    h.env.dofile = lambda p: None if str(p) == 'common/elements_defs.lua' else original(p)
    h.load(path)(parameter, prefix)
    h.seed({'MFD_OPACITY': 1, parameter: 1})
    return h, {e['name']: e for _, e in h.state.elements.items() if e['added']}


class NavigationDisplayContract(unittest.TestCase):
    def test_nav_readbacks_follow_display_power_and_page_selection(self):
        h, nodes = display('MFD_COMMON/nav_page.lua', 'LMFD_HSI_PAGE', 'NAV_TEST')
        h.seed({'F22_NAV_DESIGNATION_ACTIVE': 1, 'LMFD_HSI_PAGE_DATA': 0})
        labels = [e for e in nodes.values() if e['element_params']
                  and e['element_params'][1] == 'F22_NAV_DESIGNATION_ELEV_TEXT']
        self.assertEqual(len(labels), 2)
        self.assertEqual(sum(shown(h, nodes, e['name']) for e in labels), 1)
        h.seed({'LMFD_HSI_PAGE_DATA': 1})
        self.assertEqual(sum(shown(h, nodes, e['name']) for e in labels), 1)
        self.assertTrue(any(e['value'] == 'ELEV MSL' for e in nodes.values()))
        for parameter in ['MFD_OPACITY', 'LMFD_HSI_PAGE']:
            h.seed({parameter: 0})
            self.assertFalse(any(shown(h, nodes, e['name']) for e in labels))
            h.seed({parameter: 1})

    def test_stores_source_labels_are_exclusive_and_power_gated(self):
        h, nodes = display('MFD_COMMON/stores_page.lua', 'CMFD_SMS_PAGE', 'SMS_TEST')
        h.seed({'F22_SMS_AA_CONTEXT': 0, 'HUD_AG_SUBMODE': 3, 'F22_SMS_UI_PAGE': 3})
        pp = next(e for e in nodes.values() if e['formats'] and e['formats'][1] == 'PP %.0f')
        too = next(e for e in nodes.values() if e['value'] == 'TOO')
        for mode in [0, 1, 2]:
            h.seed({'F22_SMS_MISSION_MODE': mode})
            self.assertEqual(shown(h, nodes, pp['name']), mode == 2)
            self.assertEqual(shown(h, nodes, too['name']), mode == 1)
        h.seed({'MFD_OPACITY': 0})
        self.assertFalse(shown(h, nodes, pp['name']))
        self.assertFalse(shown(h, nodes, too['name']))

    def test_all_bezels_use_retained_designation_and_clear_selection_on_power_loss(self):
        h = Host()
        h.execute('''
            sent={}
            ui=dofile(LockOn_Options.script_path..'Systems/MFD_Controller.lua').new(
                get_param_handle,function(owner,command,value)
                    sent[#sent+1]={owner,command,value}
                end,function()end)
            ui:update(true)
        ''')
        h.seed({'MAIN_POWER': 1, 'F22_NAV_DESIGNATED': 0, 'F22_NAV_DESIGNATION_ACTIVE': 1,
                'F22_NAV_SOURCE': 0})
        for index, panel in enumerate(['LMFD', 'RMFD', 'CMFD', 'PMFD'], 1):
            h.execute(f'ui:select({index},7);ui:publish();sent={{}};'
                      f'ui:button({index},10,true);ui:button({index},10,false)')
            self.assertEqual(h.get('F22_MFD_' + panel + '_KEY_10'), 'UNDESG')
            sent = list(h.env.sent.values())
            self.assertTrue(any(row[1] == 'NAV_SYSTEM' and row[2] == 10842 and row[3] == 1 for row in sent))
        h.execute('ui:update(false)')
        for panel in ['LMFD', 'RMFD', 'CMFD', 'PMFD']:
            for key in range(1, 21):
                self.assertEqual(h.get(f'F22_MFD_{panel}_KEY_{key}'), '')
                self.assertEqual(h.get(f'F22_MFD_{panel}_SEL_{key}'), 0)

    def test_quality_page_distinguishes_available_receiver_from_coasting_solution(self):
        h = cockpit()
        h.execute('''
            values.F22_INS_ESTIMATE_VALID=1;values.F22_INS_COASTING=1
            values.F22_GPS_OBSERVATION_VALID=0;values.F22_GPS_OBSERVATION_AGE=20
            c:open('NAV QUALITY',true)
            assert(values.F22_UFC_ROW_1=='POS INS COAST')
            assert(values.F22_UFC_ROW_3=='GPS SIM LOST 20 S')
            values.F22_GPS_OBSERVATION_VALID=1;c:update(.05)
            assert(values.F22_UFC_ROW_1=='POS INS COAST')
            assert(values.F22_UFC_ROW_3=='GPS SIM AVAILABLE')
            values.F22_INS_ESTIMATE_VALID=0;c:update(.05)
            assert(values.F22_UFC_ROW_1=='POSITION UNAVAILABLE')
        ''')


if __name__ == '__main__':
    unittest.main()
