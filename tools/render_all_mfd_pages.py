"""Render every routed MFD format/subpage with explicit synthetic inputs.

No simulator input or installed files are changed. This is layout evidence;
native filtering, stencil clipping and live radar video require DCS.
"""
from pathlib import Path
import argparse
import html
import json
import math
import subprocess
import zipfile
from PIL import Image, ImageDraw, ImageFont
from render_mfd_reference import ROOT, make_host, scenario, render, plain


def cases():
    result = []
    def add(group, name, page, view=0, **values):
        panel = 'RMFD' if page == 13 else 'CMFD' if page == 6 else 'PMFD' if page == 1 else 'LMFD'
        result.append(dict(group=group, name=name, panel=panel, page=page, view=view, values=values))
    add('Main formats', 'Format menu', 0)
    add('Main formats', 'Air radar - RWS', 1)
    add('Main formats', 'Navigation', 7)
    add('Main formats', 'Stores - air to ground', 6)
    add('Main formats', 'Defensive overview', 13)
    for name, page in [('Attitude', 11), ('Engines', 8), ('Flight controls', 9), ('Fuel', 10), ('Start checklist', 12), ('IRST', 14)]:
        add('Main formats', name, page)
    add('Air radar', 'TWS', 1, F22_RADAR_MODE_CODE=3, F22N_RADAR_MODE=2)
    add('Air radar', 'Velocity search', 1, F22_RADAR_VSR_ACTIVE=1, F22_RADAR_VSR_SELECTED=1,
        F22_RADAR_VSR_READY=1, F22_RADAR_VSR_MAX_KTS=1200, F22_RADAR_VSR_MIN_KTS=-600,
        F22_RADAR_VSR_MID_KTS=300, F22_RADAR_VSR_UPPER_KTS=750, F22_RADAR_VSR_CURSOR_KTS=520)
    add('Air radar', 'Radar setup', 1, 1)
    add('Air radar', 'Donor controls', 1, 6)
    ground = dict(HUD_MODE=7, F22_AG_RADAR_PAGE=1, F22_AG_GAIN_INDEX=5,
        F22_AG_RADAR_OPERATING=1, F22_AG_RADAR_RANGE_NM=40, F22_AG_RADAR_WIDTH_DEG=120,
        F22_AG_RANGE_AVAILABLE=1, F22_AG_OPTIONS_AVAILABLE=1, F22_AG_EXP1_AVAILABLE=1,
        F22_AG_CURSOR_SHOW=1, F22_AG_CURSOR_X=.12, F22_AG_CURSOR_Y=.2,
        F22_AG_VIDEO_READY=0, F22_AG_VIDEO_QUALIFIED=0, F22_AG_PLOT_SHOW=1)
    for name, mode in [('Ground map', 1), ('Ground moving targets', 2), ('Ground track', 3),
                       ('Sea search', 4), ('Sea track', 5), ('Terrain avoidance', 6), ('Air to ground ranging', 7)]:
        add('Ground radar', name, 1, **dict(ground, F22_AG_MODE=mode))
    for expansion in range(1, 4):
        add('Ground radar', 'Map expansion ' + str(expansion), 1,
            **dict(ground, F22_AG_MODE=1, F22_AG_EXPANSION=expansion))
    add('Ground radar', 'Radar data', 1, 2, **dict(ground, F22_AG_MODE=1, F22_AG_FAST_AVAILABLE=1))
    add('Ground radar', 'Ground modes', 1, 3, **dict(ground, F22_AG_MODE=1))
    for view, name in enumerate(['Waypoint data', 'TACAN data', 'ILS data', 'Mark and arrival'], 1):
        add('Navigation', name, 7, view)
    add('Stores', 'Air to air stores', 6, HUD_MODE=2, F22_SMS_AA_CONTEXT=1)
    add('Stores', 'Gun selected', 6, HUD_AG_SUBMODE=1)
    for view, name in enumerate(['Edit weapon profile', 'Bay doors', 'Target coordinates', 'Delivery modes'], 1):
        add('Stores', name, 6, view)
    add('Defensive', 'Countermeasure programming', 13, 1)
    for view, name in enumerate(['Taxi checklist', 'Takeoff checklist', 'Landing checklist',
                                  'Shutdown checklist', 'Fault recall', 'Fault reference'], 1):
        add('Checklists', name, 12, view)
    return result


