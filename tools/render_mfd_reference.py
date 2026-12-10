"""Render the actual MFD Lua and DDS assets with explicitly synthetic inputs.

This is an offline layout check, not a DCS/VR or sensor qualification. Draws the
texture UVs, parameter gates and button labels. Native stroke glyphs are
rasterized only for this offline preview; DCS renders them as scalable text.
"""
from pathlib import Path
import argparse
import json
import math
import sys
from PIL import Image, ImageChops, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/'tests'))
from host import Host
from build_mfd_textures import glyph_masks


def plain(value):
    if hasattr(value,'items'):
        rows=list(value.items())
        if rows and all(isinstance(k,int) for k,_ in rows):
            return [plain(v) for k,v in sorted(rows)]
        return {k:plain(v) for k,v in rows}
    return value


def make_host():
    h=Host()
    h.execute('''
        FOV=1;MILLYRADIANS=2
        h_clip_relations={REWRITE_LEVEL=1,INCREASE_IF_LEVEL=2,COMPARE=3}
        function SetScale(_)end
        function GetScale()return .08 end
        function GetAspect()return 1 end
        preview_order={};preview_materials={};local sequence=0
        function MakeMaterial(file,color)
            sequence=sequence+1;local name='PREVIEW_'..sequence
            preview_materials[name]={file=file,color=color};return name
        end
        function MakeFont(_,_,name)return name end
        local load=dofile
        function dofile(path)
            if path=='common/elements_defs.lua'then return end
            return load(path)
        end
        local add=Add
        function Add(element)add(element);preview_order[#preview_order+1]=element end
    ''')
    h.load('materials.lua')
    return h


