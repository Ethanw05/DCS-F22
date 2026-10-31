"""Render actual Lua HUD geometry and stroke glyphs with synthetic A/A inputs.

Flat optical-plane review, not a DCS screenshot or flight qualification.
"""
import argparse
import math
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT/'tests'), str(ROOT/'tests/cases')]
from test_amraam_workflow import display_host, hud_state
from test_hud_ground_designation import marker, hud, shown

S = 2
WIDTH, HEIGHT = 900*S, 1080*S
SCALE = 440*S/220
INK = (55, 255, 100)


def glyphs(host):
    definition = host.load('HUD/font.lua')
    ids = {chr(row[1]): row[2] for row in definition['chars'].values()}
    paths = {}
    for element in ET.parse(ROOT/'Cockpit/Scripts/HUD'/f"{definition['symb_storage']}.svg").iter():
        if not element.get('d'): continue
        tokens = re.findall(r'[MLZ]|[-+]?\d+(?:\.\d+)?', element.get('d'))
        strokes, stroke, i = [], [], 0
        while i < len(tokens):
            token = tokens[i]
            if token in ('M','L','Z'):
                if token=='M' and stroke:strokes.append(stroke);stroke=[]
                if token=='Z' and stroke:stroke.append(stroke[0]);strokes.append(stroke);stroke=[]
                i += 1
            else:
                stroke.append((float(token)/28.222222222,float(tokens[i+1])/28.222222222));i+=2
        if stroke:strokes.append(stroke)
        paths[element.get('id')]=strokes
    return {char:paths[name] for char,name in ids.items()}


def transform(h, nodes, node, cache):
    name=node['name']
    if name in cache:return cache[name]
    pos=node['init_pos'];x,y=(pos[1],pos[2]) if pos else (0,0)
    angle=0
    for row in (node['controllers'].values() if node['controllers'] else []):
        value=h.get(node['element_params'][row[2]+1]) or 0
        if row[1]=='move_left_right_using_parameter':x+=value*row[3]/.00055
        elif row[1]=='move_up_down_using_parameter':y+=value*row[3]/.00055
        elif row[1]=='rotate_using_parameter':angle+=value*row[3]
    if node['parent_element']:
        px,py,pa=transform(h,nodes,nodes[node['parent_element']],cache)
        x,y=px+x*math.cos(pa)-y*math.sin(pa),py+x*math.sin(pa)+y*math.cos(pa)
        angle+=pa
    cache[name]=(x,y,angle)
    return x,y,angle


def pixel(x,y):return WIDTH/2+x*SCALE, 460*S-y*SCALE


def draw_text(draw, node, text, origin, font):
    x,y,angle=origin
    gh,gw,spacing=(node['stringdefs'][i]/.00055 for i in (1,2,3))
    width=len(text)*gw+max(0,len(text)-1)*spacing
    left=-width if node['alignment']=='RightCenter' else 0 if node['alignment']=='LeftCenter' else -width/2
    for index,char in enumerate(text):
        if char==' ':continue
        paths=font[char]  # Missing glyphs must fail the preview.
        all_points=[p for path in paths for p in path]
        cx=(min(p[0] for p in all_points)+max(p[0] for p in all_points))/2
        cy=(min(p[1] for p in all_points)+max(p[1] for p in all_points))/2
        for path in paths:
            points=[]
            for gx,gy in path:
                dx=left+index*(gw+spacing)+gw/2+(gx-cx)*gw/12
                dy=-(gy-cy)*gh/20
                points.append(pixel(x+dx*math.cos(angle)-dy*math.sin(angle),
                                    y+dx*math.sin(angle)+dy*math.cos(angle)))
            if len(points)>1:draw.line(points,fill=INK,width=S)