def seed_samples(host):
    host.seed(dict(MAIN_POWER=1, AOA=3.5, GFORCE=1, FUEL=12000, FUELT=0, FUELTOTAL=12000,
        RPM_L=94, RPM_R=94, L_RPM_COLOR=.5, R_RPM_COLOR=.5,
        EGT_L=650, EGT_R=650, OIL_L=75, OIL_R=75,
        L_FF_VALUE=4500, R_FF_VALUE=4500, L_HYD_VALUE=3000, R_HYD_VALUE=3000,
        F22_FCS_DISPLAY_VALID=1, F22_FCS_MODE_VALUE=0, F22_GCAS_DISPLAY_VALID=1,
        F22_GCAS_STATE_VALUE=1, F22_PRIMARY_ATTITUDE_VALID=1, F22_SIDE_HEADING_VALID=1,
        F22_SIDE_IAS_VALID=1, IAS=350, F22_SIDE_BARO_VALID=1, BAROALT=12000, NAV=8,
        F22_NAV_COMPASS_VALID=1, F22_NAV_DISPLAY_VALID=1, F22_NAV_GUIDANCE_VALID=1,
        F22_NAV_COMPASS_ROT=math.radians(8), F22_NAV_SCALE_NM=40,
        F22_NAV_HEADING_TEXT='008 DEG', F22_NAV_SOURCE_TEXT='WYPT', F22_NAV_TO_FROM='TO',
        F22_NAV_CDI_SCALE_TEXT='5 NM', F22_NAV_FIX_TEXT='WP 02 - SAMPLE',
        F22_NAV_BRG_TEXT='BRG 035', F22_NAV_DIST_TEXT='DIST 24.5 NM',
        F22_NAV_ALT_TEXT='ALT 12000 FT', F22_NAV_TTG_TEXT='TTG 03:40',
        F22_NAV_POINT_LABEL='WAYPOINT 02', F22_NAV_FIX_LAT_TEXT='N 42 10.200',
        F22_NAV_FIX_LON_TEXT='E 042 30.500', F22_NAV_FIX_ELEV_TEXT='1200 FT',
        F22_NAV_POINT_NAME_TEXT='SAMPLE WAYPOINT', F22_NAV_COURSE_TEXT='CRS 035',
        F22_NAV_XTK_TEXT='XTK 0.2 NM', F22_NAV_CRS_TEXT='COURSE 090',
        F22_TCN_TUNE_TEXT='44X T/R', F22_ILS_TUNE_TEXT='110.30 MHZ', F22_TCN_MODE=1,
        F22_NAV_TCN_BRG_AVAILABLE=1, F22_NAV_TCN_RANGE_AVAILABLE=1,
        F22_NAV_TCN_BRG_TEXT='BRG 090', F22_NAV_TCN_DIST_TEXT='DME 18.2',
        F22_NAV_MARK_TEXT='MARK 01', F22_NAV_MARK_LAT_TEXT='N 42 10.200',
        F22_NAV_MARK_LON_TEXT='E 042 30.500', F22_NAV_MARK_ALT_TEXT='ALT 12000 FT',
        F22_NAV_CLOCK_TEXT='UTC 12:30:00', F22_NAV_ARRIVAL_TEXT='ARRIVAL 12:40:00',
        F22_NAV_TIMING_DEST_TEXT='DEST WP 02', F22_NAV_TIMING_TEXT='TIME +00:20',
        F22_NAV_AUTO_TEXT='AUTO', F22_NAV_ROUTE_SELECTED=1,
        F22_WEAPON_NAME='AIM-120C', F22_WEAPON_COUNT=6, F22_WEAPON_KIND=1,
        F22_SMS_QUANTITY=2, F22_SMS_PAIR=1, F22_SMS_INTERVAL_MS=100,
        F22_SMS_TARGET_STATION_DISPLAY=3, F22_SMS_MISSION_SLOT=1,
        F22_SMS_TARGET_GEO_VALID=1, F22_SMS_TARGET_VALID=1, F22_SMS_TARGET_ELEV_FT=1200,
        F22_SMS_TARGET_LAT_TEXT='N 42 10.200', F22_SMS_TARGET_LON_TEXT='E 042 30.500',
        F22_CM_PROGRAM_SELECTED=1, F22_CM_PROGRAM_CHAFF=2, F22_CM_PROGRAM_FLARE=2,
        F22_CM_PROGRAM_INTERVAL=.5, F22_CM_PROGRAM_CYCLES=4,
        F22_IRST_STATUS=6, F22_IRST_POWER=1, F22_IRST_READY=1, F22_IRST_WIDTH=45,
        F22_IRST_COUNT=0, F22_ENGINE_L_STATUS='L ENGINE RUN', F22_ENGINE_R_STATUS='R ENGINE RUN',
        F22_ENGINE_L_CONTROL='L CONTROL AUTO', F22_ENGINE_R_CONTROL='R CONTROL AUTO',
        F22_REFERENCE_FUEL='FUEL 12000 LB', F22_REFERENCE_MASS='MASS 48000 LB',
        F22_REFERENCE_TRIM='TRIM SET', F22_REFERENCE_GEAR='GEAR UP',
        F22_FAULT_SELECTED_TEXT='NO FAULT SELECTED'))
    for side in ['L', 'R']:
        for field in ['RPM', 'EGT', 'OIL', 'FLOW', 'HYD', 'NOZZLE']:
            host.seed({f'F22_ENGINE_{side}_{field}_VALID':1})
    for i in range(1, 9):
        host.seed({f'F22_FAULT_LINE_{i}':'NO ACTIVE FAULTS' if i == 1 else ''})
    for i in range(1, 5):
        host.seed({f'F22_FAULT_REFERENCE_{i}':''})
    for i, (x, y) in enumerate([(-.2, -.1), (.1, .25), (.25, .4)], 1):
        host.seed({f'F22_NAV_PT_{i:02d}_{key}':value for key,value in
            dict(VALID=1, X=x, Y=y, ID=i, ACTIVE=int(i==2)).items()})



