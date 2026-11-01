"""Hornet analogue: actual Lua owners, release ports and native HUD geometry."""
import itertools
import math
import unittest
from host import Host
from weapon_ports import WeaponHost
from test_hud_ground_designation import marker, hud, shown


def display_host():
    h = Host()
    h.seed(dict(HUD_MODE=2, F22_FC_TARGET_VALID=1, F22_FC_DLZ_VALID=1,
        F22_FC_DLZ_DYNAMIC=1, F22_FC_RANGE_NM=15, F22_FC_MIN_NM=1,
        F22_FC_TURN_NM=12, F22_FC_MAX_NM=25, F22_DLZ_RAERO=30*1852,
        F22_TOF_NATIVE_VALID=1, F22_TOF_TARGET_ID=101, F22_TOF_TYPE=106,
        F22_WEAPON_TYPE4=106, F22_TOF_TIME=10, F22_TOF_SECONDS=30,
        F22_TOF_SOURCE=1, F22_TOF_ACT_VALID=1, F22_TOF_ACT_SECONDS=20))
    h.execute('''
local computer=dofile(LockOn_Options.script_path..'Systems/AMRAAM_Display.lua')
local display=dofile(LockOn_Options.script_path..'Systems/Radar_Display.lua')
track={id=101,position={15000,5000,0},velocity={-200,0,100}}
pose={north=0,altitude=5000,east=0,pitch=0,roll=0,heading=0}
function update()
 computer.update(function(k)return get_param_handle(k):get()end,
  function(k,v)get_param_handle(k):set(v)end,get_model_time(),track,pose,display)
end
''')
    h.state.time = 10
    return h


def weapon_host():
    h = WeaponHost()
    h.execute("payload={[3]={count=2,CLSID='{AIM-120C}',weapon={level1=4,level2=4,level3=7,level4=106}}}")
    h.command(10800, 2)
    for _ in range(15): h.tick()
    return h


def visual_ack(h):
    h.seed({'F22_MRM_VISUAL_READY': 1, 'F22_MRM_MODE_ACK': h.get('F22_MRM_MODE_SEQUENCE'),
        'F22_MRM_MODE_ACK_TIME': h.state.time})


def hud_state(**overrides):
    state = dict(HUD_POWER=1, HUD_MODE=2, HUD_ARMED=1, HUD_TD_VALID=1,
        F22_AAM_VISIBLE=1, F22_FC_TARGET_VALID=1, F22_FC_DLZ_VALID=1,
        F22_FC_DLZ_DYNAMIC=1, F22_WEAPON_NAME='AIM-120C', F22_WEAPON_COUNT=6,
        F22_MRM_VISUAL_PROFILE=1, F22_RADAR_MODE_CODE=5, F22_FC_RANGE_NM=199.9, F22_FC_CLOSURE_KTS=-1999,
        F22_FC_MIN_NM=9.9, F22_FC_TURN_NM=99.9, F22_FC_MAX_NM=199.9,
        F22_AAM_AERO_VALID=1, F22_AAM_AERO_NM=299.9,
        F22_AAM_PRE_VALID=1, F22_AAM_PRE_TOF=999, F22_AAM_PRE_ACT_VALID=1,
        F22_AAM_PRE_ACT=999, F22_FC_TIMER_MODE=2, F22_FC_TIMER_SEQUENCE=999,
        F22_FC_TTA_VALID=1, F22_FC_TTA=999, F22_FC_TTG_VALID=1, F22_FC_TTG=999,
        F22_AP_STATUS_TEXT='AP HDG LOST', HUD_ALT_FT=99999, IAS=999,
        HUD_ALT_VALID=1, HUD_AIRDATA_VALID=1, F22_SIDE_VS_VALID=1,
        F22_SIDE_RADAR_VALID=1, VV=-30000, RADALT=99999,
        HUD_AOA_VALID=1, HUD_AOA_DEG=99.9, F22_SIDE_G_VALID=1, GFORCE=9.9,
        F22_SIDE_MACH_VALID=1, MACH=2.99, HUD_G_MAX_VALID=1, HUD_G_MAX=9.9)
    state.update(overrides)
    return state


