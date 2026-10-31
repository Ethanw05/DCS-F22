"""Screenshot layout acceptance: actual routing, source artwork and live data."""
from pathlib import Path
import math
import struct
import sys
import unittest
from PIL import Image

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'tests'))
from host import Host


class ReferenceControls(unittest.TestCase):
    def host(self):
        h=Host()
        h.seed(dict(HUD_MODE=2,RADAR_PWR=1,F22_RADAR_SEARCH_WIDTH_DEG=120,
                    F22_RADAR_SEARCH_HEIGHT_DEG=60,F22_RADAR_MODE_CODE=2))
        h.execute('''
            controller=dofile(LockOn_Options.script_path..'Systems/MFD_Controller.lua').new(
                get_param_handle,function(d,c,v)dispatch_action(nil,c,v)end,function()end)
            controller:update(true,false)
        ''')
        return h

    def click(self,h,panel,button):
        h.execute(f'controller:button({panel},{button},true);controller:button({panel},{button},false)')

    def test_menu_first_top_button_on_every_panel_and_format(self):
        for panel,name in enumerate(('LMFD','RMFD','CMFD','PMFD'),1):
            h=self.host()
            for page in (1,6,7,8,9,10,11,12,13,14):
                h.execute(f'controller:select({panel},{page})')
                self.assertEqual(h.get(f'F22_MFD_{name}_KEY_1'),'MENU')
                self.click(h,panel,1)
                self.assertEqual(h.get(f'F22_{name}_FORMAT'),0)
                self.click(h,panel,12)
                self.assertEqual(h.get(f'F22_{name}_FORMAT'),page)

    def test_reference_aa_bottom_options_forward_press_and_release(self):
        h=self.host();h.execute('controller:select(1,1)')
        for button,command in ((15,10600),(14,10623),(13,10624),(12,10616),(11,10603)):
            start=len(h.state.actions)
            self.click(h,1,button)
            actions=[h.state.actions[i] for i in range(start+1,len(h.state.actions)+1)]
            self.assertEqual([(a['command'],a['value']) for a in actions if a['command']==command],[(command,1),(command,0)])
        self.click(h,1,16)
        self.assertEqual(h.get('F22_MFD_NCTR_UNAVAILABLE'),1)

    def test_options_do_not_hide_primary_content_or_remove_vsr(self):
        h=self.host();h.execute('controller:select(1,1)')
        self.click(h,1,5)
        self.assertEqual(h.get('F22_LMFD_VIEW'),9)
        self.assertEqual(h.get('F22_LMFD_CONTENT_VIEW'),0)
        self.assertEqual(h.get('F22_MFD_LMFD_KEY_11'),'VSR')
        self.click(h,1,11)
        self.assertTrue(any(a['command']==10655 for a in h.state.actions.values()))
        self.click(h,1,12)
        self.assertEqual(h.get('F22_LMFD_VIEW'),0)
        h.seed({'F22_RADAR_VSR_SELECTED':1})
        h.execute('controller:update(true,false)')
        self.assertEqual(h.get('F22_PMFD_RADAR_DETAIL_PAGE'),1)
        self.assertEqual(h.get('F22_PMFD_TACTICAL_PAGE'),0)
        self.assertEqual(h.get('F22_MFD_PMFD_KEY_11'),'VSR')

    def test_ground_modes_and_center_data_remain_reachable(self):
        h=self.host()
        h.seed(dict(HUD_MODE=7,F22_AG_GAIN_INDEX=1))
        h.execute('controller:update(true,false);controller:select(4,1)')
        self.click(h,4,15)
        self.assertEqual(h.get('F22_MFD_PMFD_KEY_2'),'MODES')
        self.click(h,4,2)
        self.assertEqual(h.get('F22_PMFD_VIEW'),3)
        self.assertEqual(h.get('F22_PMFD_RADAR_DETAIL_PAGE'),1)
        self.assertEqual(h.get('F22_PMFD_TACTICAL_PAGE'),0)
        self.click(h,4,12)
        self.assertEqual(h.get('F22_PMFD_TACTICAL_PAGE'),1)
        self.click(h,4,15)
        self.click(h,4,11)
        self.assertEqual(h.get('F22_PMFD_VIEW'),2)
        self.assertEqual(h.get('F22_PMFD_RADAR_DETAIL_PAGE'),1)

    def test_stores_door_and_countermeasure_program_reach_real_pages(self):
        h=self.host();h.seed(dict(HUD_MODE=7,F22_SMS_LABEL=11));h.execute('controller:select(3,6)')
        self.assertEqual(h.get('F22_MFD_CMFD_KEY_3'),'WPN')
        self.assertEqual(h.get('F22_MFD_CMFD_KEY_5'),'DESG')
        self.click(h,3,14)
        self.assertEqual(h.get('F22_SMS_UI_PAGE_CMFD'),2)
        self.click(h,3,12)
        self.click(h,3,10)
        self.assertEqual(h.get('F22_CMFD_FORMAT'),13)
        self.assertEqual(h.get('F22_DEF_DETAIL_CMFD'),1)

    def test_declutter_cannot_change_sensor_or_weapon_state(self):
        h=self.host();h.execute('controller:select(4,1)')
        self.click(h,4,5)
        self.assertEqual(h.get('F22_TSD_REFERENCE_DECLUTTER'),1)
        self.assertEqual(h.get('RADAR_PWR'),1)
        self.assertTrue(all(a['command']==10742 for a in h.state.actions.values()))
        self.click(h,4,5)
        self.assertEqual(h.get('F22_TSD_REFERENCE_DECLUTTER'),0)