def seed_threat_examples(host):
    # Explicitly synthetic mission/launch inputs run through the actual producers.
    host.sensor('getSelfCoordinates', (0, 3500, 0))
    host.sensor('getHeading', -math.radians(8))
    host.load('Systems/Planned_Threat_System.lua')
    host.env.post_initialize()
    host.env.SetCommand(11280, 1)
    for i, (north, east, radius) in enumerate([(33000, -12000, 10300), (42000, 8000, 12000)], 1):
        host.env.SetCommand(11281, i)
        for j, value in enumerate([north, east, radius, 0, 0, 2*math.pi], 11282):
            host.env.SetCommand(j, value)
        host.env.SetCommand(11288, i)
    host.env.SetCommand(11289, 2)
    host.update()
    host.seed(dict(F22_LAUNCH_FRAME_SEQUENCE=2, F22_LAUNCH_FRAME_SCHEMA=1,
                   F22_LAUNCH_FRAME_TIME=20, F22_LAUNCH_EVENTS_READY=1))
    host.execute('''
        local fly=dofile(LockOn_Options.script_path..'Systems/Missile_Flyout.lua').new(
            function(n)return get_param_handle(n):get()end,
            function(n,v)get_param_handle(n):set(v)end)
        local shots={{target=1,mode=2,visual=false,born=10,estimate_time=10,flyout_source_valid=true,
            launch_tof=40,launch_act=25,sequence=1}}
        local function target()return {position={40000,3500,10000},age=0}end
        fly:update(shots,target,{north=0,east=0,heading=math.rad(8)},20,true,2)
    ''')
    host.seed({f'F22_DEF_OV_07_{key}': value for key, value in dict(
        VALID=1, ALPHA=1, PULSE=1, KIND=5, AFFILIATION=0, ALERT=1,
        MWS_CURRENT=1, X=.55, Y=-.3).items()})


def configure(case):
    host = make_host()
    scenario(host, case['panel'], case['page'], case['view'])
    seed_samples(host)
    host.seed(case['values'])
    if case['page'] in (1, 13):
        seed_threat_examples(host)
    # Publish labels, gates and subpage state through the real controller.
    host.execute("preview_controller=dofile(LockOn_Options.script_path..'Systems/MFD_Controller.lua').new(get_param_handle,function()end,function()end); preview_controller:update(true,false)")
    index = ['LMFD', 'RMFD', 'CMFD', 'PMFD'].index(case['panel']) + 1
    host.env.preview_controller.panels[index].page = case['page']
    host.env.preview_controller.panels[index].view = case['view']
    host.execute('preview_controller:publish()')
    # Unspecified text fields show unavailable rather than an invented zero.
    for element in host.state.elements.values():
        record = plain(element)
        for control in record.get('controllers', []):
            if control[0] != 'text_using_parameter':
                continue
            fmt = (record.get('formats') or ['%s'])[int(control[2])]
            parameter = record['element_params'][int(control[1])]
            if fmt.endswith('s') and host.get(parameter) is None:
                host.seed({parameter:'---'})
    return host


