"""Reproducible LCD textures from the user's October 30 screenshot references.

White RGB / coverage alpha assets are tinted by native linear materials. Full
mip chains and transparent white gutters avoid dark fringes under minification.
Symbol coverage is extracted from the saved source crops. Font glyphs are the
project's existing glyphs; range geometry is authored separately for live data.
"""
from pathlib import Path
from io import BytesIO
import json
import hashlib
import math
import re
import struct
import xml.etree.ElementTree as ET
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'Cockpit/Scripts/IndicationTextures/MFD'
SS = 4


def dds(image, name):
    OUT.mkdir(parents=True, exist_ok=True)
    levels = []
    while True:
        stream = BytesIO()
        image.save(stream, format='DDS')
        levels.append(stream.getvalue())
        if image.size == (1, 1):
            break
        image = image.resize((max(1, image.width // 2), max(1, image.height // 2)), Image.Resampling.LANCZOS)
    header = bytearray(levels[0][:128])
    struct.pack_into('<I', header, 8, struct.unpack_from('<I', header, 8)[0] | 0x20000)
    struct.pack_into('<I', header, 28, len(levels))
    struct.pack_into('<I', header, 108, 0x401008)
    destination = OUT / (name + '.dds')
    temporary = destination.with_suffix('.dds.tmp')
    temporary.write_bytes(header + b''.join(level[128:] for level in levels))
    temporary.replace(destination)


def paths(data):
    tokens = re.findall(r'[MLZ]|[-+]?\d+(?:\.\d+)?', data)
    result, current, index = [], [], 0
    while index < len(tokens):
        token = tokens[index]
        index += 1
        if token == 'Z':
            current.append(current[0])
        elif token in ('M', 'L'):
            if token == 'M' and current:
                result.append(current)
                current = []
            current.append((float(tokens[index]), float(tokens[index + 1])))
            index += 2
        else:
            raise ValueError('Unexpected LCD glyph path token: ' + token)
    if current:
        result.append(current)
    return result


def glyph_masks(stroke_weight=1.2):
    source = ROOT / 'Cockpit/Scripts/MFD_COMMON/f22_lcd_font.svg'
    result = {}
    for element in ET.parse(source).iter():
        if not element.tag.endswith('path'):
            continue
        strokes = paths(element.attrib['d'])
        points = [point for stroke in strokes for point in stroke]
        left = math.floor(min(p[0] for p in points) / 1000) * 1000 + 300
        top = math.floor(min(p[1] for p in points) / 1000) * 1000 + 300
        mask = Image.new('L', (64 * SS, 128 * SS))
        draw = ImageDraw.Draw(mask)
        for stroke in strokes:
            scaled = [((8 + (x-left)*48/338.666667)*SS, (16+(y-top)*96/564.444444)*SS) for x,y in stroke]
            draw.line(scaled, fill=255, width=max(1, round(7*SS*stroke_weight/1.2)), joint='curve')
        result[element.attrib['id']] = mask.resize((64, 128), Image.Resampling.LANCZOS)
    return result


def font():
    masks = glyph_masks()
    mapping = dict((int(code), name) for code, name in re.findall(r'\{(\d+),"([^"]+)"\}',
        (ROOT/'Cockpit/Scripts/MFD_COMMON/font.lua').read_text()))
    # The source descriptor remains the original stroke font for the UFC.
    codes = list(range(32, 127)) + [176]
    atlas = Image.new('RGBA', (1024, 1024), (255,255,255,0))
    for index, code in enumerate(codes):
        name = mapping.get(code, chr(code).upper())
        mask = masks.get(name)
        if mask:
            tile = Image.new('RGBA', (64,128), 'white')
            tile.putalpha(mask)
            atlas.paste(tile, (index%16*64,index//16*128))
    dds(atlas, 'font')
    entries = ',\n'.join('    {%d, 64, 128}' % code for code in codes)
    descriptor = '''-- GPL-3.0-or-later. Generated bitmap version of the original LCD glyphs.
return {
    texture = LockOn_Options.script_path .. 'IndicationTextures/MFD/font.dds',
    size = {16, 8}, resolution = {1024, 1024}, default = {64, 128},
    chars = {
%s
    },
}
''' % entries
    (ROOT/'Cockpit/Scripts/MFD_COMMON/texture_font.lua').write_text(descriptor)


def artwork(name, strokes=(), circles=(), width=2.5, size=256):
    mask = Image.new('L', (size*SS,size*SS))
    draw = ImageDraw.Draw(mask)
    def pixel(point):
        return ((point[0]+1)*size*SS/2, (1-point[1])*size*SS/2)
    w = max(1,round(width*size*SS/256))
    for stroke in strokes:
        draw.line([pixel(p) for p in stroke], fill=255, width=w, joint='curve')
    for x,y,r in circles:
        a,b=pixel((x-r,y+r)),pixel((x+r,y-r))
        draw.ellipse((*a,*b),outline=255,width=w)
    mask=mask.resize((size,size),Image.Resampling.LANCZOS)
    image=Image.new('RGBA',(size,size),(255,255,255,0))
    image.putalpha(mask)
    dds(image,name)


def coverage_asset(mask, name, size=256, square=True):
    if square:
        edge = max(mask.size) + 8
        padded = Image.new('L', (edge, edge))
        padded.paste(mask, ((edge-mask.width)//2, (edge-mask.height)//2))
        mask = padded
    mask = mask.resize((size, size), Image.Resampling.LANCZOS)
    result = Image.new('RGBA', mask.size, (255,255,255,0))
    result.putalpha(mask)
    dds(result, name)


def reference_artwork():
    source = ROOT/'tools/assets/mfd-reference'
    image = Image.open(source/'aircraft-symbol.png').convert('RGB')
    mask = Image.new('L', image.size)
    mask.putdata([r-max(g,b) if r-max(g,b)>4 else 0
                  for r,g,b in image.get_flattened_data()])
    left,top,right,bottom = mask.point(lambda v:255 if v>24 else 0).getbbox()
    mask = mask.crop((left-2,top-2,right+2,bottom+2))
    # The supplied artwork points nose-down. Preserve its exact proportions;
    # the runtime heading controller expects a nose-up texture at zero rotation.
    edge = max(mask.size) + 32
    padded = Image.new('L', (edge, edge))
    padded.paste(mask, ((edge-mask.width)//2, (edge-mask.height)//2))
    coverage_asset(padded, 'aircraft_reference', size=512, square=False)
    # Remove only the supplied center stem beyond the nose crossbar. Keep the
    # crop/padding unchanged so the aircraft retains its size and anchor.
    xoff, yoff = (edge-mask.width)//2-(left-2), (edge-mask.height)//2-(top-2)
    ImageDraw.Draw(padded).rectangle((663+xoff,842+yoff,702+xoff,938+yoff),fill=0)
    coverage_asset(padded.transpose(Image.Transpose.ROTATE_180), 'aircraft', size=512, square=False)
    # Flight member: the same nose crossbar ("dish") at the same anchor, over a
    # filled disc that carries the flight position number (drawn by the page).
    member = padded.transpose(Image.Transpose.ROTATE_180)
    cut = round(edge*90/512)
    ImageDraw.Draw(member).rectangle((0,cut,edge,edge),fill=0)
    radius = edge*166/512
    ImageDraw.Draw(member).ellipse((edge/2-radius,edge/2-radius,edge/2+radius,edge/2+radius),fill=255)
    coverage_asset(member, 'flight_member', size=512, square=False)
    for name, filename in (('sam','launcher-symbol.png'),('ship','warship-symbol.png'),
                           ('missile','missile-symbol.png')):
        image = Image.open(source/filename).convert('RGB')
        mask = Image.new('L', image.size)
        mask.putdata([min(r,g,b) if min(r,g,b)>4 else 0
                      for r,g,b in image.get_flattened_data()])
        left,top,right,bottom = mask.point(lambda v:255 if v>24 else 0).getbbox()
        mask = mask.crop((left-2,top-2,right+2,bottom+2))
        coverage_asset(mask, name, size=512)
    # Reuse the original FCS vector contour, not an enlarged screenshot crop.
    contour = (ROOT/'Cockpit/Scripts/MFD_COMMON/f22_outline.lua').read_text()
    outlines = []
    for block in re.findall(r'\{\s*((?:\{[^{}]+\},?\s*)+)\}', contour):
        points = re.findall(r'\{\s*([-\d.]+)\s*,\s*([-\d.]+)\s*\}', block)
        outlines.append([(float(x)*1.8, float(y)*1.8) for x,y in points])
    assert outlines and all(len(path)>2 for path in outlines)
    artwork('ownship', outlines, width=5.2, size=1024)
    image = Image.open(source/'stores.png').convert('RGB')
    mask = Image.new('L', image.size)
    for y in range(198,344):
        for x in range(40,580):
            if 242<=x<=373 and 221<=y<=260:
                continue  # Live gun quantity and its box have their own elements.
            r,g,b = image.getpixel((x,y))
            mask.putpixel((x,y), max(0,g-max(r,b)-12))
    coverage_asset(mask, 'stores_frame', size=2048, square=False)


def main():
    font()
    artwork('unknown', [[(0,.63),(.63,0),(0,-.63),(-.63,0),(0,.63)]],width=6)
    artwork('aaa', [[(-.65,-.65),(.65,-.65),(.65,.16),(-.65,.16),(-.65,-.65)],[(0,.16),(.4,.76)]],width=7)
    artwork('box', [[(-.82,-.82),(.82,-.82),(.82,.82),(-.82,.82),(-.82,-.82)]],width=5)
    artwork('cursor', [[(-.8,0),(-.28,0)],[(.28,0),(.8,0)],[(0,.8),(0,.28)],[(0,-.28),(0,-.8)]],width=6)
    artwork('ring', circles=[(0,0,.98)],width=2.0,size=2048)
    ticks=[]
    for angle in range(0,360,10):
        a=math.radians(angle)
        inner=.91 if angle%30==0 else .94
        ticks.append([(inner*math.sin(a),inner*math.cos(a)),(.98*math.sin(a),.98*math.cos(a))])
    artwork('compass', ticks, [(0,0,.98)],width=1.6,size=2048)
    # AA range geometry uses the same origin/radius as Radar_Display.lua.
    arcs=[]
    for r in (1.25,.625):
        arc=[]
        for i in range(1441):
            a=i*math.pi/720
            point=(r*math.sin(a),-.40+r*math.cos(a))
            if abs(point[0])<.98 and -.93<point[1]<.92:
                arc.append(point)
            elif arc:
                arcs.append(arc);arc=[]
        if arc:arcs.append(arc)
    artwork('aa_grid',arcs,width=1.4,size=2048)
    # Neutral black reference surface; dynamic contents stay separate.
    background=Image.new('RGBA',(1024,1024),(0,0,0,255))
    dds(background,'background')
    artwork('station',circles=[(0,0,.68)],width=7)
    artwork('station_loaded',circles=[(0,0,.68)],width=80)
    gauge=[(.9*math.sin(math.radians(a)),.9*math.cos(math.radians(a))) for a in range(291)]
    artwork('gauge', [gauge], width=7)
    reference_artwork()
    sources={p.name:hashlib.sha256(p.read_bytes()).hexdigest()
             for p in sorted((ROOT/'tools/assets/mfd-reference').glob('*.png'))}
    (OUT/'manifest.json').write_text(json.dumps({'authoring':'source-extracted symbols, authored range geometry and project glyphs',
        'source_sha256':sources,
        'reference':'user cockpit screenshots and supplied aircraft, missile launcher and modern warship artwork',
        'mipmaps':'full RGBA8 chains',
        'source':'tools/build_mfd_textures.py', 'assets':sorted(p.name for p in OUT.glob('*.dds'))},indent=2)+'\n')
    print('Built',len(list(OUT.glob('*.dds'))),'MFD textures')


if __name__=='__main__':
    main()