def render(name, state, output):
    h=marker();h.seed(state);nodes=hud(h);font=glyphs(h)
    image=Image.new('RGB',(WIDTH,HEIGHT),(10,23,31));draw=ImageDraw.Draw(image)
    cache={}
    for node in nodes.values():
        if not shown(h,nodes,node['name']) or node['isvisible'] is False:continue
        origin=transform(h,nodes,node,cache);x,y,angle=origin
        if node['kind']=='ceMeshPoly':
            points=[pixel(x+v[1]*math.cos(angle)-v[2]*math.sin(angle),
                          y+v[1]*math.sin(angle)+v[2]*math.cos(angle)) for v in node['vertices'].values()]
            indices=list(node['indices'].values())
            for start in range(0,len(indices),3):
                draw.polygon([points[i] for i in indices[start:start+3]],fill=INK)
        elif node['kind']=='ceStringSLine':
            text=node['value']
            if text is None:text=node['formats'][1] % (h.get(node['element_params'][1]))
            if text:draw_text(draw,node,text,origin,font)
    draw.text((35*S,30*S),name,fill=(220,231,240),font_size=23*S)
    draw.text((35*S,HEIGHT-50*S),'Actual Lua geometry / synthetic inputs / flat optical plane',
              fill=(143,164,181),font_size=15*S)
    image=image.resize((WIDTH//S,HEIGHT//S),Image.Resampling.LANCZOS)
    image.save(output/(name+'.png'))
    return image


def scenarios():
    flight=dict(HUD_HEADING_DISPLAY=270,HUD_HEADING_DISPLAY_VALID=1,HUD_REFERENCE_ATTITUDE_VALID=1,
        HUD_TICK_M20=250,HUD_TICK_M10=260,HUD_TICK_C00=270,HUD_TICK_P10=280,HUD_TICK_P20=290,
        HUD_ALT_FT=25000,HUD_CAS=420,IAS=420,VV=0,RADALT=22000,HUD_TAS=570,MACH=.92,GFORCE=1,
        HUD_AOA_DEG=3.1,HUD_G_MAX=4.2,HUD_FPM_VALID=1,HUD_AIRDATA_VALID=1,
        HUD_ALT_VALID=1,HUD_AOA_VALID=1,HUD_HEADING_REFERENCE='M',F22_AP_STATUS_TEXT='',F22_WEAPON_COUNT=5,
        HUD_TD_BOX_VALID=1,HUD_TD_LOCKED=1,HUD_TD_X=.10,HUD_TD_Y=.04)
    result={}
    for name,distance in [('01-target-outside-range',40),('02-target-shoot',10),
                          ('03-post-launch-support',10),('04-minimum-range',.5),('05-visual-maddog',0)]:
        computer=display_host();computer.seed({'F22_FC_RANGE_NM':distance,
            'F22_FC_SHOOT':int(1<=distance<=25),'F22_FC_TURN_WINDOW':int(1<=distance<=12),
            'F22_FC_TOO_CLOSE':int(0<distance<1),'F22_MRM_VISUAL':int(distance==0)})
        computer.update()
        state=hud_state(**flight)
        state.update(dict(computer.state['values'].items()))
        state.update(flight)
        state.update(F22_WEAPON_NAME='AIM-120C',HUD_ARMED=1,F22_RADAR_MODE_CODE=3,
            F22_FC_CLOSURE_KTS=650,F22_AAM_PRE_TOF=30,F22_AAM_PRE_ACT=20)
        scale=max(distance*1.2,25*1.2,1)
        state.update(F22_FC_DLZ_SCALE_NM=scale,F22_FC_DLZ_MIN_Y=1/scale*.46,
            F22_FC_DLZ_MAX_Y=25/scale*.46,F22_FC_DLZ_TURN_Y=12/scale*.46,
            F22_FC_DLZ_RANGE_Y=distance/scale*.46,F22_FC_WAIT_VALID=int(distance>25),
            F22_FC_WAIT_SECONDS=42)

        if name.startswith('03'):
            state.update(F22_FC_MISSILES=3,
                F22_AAM_SHOT_00_VALID=1,F22_AAM_SHOT_00_SEQUENCE=3,F22_AAM_SHOT_00_PHASE=2,
                F22_AAM_SHOT_00_TIME_VALID=1,F22_AAM_SHOT_00_SECONDS=10,
                F22_AAM_SHOT_01_VALID=1,F22_AAM_SHOT_01_SEQUENCE=1,F22_AAM_SHOT_01_PHASE=3,
                F22_AAM_SHOT_01_TIME_VALID=1,F22_AAM_SHOT_01_SECONDS=8,
                F22_AAM_SHOT_02_VALID=1,F22_AAM_SHOT_02_SEQUENCE=2,F22_AAM_SHOT_02_PHASE=2,
                F22_AAM_SHOT_02_TIME_VALID=1,F22_AAM_SHOT_02_SECONDS=5)

        if distance==0:
            state.update(HUD_TD_VALID=0,HUD_TD_BOX_VALID=0,F22_FC_TARGET_VALID=0,F22_AAM_VISIBLE=0,F22_FC_DLZ_VALID=0)
        result[name]=state
    return result


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output',type=Path,required=True)
    args=parser.parse_args();args.output.mkdir(parents=True,exist_ok=True)
    images=[render(name,state,args.output) for name,state in scenarios().items()]
    sheet=Image.new('RGB',(900*3,1080*2),(10,23,31))
    for i,image in enumerate(images):sheet.paste(image,((i%3)*900,(i//3)*1080))
    sheet.save(args.output/'amraam-contact-sheet.png')
    print(f'Rendered {len(images)} production HUD states to {args.output}')