def publish(output, records):
    font = ImageFont.truetype('C:/Windows/Fonts/segoeui.ttf', 22)
    sheets = []
    for start in range(0, len(records), 6):
        batch = records[start:start+6]
        sheet = Image.new('RGB', (1800, math.ceil(len(batch)/3)*650), '#11181e')
        draw = ImageDraw.Draw(sheet)
        for i, row in enumerate(batch):
            x, y = i%3*600, i//3*650
            draw.text((x+12,y+6), row['title'], font=font, fill='white')
            with Image.open(output/row['file']) as img:
                sheet.paste(img.resize((600,600),Image.Resampling.LANCZOS),(x,y+44))
        name = f'contact-sheet-{start//6+1:02}.jpg'
        sheet.save(output/name, quality=95)
        sheets.append(name)
    cards = ''.join(f'<a class="card" data-group="{html.escape(r["group"])}" href="{r["file"]}" target="_blank"><img loading="lazy" src="{r["file"]}"><strong>{html.escape(r["title"])}</strong><span>{html.escape(r["group"])} · {r["panel"]} · view {r["view"]}</span></a>' for r in records)
    options = ''.join(f'<option>{html.escape(group)}</option>' for group in dict.fromkeys(r['group'] for r in records))
    page = '''<!doctype html><meta charset="utf-8"><title>F-22 MFD gallery</title>
<style>body{background:#10161c;color:#eef3f6;font:16px system-ui;margin:28px}h1{margin-bottom:8px}p{max-width:1050px;line-height:1.5;color:#b9c7d2}select{padding:10px;background:#202c36;color:white;border:1px solid #536472;margin:12px 0 24px}.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(360px,1fr));gap:22px}.card{background:#17212a;border:1px solid #344653;border-radius:8px;overflow:hidden;color:white;text-decoration:none}.card img{width:100%;display:block;background:black}.card strong,.card span{display:block;margin:12px}.card span{color:#a4b8c5;font-size:14px}[hidden]{display:none}</style>
<h1>F-22 MFD pages</h1><p>Current Lua layouts with synthetic example data. Click an image for the full 1200-pixel render. These are offline previews, not DCS screenshots: live ground-radar video is unavailable, and native font filtering and stencil clipping may differ. Repeated modes here are previews of existing states, not added menu pages.</p>
<select aria-label="Page group" onchange="document.querySelectorAll('.card').forEach(c=>c.hidden=this.value!=='All pages'&&c.dataset.group!==this.value)"><option>All pages</option>''' + options + '</select><div class="grid">' + cards + '</div>'
    (output/'index.html').write_text(page, encoding='utf-8')
    manifest = dict(commit=subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True).strip(),
        source_changes=subprocess.check_output(['git','status','--short','--','Cockpit/Scripts',
            'tools/render_mfd_reference.py','tools/render_all_mfd_pages.py'],cwd=ROOT,text=True),
        synthetic=True, limitation='Offline layout approximation; native clipping/filtering and live video require DCS.',
        pages=records, sheets=sheets)
    (output/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
    with zipfile.ZipFile(output/'F22-MFD-all-pages.zip','w',zipfile.ZIP_DEFLATED) as archive:
        for name in ['index.html','manifest.json']+sheets+[r['file'] for r in records]:
            archive.write(output/name,name)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output',type=Path,required=True)
    parser.add_argument('--limit',type=int,default=0,help='Render a bounded initial sample for inspection')
    args=parser.parse_args();args.output.mkdir(parents=True,exist_ok=True)
    entries=cases();entries=entries[:args.limit] if args.limit else entries
    records=[]
    for i,case in enumerate(entries,1):
        host=configure(case)
        img,assets=render(host,1200)
        name=f'{i:02}-'+case['name'].lower().replace(' ','-')+'.png'
        img.save(args.output/name)
        records.append(dict(case,title=f'{i:02}  '+case['name'],file=name,assets=assets))
        print(f'{i}/{len(entries)} {case["name"]}',flush=True)
    publish(args.output,records)
    print('Gallery:',args.output/'index.html',flush=True)


if __name__=='__main__':
    main()