def scenario(h, panel, page, view=0):
    h.seed(dict(MFD_OPACITY=1,F22_MFD_LABEL_ONE=1,HUD_MODE=2,RADAR_PWR=1,
        F22_AG_RADAR_PAGE=0,F22_RADAR_HEADING_DEG=8,F22_RADAR_RANGE_NM=40,
        F22_RADAR_HALF_RANGE_NM=20,F22_RADAR_MODE_CODE=2,F22_RADAR_SEARCH_WIDTH_DEG=120,
        F22_RADAR_SEARCH_HEIGHT_DEG=60,F22_RADAR_COVERAGE_VALID=1,F22_RADAR_COVERAGE_ROT=math.pi/3,
        F22N_RADAR_MODE=1,F22_DEF_OV_CURRENT=1,F22_DEF_OV_RANGE_VALID=1,F22_DEF_OV_RANGE_NM=80,
        F22_DEF_DISPLAY_RANGE_NM=80,F22_EW_BACKEND_READY=1,F22_RWR_POWER=1,
        F22_CHAFF_COUNT=72,F22_FLARE_COUNT=36,F22_CM_MODE=3,F22_CM_NORMAL_BANK=1,
        F22_CM_SYSTEM=2,F22_CM_READY=1,F22_CM_AUTO_AVAILABLE=1,F22_RADAR_SELECTED_VALID=1,
        F22_RADAR_SELECTED_RANGE_NM=25.4,F22_RADAR_CURSOR_X=.25,F22_RADAR_CURSOR_Y=.20,
        F22_ENGINE_L_RPM_VALID=1,F22_ENGINE_R_RPM_VALID=1,RPM_L=94,RPM_R=94,
        F22_ENGINE_L_THRUST_VALID=1,F22_ENGINE_R_THRUST_VALID=1,
        F22_ENGINE_L_THRUST_PERCENT_VALID=1,F22_ENGINE_R_THRUST_PERCENT_VALID=1,
        L_THRUST_KLBF=35,R_THRUST_KLBF=35,L_THRUST_PCT=100,R_THRUST_PCT=100,
        F22_GUN_AMMO_VALID=1,F22_GUN_AMMO_COUNT=480,F22_SMS_LABEL=11,
        F22_SMS_PROFILE=1,F22_SMS_AVAILABLE=8,F22_SMS_STORE_1_LABEL=11,
        F22_SMS_STORE_1_INDEX=1,F22_SMS_STORE_1_SELECTED=1,
        F22_SMS_MODE_AVAILABLE_2=1,F22_SMS_MODE_AVAILABLE_3=1,
        F22_SMS_AA_CONTEXT=0,HUD_AG_SUBMODE=3,ARM_STATUS=1))
    if page==6:h.seed(dict(HUD_MODE=7))
    for i,(x,y,kind,aff,label) in enumerate([(-.27,.55,2,-1,106),(.11,.34,2,-1,106),
        (-.02,.45,1,0,30),(.25,.25,1,0,30),(-.41,-.35,4,-1,108),(-.17,-.48,1,1,29)],1):
        for k,v in dict(VALID=1,ALPHA=1,PULSE=1,X=x,Y=y,KIND=kind,AFFILIATION=aff,LABEL_CODE=label,
                       VECTOR_VALID=int(kind==1),VECTOR_LEN=.045,VECTOR_ROT=-.5+i*.3).items():
            h.seed({f'F22_DEF_OV_{i:02}_{k}':v})
    for i,(x,y) in enumerate([(-.19,.38),(.02,.31),(.37,.43)],1):
        h.seed({f'F22_SCOPE_{i:02}_{k}':v for k,v in dict(VALID=1,X=x,Y=y,AFFILIATION=0,
            VECTOR_ROT=-.5+i*.45,VECTOR_LEN=.05,VECTOR_VALID=1,
            SELECTED=int(i==2),ALT_VALID=0,LABEL_CODE=30).items()})
    for station in [0,10,2,3,4,6,7,8]:
        h.seed({f'F22_SMS_STATION_{station:02}_{k}':v for k,v in dict(PRESENT=1,COUNT=1,LABEL=11).items()})
    h.load('Systems/Radar_Display.lua').compass(math.radians(8),lambda k,v:h.seed({k:v}))
    h.execute('preview_get=function(k)return get_param_handle(k):get()end')
    route=h.load('Systems/Display_Routing.lua')
    h.seed({route.flag(panel,shown):1 for shown in list(route.suffix.keys()) if route.shows(shown,page)})
    h.seed({'F22_DEF_DETAIL_'+panel:view if page==13 else 0,
            'F22_SMS_UI_PAGE_'+panel:view if page==6 else 0,'F22_'+panel+'_VIEW':view})
    controls=h.load('Systems/MFD_Controls.lua').for_page(page,view,h.env.preview_get,panel)
    layout=h.load('MFD_COMMON/display_layout.lua')
    for button in range(1,21):
        a=controls[button];label=a['label'] if a else ''
        label=label or ''
        h.seed({f'F22_MFD_{panel}_KEY_{button}':label,
                f'F22_MFD_{panel}_SEL_{button}':int(bool(a and a['selected'])),
                f'F22_MFD_{panel}_SPAN_{button}':layout.label_span(label)})
    h.load('MFD_COMMON/formats.lua')(panel)


def srgb(color):
    def byte(v):
        v=max(0,min(1,v/255))
        return round(255*(12.92*v if v<=.0031308 else 1.055*v**(1/2.4)-.055))
    return tuple(byte(v) for v in color[:3])


