"""Pilot entry and bezel sequences through the actual navigation owners."""
import unittest
from host import Host
from navigation_ports import avionics_sensors
from test_navigation_parity import navigation_device
from test_navigation_display_contract import display
from test_hud_ground_designation import shown


def guidance():
    h = Host()
    avionics_sensors(h)
    h.load('Systems/Flight_Guidance.lua')
    h.env.post_initialize()
    h.seed({'MAIN_POWER': 1, 'F22_NAV_REFERENCE': 0, 'F22_NAV_SOURCE': 1})
    return h


class NavigationWorkflow(unittest.TestCase):
    def test_real_airfield_commands_browse_commit_and_load_only_selected_receiver(self):
        h = navigation_device()
        h.execute('''
            local terrain=require('terrain')
            terrain.GetTerrainConfig=function()return {[1]={names={en='ALPHA'},roadnet='a'},
                [2]={names={en='BRAVO'},roadnet='b'}}end
            terrain.getRunwayList=function(id)local offset=id=='a' and 0 or 10000
                return {{edge1x=offset,edge1y=0,edge2x=offset+3000,edge2y=0,edge1name='36',edge2name='18'}}end
            terrain.getBeacons=function()return {
                {beaconId='airfield1_ils',type=16640,position={3000,0,0},direction=180,frequency=109100000},
                {beaconId='airfield1_tcn',type=4,position={0,0,0},channel=12,modeChannel='X'}}end
        ''')
        h.load('Systems/Navigation_System.lua');h.env.post_initialize();h.update()
        h.seed({'F22_ILS_FREQ_KHZ':110300,'F22_TCN_CHANNEL':55})
        for command in [11827,12043]:h.env.SetCommand(command,1);h.update()
        active = h.get('F22_DEST_FIELD_TEXT')
        h.env.SetCommand(11824,1);h.update()
        self.assertNotEqual(h.get('F22_APP_FIELD_TEXT'),active)
        self.assertEqual(h.get('F22_DEST_FIELD_TEXT'),active)
        self.assertIn(h.get('F22_APP_FIELD_TEXT'),h.get('F22_APP_PREVIEW_TEXT'))
        self.assertEqual(h.get('F22_ILS_FREQ_KHZ'),110300)
        self.assertEqual(h.get('F22_TCN_CHANNEL'),55)
        h.env.SetCommand(11827,1);h.update()
        h.execute('sent={};dispatch_action=function(device,command,value)sent[#sent+1]={device,command,value}end')
        h.env.SetCommand(12040,2);h.update()
        commands = [row[2] for row in h.env.sent.values()]
        self.assertIn(10947,commands)
        self.assertIn(11854,commands)
        self.assertNotIn(11041,commands)
        self.assertEqual(h.get('F22_NAV_SOURCE'),2)
        h.execute('sent={}')
        h.env.SetCommand(12040,1);h.update()
        commands = [row[2] for row in h.env.sent.values()]
        self.assertIn(11041,commands)
        self.assertNotIn(10947,commands)
        self.assertNotIn(11854,commands)

    def test_prepare_ils_while_tacan_selected_and_restore_each_course(self):
        h = guidance()
        h.env.SetCommand(10949, 90)
        h.env.SetCommand(10947, 109100)
        h.env.SetCommand(11855, 220)
        h.update()
        self.assertEqual(h.get('F22_NAV_SOURCE'), 1)
        self.assertEqual(h.get('F22_NAV_COURSE_TRUE'), 90)
        self.assertEqual(h.get('F22_ILS_COURSE_TEXT'), 'INBD 220T')
        h.seed({'F22_NAV_SOURCE': 2}); h.update()
        self.assertEqual(h.get('F22_NAV_COURSE_TRUE'), 220)
        h.env.SetCommand(11856, 135); h.update()
        self.assertEqual(h.get('F22_NAV_COURSE_TRUE'), 220)
        self.assertEqual(h.get('F22_TCN_COURSE_TEXT'), 'CRS 135T')
        h.env.SetCommand(10947, 110300); h.update()
        self.assertEqual(h.get('F22_ILS_COURSE_VALID'), 0)
        h.seed({'F22_NAV_SOURCE': 1}); h.update()
        self.assertEqual(h.get('F22_NAV_COURSE_TRUE'), 135)
        h.seed({'F22_NAV_SOURCE': 0}); h.update()
        self.assertEqual(h.get('F22_NAV_COURSE_SET'), 0)
        h.env.SetCommand(10949, 0)
        self.assertEqual(h.get('F22_NAV_COURSE_SET'), 1)

    def test_ufc_ils_entry_is_acknowledged_without_changing_guidance(self):
        h = guidance()
        h.env.SetCommand(10949, 90)
        h.execute('''
            local function get(k)return get_param_handle(k):get()end
            local function put(k,v)get_param_handle(k):set(v)end
            c=dofile(LockOn_Options.script_path..'Systems/UFC_Controller.lua').new(get,put,
                function(owner,command,value)assert(owner=='FLIGHT_GUIDANCE');SetCommand(command,value)end)
            c:open('ILS SETUP',true);c:option(2)
            for _,d in ipairs({1,0,9,1,0})do c:digit(d)end
            c:option(2);c:update(.1)
            assert(get('F22_UFC_SCRATCH')=='ENTERED')
            c:option(3);for _,d in ipairs({2,2,0})do c:digit(d)end
            c:option(3);c:update(.1)
            assert(get('F22_UFC_SCRATCH')=='ENTERED')
        ''')
        self.assertEqual(h.get('F22_ILS_FREQ_KHZ'), 109100)
        self.assertEqual(h.get('F22_ILS_COURSE'), 220)
        self.assertEqual(h.get('F22_NAV_COURSE_TRUE'), 90)
        self.assertEqual(h.get('F22_NAV_SOURCE'), 1)

    def test_mfd_modes_and_fd_survive_release_without_spurious_zero_command(self):
        h = navigation_device()
        h.execute('''
            local nav_command=SetCommand
            sent={}
            ui=dofile(LockOn_Options.script_path..'Systems/MFD_Controller.lua').new(get_param_handle,
                function(owner,command,value)
                    sent[#sent+1]={owner,command,value}
                    if owner=='NAV_SYSTEM' then nav_command(command,value)
                    elseif owner=='FLIGHT_GUIDANCE' and command==11037 then put('F22_APPROACH_FD',value)end
                end,function()end)
            ui:update(true);ui:select(1,7);ui:publish()
            function button(n)ui:button(1,n,true);ui:button(1,n,false);ui:publish()end
            button(4);assert(sample('LMFD_HSI_PAGE_DATA')==6)
            button(3);assert(sample('F22_NAV_SOURCE_TEXT')=='ILS/TCN')
            assert(sample('F22_MFD_LMFD_SEL_3')==1 and sample('F22_MFD_LMFD_SEL_1')==0)
            button(1);assert(sample('F22_NAV_SOURCE_TEXT')=='ILS/NAV')
            assert(sample('F22_MFD_LMFD_SEL_1')==1 and sample('F22_MFD_LMFD_SEL_3')==0)
            put('F22_APPROACH_FD',0);button(7);assert(sample('F22_APPROACH_FD')==1)
            ui:button(1,7,true);ui:update(false)
            assert(sample('F22_APPROACH_FD')==0)
            local count=0;for _,row in ipairs(sent)do if row[2]==11037 then count=count+1 end end
            assert(count==2)
        ''')

    def test_mode_selection_rejects_bad_values_and_preserves_tuning(self):
        h = navigation_device()
        h.seed({'F22_ILS_FREQ_KHZ':109100,'F22_TCN_CHANNEL':12,'F22_TCN_BAND':0})
        for support, label in [(1,'ILS/TCN'), (0,'ILS/NAV')]:
            h.env.SetCommand(12042, support); h.update()
            self.assertEqual(h.get('F22_NAV_SOURCE_TEXT'), label)
            self.assertEqual(h.get('F22_ILS_FREQ_KHZ'),109100)
            self.assertEqual(h.get('F22_TCN_CHANNEL'),12)
        for value in [-1,2,.5,float('nan')]:
            h.env.SetCommand(12042,value)
            self.assertEqual(h.get('F22_ILS_SUPPORT_SOURCE'),0)
        h.seed({'MAIN_POWER':0});h.env.SetCommand(12042,1)
        self.assertEqual(h.get('F22_ILS_SUPPORT_SOURCE'),0)

    def test_preview_feedback_expires_and_commit_does_not_tune(self):
        h = navigation_device()
        h.seed({'F22_ILS_FREQ_KHZ':109100,'F22_TCN_CHANNEL':12})
        h.env.SetCommand(11824,1);h.update()
        self.assertEqual(h.get('F22_APP_PREVIEW_ACTIVE'),1)
        h.seed({'F22_AP_CLOCK':17});h.update()
        self.assertEqual(h.get('F22_APP_PREVIEW_ACTIVE'),0)
        h.env.SetCommand(12043,1);h.update()
        self.assertEqual(h.get('F22_ILS_FREQ_KHZ'),109100)
        self.assertEqual(h.get('F22_TCN_CHANNEL'),12)
        self.assertEqual(h.get('F22_NAV_SOURCE'),0)

    def test_airport_page_draws_preview_and_approach_page_is_power_gated(self):
        h,nodes=display('MFD_COMMON/nav_page.lua','LMFD_HSI_PAGE','WORKFLOW')
        h.seed({'LMFD_HSI_PAGE_DATA':5})
        for parameter in ['F22_APP_FIELD_TEXT','F22_APP_ILS_DATABASE','F22_DEST_FIELD_TEXT']:
            self.assertTrue(any(e['element_params'] and e['element_params'][1]==parameter
                                and shown(h,nodes,e['name']) for e in nodes.values()))
        h.seed({'LMFD_HSI_PAGE_DATA':6})
        label=next(e for e in nodes.values() if e['value']=='APPROACH')
        self.assertTrue(shown(h,nodes,label['name']))
        h.seed({'MFD_OPACITY':0})
        self.assertFalse(shown(h,nodes,label['name']))


if __name__ == '__main__':
    unittest.main()