def fixed_bounds(h, nodes, node):
    text = node['value']
    if text is None:
        parameter = node['element_params'][1]
        text = node['formats'][1] % (h.get(parameter) or 0)
    if not text: return None
    x, y = node['init_pos'][1], node['init_pos'][2]
    parent = nodes.get(node['parent_element'])
    while parent:
        for control in (parent['controllers'].values() if parent['controllers'] else []):
            if control[1] in ('move_left_right_using_parameter', 'move_up_down_using_parameter',
                              'rotate_using_parameter'): return None
        if parent['init_pos']:
            x += parent['init_pos'][1]; y += parent['init_pos'][2]
        parent = nodes.get(parent['parent_element'])
    metrics = node['stringdefs']
    height = metrics[1] / .00055
    width = (len(text)*metrics[2] + max(0, len(text)-1)*metrics[3]) / .00055
    left = x - width if node['alignment']=='RightCenter' else x if node['alignment']=='LeftCenter' else x-width/2
    pad = height*.1
    return left-pad, y-height/2-pad, left+width+pad, y+height/2+pad, text


class AmraamWorkflow(unittest.TestCase):
    def test_saved_mrm_hotas_commands_select_and_draw_acquisition_patterns(self):
        from test_radar_source_contract import system_host, current_frame
        for focus in range(1,6):
            for command,code,text in [(10700,1,'BORE'),(10702,2,'VACQ'),(10701,3,'WIDE')]:
                h=system_host();current_frame(h,10);h.seed({'F22A_01_VALID':0});h.update()
                h.execute("""
radar_command=SetCommand;radar_update=update;sent={}
function dispatch_action(device,command,value)
 sent[#sent+1]={device,command,value}
 if device==4 and command==10800 then get_param_handle('HUD_MODE'):set(value)
 elseif device==14 then radar_command(command,value) end
end
""")
                h.load('Systems/Combat_System.lua');h.env.post_initialize()
                h.env.SetCommand(10730,16.375);h.env.SetCommand(10730,16.25)
                h.env.SetCommand(10742,focus)
                h.env.SetCommand(command,16.375);h.env.SetCommand(command,16.25)
                h.env.radar_update()
                self.assertEqual(h.get('HUD_MODE'),2)
                self.assertEqual(h.get('F22_ACM_MODE'),code,(focus,text))
                self.assertEqual(h.get('F22_RADAR_MODE_CODE'),code+5)
                view=marker();view.seed(hud_state());view.seed(dict(h.state['values'].items()))
                view.seed({'HUD_POWER':1});nodes=hud(view)
                self.assertTrue(shown(view,nodes,f'HUD_ACM_VOLUME_{code}'),(focus,text))
                self.assertFalse(shown(view,nodes,'HUD_AAM_MODE_BVR'))
                self.assertEqual(sum(n['value']==text and shown(view,nodes,n['name'])
                    for n in nodes.values() if n['kind']=='ceStringSLine'),1)
                view.seed({'F22_RADAR_STT_VALID':1})
                self.assertFalse(shown(view,nodes,f'HUD_ACM_VOLUME_{code}'))
                h.env.SetCommand(10730,16.375);h.env.SetCommand(10730,16.25);h.env.radar_update()
                self.assertEqual(h.get('F22_ACM_MODE'),0)
                self.assertEqual(h.get('F22_RADAR_MODE_CODE'),2)

    def test_mrm_hat_left_toggles_visual_once_and_other_directions_restore_target(self):
        for focus in range(1,6):
            h=weapon_host()
            h.execute("""
weapon_command=SetCommand;weapon_update=update
function dispatch_action(device,command,value)
 if device==4 then weapon_command(command,value) end
end
""")
            h.load('Systems/Combat_System.lua');h.env.post_initialize()
            h.execute('combat_update=update;function update() combat_update();weapon_update() end')
            h.env.SetCommand(10730,16.375);h.env.SetCommand(10730,16.25)
            h.env.SetCommand(10742,focus)
            for exit_command in (10700,10701,10702,10730):
                h.env.weapon_command(10803,1)
                h.env.SetCommand(10703,16.375)
                self.assertEqual(h.get('F22_MRM_VISUAL'),1,focus)
                sequence=h.get('F22_MRM_MODE_SEQUENCE')
                for _ in range(35):
                    h.env.SetCommand(10703,16.375);visual_ack(h);h.tick()
                self.assertEqual(h.get('F22_MRM_MODE_SEQUENCE'),sequence)
                self.assertEqual(h.env.launches,0,'Mode switch replayed held release')
                h.env.SetCommand(10703,16.25)
                self.assertEqual(h.get('F22_MRM_VISUAL'),1)
                h.env.SetCommand(exit_command,16.375);h.env.SetCommand(exit_command,16.25)
                self.assertEqual(h.get('F22_MRM_VISUAL'),0)
                h.env.weapon_command(10803,0)
            h.env.SetCommand(10703,16.375);h.env.SetCommand(10703,16.25)
            h.env.SetCommand(10703,16.375);h.env.SetCommand(10703,16.25)
            self.assertEqual(h.get('F22_MRM_VISUAL'),0,'Second deliberate press must return TARGET')

    def test_mrm_hat_has_no_delayed_search_toggle_and_other_roles_keep_iff(self):
        h=Host()
        h.execute("""
events={};controls=dofile(LockOn_Options.script_path..'Systems/Combat_Logic.lua').new(
 function(n,v)events[#events+1]={n,v}end)
controls:set_mode(2);context={ground=false,primary_page=1};events={}
controls:input('tms_right',1,context)
assert(#events==2 and events[1][1]=='mrm_target' and events[2][1]=='wide')
controls:update(1.1,context);controls:input('tms_right',1,context);controls:input('tms_right',0,context)
assert(#events==2,'Holding/repeating right must not change to BVR')
events={};controls:input('tms_left',1,context);controls:update(1.1,context);controls:input('tms_left',0,context)
assert(#events==1 and events[1][1]=='mrm_visual')
events={};controls:input('tdc',1,context);controls:input('tdc',0,context)
assert(#events==1 and events[1][1]=='designate')
for _,mode in ipairs({3,5})do
 controls:set_mode(mode);events={}
 controls:input('tms_left',1,context);controls:input('tms_left',0,context)
 assert(#events==1 and events[1][1]=='interrogate')
end
""")

    def test_mrm_mode_is_visible_without_target_and_all_radar_codes_have_labels(self):
        h=marker();h.seed(hud_state(F22_FC_TARGET_VALID=0,F22_AAM_VISIBLE=0));nodes=hud(h)
        self.assertTrue(shown(h,nodes,'HUD_AAM_MODE_BVR'))
        self.assertFalse(shown(h,nodes,'HUD_AAM_ASE'))
        for code,text in enumerate(('OFF','STBY','RWS','TWS','ACQ','STT','BORE','VACQ','WIDE','SENSOR N/A','SAM','VSR')):
            h.seed({'F22_RADAR_MODE_CODE':code})
            self.assertEqual(sum(n['value']==text and shown(h,nodes,n['name'])
                                 for n in nodes.values() if n['kind']=='ceStringSLine'),1,text)
        h.seed({'F22_MRM_VISUAL':1,'F22_ACM_MODE':1,'RADAR_PWR':1})
        self.assertTrue(shown(h,nodes,'HUD_AAM_VISUAL_REFERENCE'))
        self.assertFalse(shown(h,nodes,'HUD_AAM_MODE_BVR'))
        self.assertFalse(shown(h,nodes,'HUD_ACM_VOLUME_1'))

    def test_prediction_identity_age_and_type_before_steering(self):
        for key, value in [('F22_TOF_TIME',9), ('F22_TOF_TIME',11), ('F22_TOF_TYPE',24),
            ('F22_TOF_TARGET_ID',202), ('F22_TOF_NATIVE_VALID',0), ('F22_TOF_SECONDS',float('nan')),
            ('F22_TOF_SOURCE',0), ('F22_MRM_VISUAL',1), ('F22_FC_TARGET_VALID',0)]:
            h=display_host(); h.update()
            self.assertEqual(h.get('F22_AAM_PRE_VALID'),1)
            h.seed({key:value}); h.update()
            self.assertEqual(h.get('F22_AAM_PRE_VALID'),0,key)
            self.assertEqual(h.get('F22_AAM_STEER_VALID'),0,key)

    def test_lead_uses_target_motion_and_saturates_without_losing_direction(self):
        h=display_host(); h.update()
        self.assertGreater(h.get('F22_AAM_STEER_X'),0)
        self.assertAlmostEqual(h.get('F22_AAM_STEER_Y'),0)
        h.execute('track.velocity={0,500,1000}')
        h.update()
        x,y=h.get('F22_AAM_STEER_X'),h.get('F22_AAM_STEER_Y')
        self.assertAlmostEqual(math.hypot(x,y),.185)
        self.assertEqual(h.get('F22_AAM_STEER_INSIDE'),0)
        self.assertGreater(x,0); self.assertGreater(y,0)

    def test_display_preserves_existing_envelope_range_closure_and_shoot(self):
        h=display_host()
        h.seed({'F22_FC_SHOOT':1,'F22_FC_DLZ_SCALE_NM':50,'F22_FC_CLOSURE_KTS':650})
        original={k:v for k,v in h.state['values'].items() if k.startswith('F22_FC_')}
        h.execute('track.velocity={0,500,1000}')
        h.update()
        self.assertEqual(h.get('F22_AAM_STEER_INSIDE'),0)
        for key,value in original.items():self.assertEqual(h.get(key),value,key)
        self.assertFalse(any(k.endswith('_ANGLE') and k!='F22_AAM_ASPECT_ANGLE'
                            for k in h.state['values']))

    def test_turn_zone_flashes_shoot_but_does_not_create_it(self):
        h=display_host();h.seed({'F22_FC_SHOOT':1,'F22_FC_TURN_WINDOW':1})
        h.update(); self.assertEqual(h.get('F22_AAM_SHOOT_BLINK'),1)
        h.state.time=10.3;h.update();self.assertEqual(h.get('F22_AAM_SHOOT_BLINK'),0)
        h.seed({'F22_FC_SHOOT':0});h.state.time=10.5;h.update()
        self.assertEqual(h.get('F22_AAM_SHOOT_BLINK'),0)

    def test_visual_requires_current_native_ack_and_only_requests_once_per_press(self):
        h=weapon_host();h.command(10814,1);h.command(10814,0)
        h.command(10803,1)
        for _ in range(30):h.tick()
        self.assertEqual(h.env.launches,0)
        visual_ack(h);h.tick()
        self.assertEqual(h.env.launches,1)
        for _ in range(20):visual_ack(h);h.tick()
        self.assertEqual(h.env.launches,1)
        h.command(10803,0);h.command(10803,1);visual_ack(h);h.tick()
        self.assertEqual(h.env.launches,2)

    def test_custom_amraams_publish_profile_and_release_without_track(self):
        for clsid, kind, profile in (('{AIM-120C-7}', 475, 1), ('{AIM-120C-8}', 811, 1),
                                      ('{AIM-120D-3}', 477, 2), ('{LAU_115_2xAIM-120D-3}', 912, 2)):
            with self.subTest(clsid=clsid):
                h = weapon_host()
                h.execute("payload[3].CLSID='%s'; payload[3].weapon.level4=%d" % (clsid, kind))
                for _ in range(15): h.tick()
                h.command(10814, 1); h.command(10814, 0)
                self.assertEqual(h.get('F22_MRM_VISUAL_PROFILE'), profile)
                self.assertEqual(h.get('F22_MRM_SELECTED_TYPE'), kind)
                self.assertEqual(h.get('F22_MRM_SELECTED_STATION'), 3)
                h.command(10803, 1)
                for _ in range(30): visual_ack(h); h.tick()
                self.assertEqual(h.env.launches, 1)
                self.assertEqual(h.get('F22_MRM_HOLD_REASON'), 0)

    def test_replacement_store_retires_native_ack(self):
        h = weapon_host(); h.command(10814, 1); h.command(10814, 0)
        visual_ack(h)
        old = h.get('F22_MRM_MODE_ACK')
        h.execute("payload[3].CLSID='{AIM-120D-3}'; payload[3].weapon.level4=477")
        for _ in range(15): h.tick()
        self.assertNotEqual(h.get('F22_MRM_MODE_SEQUENCE'), old)
        self.assertEqual(h.get('F22_MRM_VISUAL_PROFILE'), 2)
        h.command(10803, 1); h.tick()
        self.assertEqual(h.env.launches, 0)
        self.assertEqual(h.get('F22_MRM_HOLD_REASON'), 7)

    def test_unknown_custom_missile_cannot_inherit_visual_profile(self):
        h = weapon_host()
        h.execute("payload[3].CLSID='{UNKNOWN}'; payload[3].weapon.level4=477")
        for _ in range(15): h.tick()
        h.command(10814, 1); h.command(10814, 0)
        h.command(10803, 1)
        for _ in range(30): visual_ack(h); h.tick()
        self.assertEqual(h.get('F22_MRM_VISUAL_PROFILE'), 0)
        self.assertEqual(h.env.launches, 0)

    def test_visual_keeps_physical_interlocks(self):
        for key,value in [('MASTER_ARM',0),('WoW',1),('EFM_MISSION_POWER_AVAILABLE',0),
                          ('EFM_UTILITY_AVAILABLE',0)]:
            h=weapon_host();h.command(10814,1);h.command(10814,0)
            if key=='MASTER_ARM':h.command(10007,0)
            else:h.seed({key:value})
            h.command(10803,1)
            for _ in range(30):visual_ack(h);h.tick()
            self.assertEqual(h.env.launches,0,key)

    def test_mode_change_cancels_held_consent_and_leaving_aa_resets_visual(self):
        h=weapon_host();h.command(10803,1);h.command(10814,1)
        sequence=h.get('F22_MRM_MODE_SEQUENCE')
        h.command(10814,1)
        self.assertEqual(h.get('F22_MRM_MODE_SEQUENCE'),sequence)
        for _ in range(30):visual_ack(h);h.tick()
        self.assertEqual(h.env.launches,0)
        h.command(10803,0);h.command(10803,1)
        for _ in range(30):visual_ack(h);h.tick()
        self.assertEqual(h.env.launches,1)
        h.command(10800,7);h.tick();self.assertEqual(h.get('F22_MRM_VISUAL'),0)

    def test_visual_shot_never_needs_target_support_or_inherits_target_timing(self):
        h=Host();h.state.time=10
        for name in ('getPitch','getRoll','getHeading'):h.sensor(name,0)
        h.sensor('getSelfCoordinates',(0,5000,0))
        h.load('Systems/Engagement_System.lua');h.env.post_initialize()
        h.seed(dict(HUD_MODE=2,F22_MRM_VISUAL=1,F22_LAUNCH_SEQUENCE=1,
            F22_SHOT_01_SEQUENCE=1,F22_SHOT_01_ID=1001,F22_SHOT_01_MODE=2,
            F22_SHOT_01_VISUAL=1,F22_SHOT_01_TARGET=0,F22_SHOT_01_TIME=10,
            F22_SHOT_01_ALIVE=1,F22_SHOT_01_LIFETIME=120))
        h.update()
        self.assertEqual(h.get('F22_MSL_01_SUPPORT_REQUIRED'),0)
        self.assertEqual(h.get('F22_FC_SUPPORT_LOST'),0)
        self.assertEqual(h.get('F22_FC_TTG_VALID'),0)
        h.seed({'F22_MRM_VISUAL':0,'F22_RADAR_WEAPON_TARGET_ID':101});h.update()
        self.assertEqual(h.get('F22_FC_TIMER_VISUAL'),1)
        self.assertEqual(h.get('F22_FC_TIMER_TARGETMATCH'),0)

    def test_three_shots_keep_launch_order_and_use_existing_activation_prediction(self):
        h=Host();h.state.time=10
        for name in ('getPitch','getRoll','getHeading'):h.sensor(name,0)
        h.sensor('getSelfCoordinates',(0,5000,0))
        h.load('Systems/Engagement_System.lua');h.env.post_initialize()
        h.seed({'HUD_MODE':2,'F22_LAUNCH_SEQUENCE':3})
        for index in range(1,4):
            fields=dict(SEQUENCE=index,ID=1000+index,MODE=2,TARGET=100+index,TIME=10,
                ALIVE=1,LIFETIME=120,ESTIMATE_TIME=10,TOF_VALID=1,TOF=30,
                TOF_SOURCE=1,ACT_VALID=1,ACT=10,STATE_SOURCE=2,ACTIVE_VALID=1,SEEKER_VALID=1)
            h.seed({f'F22_SHOT_{index:02d}_{k}':v for k,v in fields.items()})
        h.seed({'F22_SHOT_01_ACT':0,'F22_SHOT_02_ACT':5,'F22_RADAR_WEAPON_TARGET_ID':101})
        h.update()
        for row,sequence,phase in [(0,3,2),(1,1,3),(2,2,2)]:
            p=f'F22_AAM_SHOT_{row:02d}_'
            self.assertEqual(h.get(p+'SEQUENCE'),sequence)
            self.assertEqual(h.get(p+'PHASE'),phase)
        self.assertEqual(h.get('F22_AAM_SHOT_00_SECONDS'),10)
        self.assertEqual(h.get('F22_AAM_SHOT_02_SECONDS'),5)
        self.assertEqual(h.get('F22_MSL_01_SUPPORT_REQUIRED'),1)
        h.state.time=12
        h.seed({'F22_RADAR_WEAPON_TARGET_ID':102})
        h.update()
        self.assertEqual(h.get('F22_AAM_SHOT_00_SEQUENCE'),3)
        self.assertEqual(h.get('F22_AAM_SHOT_00_PHASE'),2)
        self.assertEqual(h.get('F22_AAM_SHOT_00_SECONDS'),8)
        h.state.time=20;h.update()
        self.assertEqual(h.get('F22_AAM_SHOT_00_PHASE'),3)
        self.assertEqual(h.get('F22_AAM_SHOT_00_SECONDS'),20)
        self.assertEqual(h.get('F22_MSL_03_ACTIVE'),0)
        self.assertEqual(h.get('F22_MSL_03_SELF_GUIDING'),0)
        self.assertEqual(h.get('F22_MSL_03_SUPPORT_REQUIRED'),1)
        h.seed({'F22_SHOT_01_ALIVE':0,'F22_SHOT_03_ALIVE':0});h.update()
        self.assertEqual(h.get('F22_AAM_SHOT_00_VALID'),0)
        self.assertEqual(h.get('F22_AAM_SHOT_01_SEQUENCE'),2)
        self.assertEqual(h.get('F22_AAM_SHOT_02_VALID'),0)
        h.env.post_initialize()
        self.assertEqual(h.get('F22_AAM_SHOT_01_VALID'),0)

    def test_shot_slots_expire_without_fabricating_acquisition_or_retaining_old_rows(self):
        h=Host()
        h.execute("computer=dofile(LockOn_Options.script_path..'Systems/AMRAAM_Display.lua')")
        h.execute("shots={}; for i=1,8 do shots[i]={sequence=i,mode=2,alive=true,tta=0,ttg=10} end")
        h.execute("function update() computer.update_shots(function(k,v)get_param_handle(k):set(v)end,shots,get_model_time()) end")
        h.update()
        self.assertEqual(h.get('F22_AAM_SHOT_00_SEQUENCE'),8)
        self.assertEqual(h.get('F22_AAM_SHOT_00_PHASE'),2)
        self.assertEqual(h.get('F22_AAM_SHOT_07_SEQUENCE'),7)
        h.execute("shots[1]={sequence=9,mode=2,alive=true,visual=true,tta=10,ttg=20}")
        h.update()
        self.assertEqual(h.get('F22_AAM_SHOT_00_SEQUENCE'),9)
        self.assertEqual(h.get('F22_AAM_SHOT_00_TIME_VALID'),0)
        self.assertEqual(h.get('F22_AAM_SHOT_01_SEQUENCE'),2)
        h.execute("shots={}");h.update()
        for row in range(8):self.assertEqual(h.get(f'F22_AAM_SHOT_{row:02d}_VALID'),0)

    def test_single_right_slot_and_numbered_left_rows_use_actual_hud(self):
        h=marker();h.seed(hud_state());nodes=hud(h)
        h.seed({'F22_AAM_SHOT_00_VALID':1,'F22_AAM_SHOT_00_SEQUENCE':3,
                'F22_AAM_SHOT_00_PHASE':2,'F22_AAM_SHOT_00_TIME_VALID':1,'F22_AAM_SHOT_00_SECONDS':10,
                'F22_AAM_SHOT_01_VALID':1,'F22_AAM_SHOT_01_SEQUENCE':1,
                'F22_AAM_SHOT_01_PHASE':3,'F22_AAM_SHOT_01_TIME_VALID':1,'F22_AAM_SHOT_01_SECONDS':8,
                'F22_AAM_SHOT_02_VALID':1,'F22_AAM_SHOT_02_SEQUENCE':2,'F22_AAM_SHOT_02_PHASE':2,
                'F22_AAM_SHOT_02_TIME_VALID':1,'F22_AAM_SHOT_02_SECONDS':5})
        def visible_text():
            return [fixed_bounds(h,nodes,n)[4] for n in nodes.values()
                if n['kind']=='ceStringSLine' and shown(h,nodes,n['name']) and fixed_bounds(h,nodes,n)]
        text=visible_text()
        for expected in ('TTA 10','M1:','TTG 8','M2:','TTA 5'):self.assertIn(expected,text)
        self.assertFalse(any(any(word in t for word in ('THIS TGT','OTHER TGT','MSL ','TOF ')) for t in text))
        self.assertFalse(shown(h,nodes,'HUD_AAM_PRE_NO_SHOT'))
        positions=[]
        for phase in (1,2,3):
            h.seed({'F22_AAM_SHOT_00_PHASE':phase})
            row=[n for n in nodes.values() if n['formats'] and n['element_params'][1]=='F22_AAM_SHOT_00_SECONDS'
                and shown(h,nodes,n['name'])]
            self.assertEqual(len(row),1)
            positions.append(tuple(row[0]['init_pos'].values()))
        self.assertEqual(len(set(positions)),1)

    def test_actual_hud_retains_original_scale_and_suppresses_visual_predictions(self):
        h=marker();h.seed(hud_state());nodes=hud(h)
        self.assertIn('HUD_ENGAGEMENT_2_RANGE',nodes)
        self.assertNotIn('HUD_AAM_NIRD',nodes)
        self.assertTrue(shown(h,nodes,'HUD_AAM_ASE'))
        h.seed({'F22_MRM_VISUAL':1})
        self.assertFalse(shown(h,nodes,'HUD_AAM_ASE'))
        self.assertFalse(shown(h,nodes,'HUD_AAM_PRE'))
        self.assertTrue(shown(h,nodes,'HUD_AAM_VISUAL_REFERENCE'))

    def test_fixed_text_clearance_with_all_weapon_and_warning_states(self):
        h=marker();nodes=hud(h)
        for visual,timer,support,active,hold in itertools.product((0,1),(0,1),(0,1,2),(0,1),range(8)):
            h.seed(hud_state(F22_MRM_VISUAL=visual,F22_FC_TIMER_VALID=timer,
                F22_FC_MISSILES=timer,F22_FC_TIMER_VISUAL=visual,F22_FC_TIMER_ACTIVE=active,
                F22_FC_SUPPORT_DEGRADED=int(support>0),F22_FC_SUPPORT_LOST=int(support==2),
                F22_MRM_HOLD_REASON=hold,F22_FC_TOO_CLOSE=int(hold==5),
                F22_FC_WAIT_VALID=int(hold==6),F22_FC_WAIT_SECONDS=999,F22_MWS_BLINK=1,F22_MWS_CLOCK=12,F22_MWS_ELEVATION=1))
            for row in range(8):
                h.seed({f'F22_AAM_SHOT_{row:02d}_VALID':timer,
                    f'F22_AAM_SHOT_{row:02d}_SEQUENCE':99,
                    f'F22_AAM_SHOT_{row:02d}_PHASE':3 if active else 1,
                    f'F22_AAM_SHOT_{row:02d}_TIME_VALID':1,
                    f'F22_AAM_SHOT_{row:02d}_SECONDS':999})
            boxes=[]
            for node in nodes.values():
                if node['kind']!='ceStringSLine' or not shown(h,nodes,node['name']):continue
                bounds=fixed_bounds(h,nodes,node)
                if bounds:boxes.append((bounds,node['name']))
            for (a,an),(b,bn) in itertools.combinations(boxes,2):
                if not (an.startswith('HUD_AAM') or bn.startswith('HUD_AAM')):
                    # Text element names are generated; identify their owner chain.
                    def aam(name):
                        while name:
                            if name.startswith(('HUD_AAM','HUD_ENGAGEMENT_2','HUD_MISSILE_SUPPORT')):return True
                            name=nodes[name]['parent_element']
                        return False
                    if not (aam(an) or aam(bn)):continue
                overlap=min(a[2],b[2])>max(a[0],b[0]) and min(a[3],b[3])>max(a[1],b[1])
                self.assertFalse(overlap,(visual,timer,support,active,hold,a[4],b[4]))


if __name__=='__main__':unittest.main()