def render(h,size):
    supersample=2;pixels=size*supersample;factor=pixels/2
    image=Image.new('RGBA',(pixels,pixels),(0,0,0,255))
    elements=[plain(h.state.elements[h.env.preview_order[i]]) for i in range(1,len(h.env.preview_order)+1)]
    lookup={e['name']:e for e in elements};cache={};textures={};used=set()
    materials=plain(h.env.preview_materials);colors=plain(h.env.materials)
    fonts=plain(h.env.fonts);params=dict(h.state['values'].items());stroke_masks={}
    def resolve(e):
        if id(e) in cache:return cache[id(e)]
        x,y=(e.get('init_pos')or[0,0])[:2]
        a=math.radians((e.get('init_rot')or[0])[0]);opacity=1;value=e.get('value','')
        fields=e.get('element_params',[]);vertices=e.get('vertices')
        for c in e.get('controllers',[]):
            v=params.get(fields[int(c[1])],0) if len(c)>1 and c[0]!='line_object_set_point_using_parameters' else 0
            if c[0]=='parameter_in_range' and not c[2]<=v<=c[3]:opacity=0
            elif c[0]=='opacity_using_parameter':opacity*=v
            elif c[0]=='move_left_right_using_parameter':x+=v*c[2]/.08
            elif c[0]=='move_up_down_using_parameter':y+=v*c[2]/.08
            elif c[0]=='rotate_using_parameter':a+=v*c[2]
            elif c[0]=='text_using_parameter':value=(e.get('formats')or['%s'])[int(c[2])]%v
            elif c[0]=='line_object_set_point_using_parameters':
                vertices=[list(p) for p in vertices]
                vertices[int(c[1])]=[params.get(fields[int(c[2])],0)*c[4]/.08,params.get(fields[int(c[3])],0)*c[5]/.08]
        parent=e.get('parent_element')
        if parent and parent in lookup:
            px,py,pa,po,_,_=resolve(lookup[parent]);x,y=px+x*math.cos(pa)-y*math.sin(pa),py+x*math.sin(pa)+y*math.cos(pa)
            a+=pa;opacity*=po
        result=(x,y,a,opacity,value,vertices);cache[id(e)]=result;return result
    def open_texture(path):
        if path not in textures:textures[path]=Image.open(path).convert('RGBA')
        used.add(path);return textures[path]
    def paste(ink,x,y,a,opacity,color,alignment='CenterCenter'):
        tint=Image.new('RGBA',ink.size,(*color,round(255*max(0,min(1,opacity)))))
        ink=ImageChops.multiply(ink,tint)
        if a:ink=ink.rotate(math.degrees(a),expand=True,resample=Image.Resampling.BICUBIC)
        left=factor+x*factor-ink.width/2
        if alignment.startswith('Left'):left=factor+x*factor
        if alignment.startswith('Right'):left=factor+x*factor-ink.width
        image.alpha_composite(ink,(round(left),round(factor-y*factor-ink.height/2)))
    for e in elements:
        x,y,a,opacity,value,vertices=resolve(e)
        if opacity<=0 or e.get('isvisible') is False:continue
        material=materials.get(e.get('material'),{})
        color=srgb(material.get('color')or colors.get(e.get('material'))or[255,255,255,255])
        if e['kind']=='ceTexPoly':
            path=material.get('file')
            if not path or not Path(path).is_file():continue # native live video is not faked
            texture=open_texture(path);uv=e['tex_coords']
            box=(min(p[0] for p in uv)*texture.width,min(p[1] for p in uv)*texture.height,
                 max(p[0] for p in uv)*texture.width,max(p[1] for p in uv)*texture.height)
            width=max(1,round((max(p[0] for p in vertices)-min(p[0] for p in vertices))*factor))
            height=max(1,round((max(p[1] for p in vertices)-min(p[1] for p in vertices))*factor))
            cx=(max(p[0] for p in vertices)+min(p[0] for p in vertices))/2
            cy=(max(p[1] for p in vertices)+min(p[1] for p in vertices))/2
            ink=texture.crop(box).resize((width,height),Image.Resampling.LANCZOS)
            paste(ink,x+cx*math.cos(a)-cy*math.sin(a),y+cx*math.sin(a)+cy*math.cos(a),a,opacity,color)
        elif e['kind'] in ('ceStringPoly','ceStringSLine') and value:
            resource=fonts.get(e['material'])
            if not resource:continue
            descriptor,_,rgb=resource;color=srgb(rgb)
            stroke=descriptor.get('class')=='ceSLineFont'
            texture=None if stroke else open_texture(descriptor['texture'])
            rows=descriptor['chars'];columns=1 if stroke else descriptor['size'][0]
            glyphs={int(row[0]):index for index,row in enumerate(rows)}
            if not stroke:
                cellw=texture.width/columns;cellh=texture.height/descriptor['size'][1]
            height=max(1,round(e['stringdefs'][0]/.08*factor))
            width=max(1,round(e['stringdefs'][1]/.08*factor))
            spacing=max(0,round(e['stringdefs'][2]/.08*factor))
            lines=str(value).split('\n');lineheight=height
            strip=Image.new('RGBA',(max(1,max(len(line) for line in lines)*(width+spacing)),lineheight*len(lines)))
            for row,line in enumerate(lines):
                for col,ch in enumerate(line):
                    index=glyphs.get(ord(ch))
                    if index is None:continue
                    if stroke:
                        weight=descriptor.get('thickness',1.2)
                        if weight not in stroke_masks:stroke_masks[weight]=glyph_masks(weight)
                        mask=stroke_masks[weight].get(rows[index][1])
                        if mask is None:continue
                        ink=Image.new('RGBA',(width,height),'white')
                        ink.putalpha(mask.resize((width,height),Image.Resampling.LANCZOS))
                    else:
                        gx=index%columns*cellw;gy=index//columns*cellh
                        ink=texture.crop((gx,gy,gx+cellw,gy+cellh)).resize((width,height),Image.Resampling.LANCZOS)
                    strip.alpha_composite(ink,(col*(width+spacing),row*lineheight))
            paste(strip,x,y,a,opacity,color,e.get('alignment','CenterCenter'))
        elif vertices and e['kind'] in ('ceSMultiLine','ceSimpleLineObject','ceMeshPoly'):
            points=[(factor+(x+vx*math.cos(a)-vy*math.sin(a))*factor,
                     factor-(y+vx*math.sin(a)+vy*math.cos(a))*factor) for vx,vy,*_ in vertices]
            draw=ImageDraw.Draw(image)
            if e['kind']=='ceMeshPoly':
                indices=e.get('indices',[])
                for i in range(0,len(indices)-2,3):draw.polygon([points[indices[i+j]] for j in range(3)],fill=color)
            else:
                indices=e.get('indices')or[0,1]
                width=max(1,round(e['width']/.08*factor)) if e.get('width') else max(1,round(e.get('thickness',1.2)*supersample))
                if e['kind']=='ceSimpleLineObject':
                    draw.line(points,fill=color,width=width,joint='curve')
                else:
                    for i in range(0,len(indices)-1,2):draw.line([points[indices[i]],points[indices[i+1]]],fill=color,width=width)
    return image.convert('RGB').resize((size,size),Image.Resampling.LANCZOS),sorted(used)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output',type=Path,required=True)
    args=parser.parse_args();args.output.mkdir(parents=True,exist_ok=True)
    views=[('AA','LMFD',1,0),('TSD','PMFD',1,0),('DEF','RMFD',13,0),('WPN','CMFD',6,0),
           ('NAV','LMFD',7,0),('DEF-program','RMFD',13,1)]
    previews=[];records=[]
    for name,panel,page,view in views:
        host=make_host();scenario(host,panel,page,view)
        image,assets=render(host,800);image.save(args.output/(name+'.png'))
        small=image.resize((400,400),Image.Resampling.LANCZOS);small.save(args.output/(name+'-400.png'))
        previews.append(image);records.append(dict(page=name,assets=assets))
    sheet=Image.new('RGB',(2400,1680),(12,16,20));draw=ImageDraw.Draw(sheet)
    font=ImageFont.truetype('C:/Windows/Fonts/segoeui.ttf',22)
    for i,(image,entry) in enumerate(zip(previews,views)):
        x=i%3*800;y=i//3*840
        draw.text((x+16,y+8),entry[0]+' / ACTUAL LUA + DDS / SYNTHETIC DATA',font=font,fill='white')
        sheet.paste(image,(x,y+40))
    sheet.save(args.output/'contact-sheet.png')
    (args.output/'render-manifest.json').write_text(json.dumps(records,indent=2)+'\n')
    print('Rendered',len(records),'actual MFD pages:',args.output)


if __name__=='__main__':main()