class ReferenceArtwork(unittest.TestCase):
    def test_complete_dds_mip_chains_and_alpha_coverage(self):
        for path in (ROOT/'Cockpit/Scripts/IndicationTextures/MFD').glob('*.dds'):
            data=path.read_bytes();self.assertEqual(data[:4],b'DDS ')
            height,width=struct.unpack_from('<II',data,12)
            levels=struct.unpack_from('<I',data,28)[0]
            self.assertEqual(levels,1+int(math.log2(max(width,height))),path.name)
            size=128
            for _ in range(levels):
                size+=width*height*4;width=max(1,width//2);height=max(1,height//2)
            self.assertEqual(len(data),size,path.name)
        alpha=Image.open(ROOT/'Cockpit/Scripts/IndicationTextures/MFD/aircraft.dds').getchannel('A')
        self.assertTrue(any(0<v<255 for v in alpha.get_flattened_data()))

    def test_aircraft_is_the_reference_mark_not_generic_aircraft(self):
        source=Image.open(ROOT/'tools/assets/mfd-reference/aircraft-symbol.png').convert('RGB')
        mask=Image.new('L',source.size)
        mask.putdata([r-max(g,b) if r-max(g,b)>4 else 0 for r,g,b in source.get_flattened_data()])
        left,top,right,bottom=mask.point(lambda v:255 if v>24 else 0).getbbox()
        crop=mask.crop((left-2,top-2,right+2,bottom+2))
        edge=max(crop.size)+32
        expected=Image.new('L',(edge,edge))
        expected.paste(crop,((edge-crop.width)//2,(edge-crop.height)//2))
        expected=expected.resize((512,512),Image.Resampling.LANCZOS)
        actual=Image.open(ROOT/'Cockpit/Scripts/IndicationTextures/MFD/aircraft_reference.dds').getchannel('A')
        error=sum(abs(a-b) for a,b in zip(expected.get_flattened_data(),actual.get_flattened_data()))/(expected.width*expected.height)
        self.assertLess(error,4,'Reference mark contour/coverage changed')
        runtime=Image.open(ROOT/'Cockpit/Scripts/IndicationTextures/MFD/aircraft.dds').getchannel('A')
        restored=runtime.transpose(Image.Transpose.ROTATE_180)
        # Only the center nose stem is now live geometry. All other artwork stays intact.
        self.assertGreater(actual.getpixel((256,480)),200)
        self.assertEqual(restored.getpixel((256,480)),0)
        from PIL import ImageDraw
        for ink in (actual,restored):
            ImageDraw.Draw(ink).rectangle((240,438,270,505),fill=0)
        error=sum(abs(a-b) for a,b in zip(actual.get_flattened_data(),restored.get_flattened_data()))/(512*512)
        self.assertLess(error,1,'Heading normalization changed the supplied shape')

    def test_all_declared_mfd_bitmap_resources_exist(self):
        sys.path.insert(0,str(ROOT/'tools'))
        from render_mfd_reference import make_host,scenario,plain
        h=make_host();scenario(h,'LMFD',1)
        for row in plain(h.env.fonts).values():
            if row[0].get('texture'):
                self.assertTrue(Path(row[0]['texture']).is_file())
        materials=plain(h.env.preview_materials)
        for entry in materials.values():
            path=entry.get('file')
            if path and '/MFD/' in path:self.assertTrue(Path(path).is_file(),path)
        fonts=plain(h.env.fonts)
        for element in h.state.elements.values():
            name=element['material']
            if isinstance(name,str) and name.startswith('F22_MFD_FONT_'):
                self.assertIn(name,fonts)

    def test_supplied_symbols_are_white_alpha_and_support_every_palette_tint(self):
        sys.path.insert(0,str(ROOT/'tools'))
        from render_mfd_reference import make_host,plain
        h=make_host()
        art=h.load('MFD_COMMON/texture_art.lua')
        palette=plain(h.load('MFD_COMMON/radar_palette.lua').linear)
        for asset in ('aircraft','sam','ship'):
            path=ROOT/f'Cockpit/Scripts/IndicationTextures/MFD/{asset}.dds'
            pixels=Image.open(path).convert('RGBA')
            self.assertEqual(pixels.convert('RGB').getextrema(),((255,255),)*3)
            alpha=pixels.getchannel('A')
            self.assertEqual(alpha.getextrema()[0],0)
            self.assertGreater(alpha.getextrema()[1],240)
            self.assertTrue(any(0<a<255 for a in alpha.get_flattened_data()))
            for color,rgba in palette.items():
                material=plain(h.env.preview_materials[art.material(asset,color)])
                self.assertEqual(material['color'],rgba)
                self.assertEqual(Path(material['file']),path)


class AchievedThrust(unittest.TestCase):
    def test_thrust_units_and_invalid_frame_withdrawal(self):
        h=Host()
        h.seed(dict(EFM_POWER_OWNER=1,EFM_PHYSICAL_VALID=1,EFM_PHYSICAL_GENERATION=1,
                    EFM_PHYSICAL_STAMP=10,EFM_PHYSICAL_CLOCK_KIND=1,F22_AP_CLOCK=10,
                    EFM_ENGINE_INDICATION_SCHEMA=1,EFM_ENGINE_VALID=1,EFM_VEHICLE_VALID=1,
                    EFM_ENGINE_LEFT_THRUST_N=4448.2216152605,EFM_ENGINE_RIGHT_THRUST_N=0,
                    EFM_ENGINE_LEFT_THRUST_PCT=50,EFM_ENGINE_RIGHT_THRUST_PCT=0))
        h.execute("indications=dofile(LockOn_Options.script_path..'Systems/Engine_Indications.lua').new(get_param_handle);indications:update()")
        self.assertAlmostEqual(h.get('L_THRUST_KLBF'),1,places=8)
        self.assertEqual(h.get('F22_ENGINE_R_THRUST_VALID'),1)
        h.seed(dict(F22_AP_CLOCK=11));h.execute('indications:update()')
        self.assertEqual(h.get('F22_ENGINE_L_THRUST_VALID'),0)
        h.seed(dict(F22_AP_CLOCK=10,EFM_ENGINE_LEFT_THRUST_N=float('nan')));h.execute('indications:update()')
        self.assertEqual(h.get('F22_ENGINE_L_THRUST_VALID'),0)


if __name__=='__main__':unittest.main()
