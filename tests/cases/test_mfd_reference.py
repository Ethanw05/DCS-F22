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


def image_pixels(image):
    flatten = getattr(image, 'get_flattened_data', None)
    return flatten() if flatten else image.getdata()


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
        self.assertTrue(any(0<v<255 for v in image_pixels(alpha)))

    def test_aircraft_is_the_reference_mark_not_generic_aircraft(self):
        source=Image.open(ROOT/'tools/assets/mfd-reference/aircraft-symbol.png').convert('RGB')
        mask=Image.new('L',source.size)
        mask.putdata([r-max(g,b) if r-max(g,b)>4 else 0 for r,g,b in image_pixels(source)])
        left,top,right,bottom=mask.point(lambda v:255 if v>24 else 0).getbbox()
        crop=mask.crop((left-2,top-2,right+2,bottom+2))
        edge=max(crop.size)+32
        expected=Image.new('L',(edge,edge))
        expected.paste(crop,((edge-crop.width)//2,(edge-crop.height)//2))
        expected=expected.resize((512,512),Image.Resampling.LANCZOS)
        actual=Image.open(ROOT/'Cockpit/Scripts/IndicationTextures/MFD/aircraft_reference.dds').getchannel('A')
        error=sum(abs(a-b) for a,b in zip(image_pixels(expected),image_pixels(actual)))/(expected.width*expected.height)
        self.assertLess(error,4,'Reference mark contour/coverage changed')
        runtime=Image.open(ROOT/'Cockpit/Scripts/IndicationTextures/MFD/aircraft.dds').getchannel('A')
        restored=runtime.transpose(Image.Transpose.ROTATE_180)
        # Only the center nose stem is now live geometry. All other artwork stays intact.
        self.assertGreater(actual.getpixel((256,480)),200)
        self.assertEqual(restored.getpixel((256,480)),0)
        from PIL import ImageDraw
        for ink in (actual,restored):
            ImageDraw.Draw(ink).rectangle((240,438,270,505),fill=0)
        error=sum(abs(a-b) for a,b in zip(image_pixels(actual),image_pixels(restored)))/(512*512)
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
        for asset in ('aircraft','sam','ship','missile'):
            path=ROOT/f'Cockpit/Scripts/IndicationTextures/MFD/{asset}.dds'
            pixels=Image.open(path).convert('RGBA')
            self.assertEqual(pixels.convert('RGB').getextrema(),((255,255),)*3)
            alpha=pixels.getchannel('A')
            self.assertEqual(alpha.getextrema()[0],0)
            self.assertGreater(alpha.getextrema()[1],240)
            self.assertTrue(any(0<a<255 for a in image_pixels(alpha)))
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
