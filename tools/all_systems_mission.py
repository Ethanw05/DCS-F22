"""One world for cockpit tests with ground, airborne and approach player slots."""
from copy import deepcopy
import math
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED
from build_convoy_stress import read_mission
from build_ew_gauntlet import lua

ROOT = Path(__file__).resolve().parents[1]


def approach_group(air):
    """Calculated placement on installed Kobuleti approach centerline, 111.50 MHz."""
    group = deepcopy(air)
    heading = 1.2215241391069447
    runway_x, runway_y = -317952.21742857, 635654.996
    x, y = runway_x - math.cos(heading) * 12000, runway_y - math.sin(heading) * 12000
    group.update(name='All Systems ILS Approach', groupId=501, x=x, y=y)
    group['units'][1].update(unitId=501, name='F22Suite ILS Player', x=x, y=y,
                             alt=542.061, speed=130, heading=heading, psi=-heading)
    first = deepcopy(group['route']['points'][1])
    first.update(x=x, y=y, alt=542.061, speed=130)
    second = deepcopy(first)
    second.update(x=runway_x, y=runway_y, ETA_locked=False)
    group['route']['points'] = {1: first, 2: second}
    return group


def player_group(mission):
    for country in mission['coalition']['blue']['country'].values():
        for group in country.get('plane', {}).get('group', {}).values():
            if any(u.get('skill') == 'Player' for u in group['units'].values()):
                return country, group
    raise ValueError('player group absent')


def build_all(destination, gmt=False, sdb=False):
    with ZipFile(ROOT / 'Missions/QuickStart/F-22A_Convoy_Stress_40.miz') as archive:
        entries = {name: archive.read(name) for name in archive.namelist()}
    mission = read_mission(entries['mission'])
    with ZipFile(ROOT / 'Missions/QuickStart/F-22A_Cold_Start.miz') as archive:
        cold = read_mission(archive.read('mission'))
    country, air = player_group(mission)
    _, parked = player_group(cold)
    ground = deepcopy(parked)
    ground['name'], ground['groupId'] = 'All Systems Ground', 1
    ground['units'][1]['name'] = 'F22Suite Ground Player'
    ground['units'][1]['payload'] = deepcopy(air['units'][1]['payload'])
    ground['route']['points'][1]['type'] = 'TakeOffParkingHot'
    ground['route']['points'][1]['action'] = 'From Parking Area Hot'
    # Preserve normal navigation import with two real route waypoints.
    for index in (2, 3):
        point = deepcopy(air['route']['points'][index])
        point['x'] = ground['units'][1]['x'] + (index - 1) * 20000
        point['y'] = ground['units'][1]['y']
        ground['route']['points'][index] = point
    air['name'], air['groupId'] = 'All Systems Air', 500
    air['units'] = {1: air['units'][1]}
    air['units'][1].update(unitId=500, name='F22Suite Air Player', skill='Client')
    country['plane']['group'] = {1: ground, 2: air, 3: approach_group(air)}
    mission['descriptionText'] = ('COCKPIT SYSTEMS TEST. Choose the ground F-22 slot first. '
        'Use the actual cockpit mouse controls for each pilot test card; the observer records telemetry '
        'without operating the aircraft. Begin and end each observed case with the operator tool. '
        'Ground, airborne and approach tests share this mission; the operator selects the next slot '
        'and scene fixtures when required. Record visible results and native readbacks, then restore '
        'the tested controls. Evidence is written to Saved Games/DCS/Logs.')
    mission['sortie'] = 'F-22 All Systems Cockpit Test'
    if gmt:
        slow_air = deepcopy(air)
        slow_air.update(name='GMT Slow Air', groupId=502)
        slow_air['units'][1].update(unitId=502, name='F22Suite GMT Slow Player')
        country['plane']['group'][4] = slow_air
        mission['sortie'] = 'F-22 GMT Convoy Diagnostic'
        mission['descriptionText'] = ('AUTOMATED GMT TEST. Choose the airborne F-22 slot and Fly. '
            'The test uses normal aircraft commands to search, designate and hold real convoy returns. '
            'It restores the aircraft position between the original 40-vehicle scene and the slow-convoy scene. '
            'Do not operate the controls during the run. The mission pauses when finished; '
            'results and measured telemetry are written to Saved Games/DCS/Logs.')
    if sdb:
        mission['sortie'] = 'F-22 SDB Release Diagnostic'
        mission['descriptionText'] = ('AUTOMATED SDB RELEASE TEST. Choose the airborne F-22 slot and Fly. '
            'Normal aircraft commands designate a real convoy, check SAFE inhibits release, then arm and release. '
            'A pass requires a real DCS weapon launch and inventory decrement. '
            'Do not operate the controls during the run. The mission pauses when finished; '
            'results and measured telemetry are written to Saved Games/DCS/Logs.')
    mission['descriptionBlueTask'] = mission['descriptionText']
    diagnostics = ROOT / 'tools/diagnostics'
    convoy = (ROOT / 'tools/missions/convoy_stress.lua').read_text(encoding='utf-8')
    script = 'local ConvoyBuilder=(function()\n' + convoy + '\nend)()\n'
    script += (diagnostics / 'AllSystemsFixture.lua').read_text(encoding='utf-8')
    mission['trigrules'][1]['actions'][1]['text'] = script
    mission['trig']['actions'][1] = 'a_do_script(' + lua(script) + ');'
    entries['mission'] = ('mission = ' + lua(mission) + '\n').encode('utf-8')
    assert read_mission(entries['mission']) == mission
    destination.parent.mkdir(parents=True, exist_ok=True)
    with ZipFile(destination, 'w', ZIP_DEFLATED) as archive:
        for name, data in entries.items():
            archive.writestr(name, data)
