"""Build a symmetric two-client Caucasus mission from the existing air-start template."""
from pathlib import Path
import argparse
import math
from zipfile import ZipFile, ZIP_DEFLATED

from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
TEMPLATE = ROOT / 'Missions/QuickStart/F-22A_1v1_Ace.miz'


def literal(value):
    if isinstance(value, str):
        return '"' + value.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n').replace('\r', '\\r') + '"'
    if isinstance(value, bool):
        return 'true' if value else 'false'
    if isinstance(value, (int, float)) and math.isfinite(value):
        return repr(value)
    raise ValueError('Unexpected mission scalar')


def serialize(name, table):
    lines = [name + ' = {']
    stack = [(iter(sorted(table.items(), key=lambda item: (str(type(item[0])), item[0]))), 1)]
    fields = 0
    while stack:
        iterator, depth = stack[-1]
        if depth > 32 or fields > 25000:
            raise ValueError('Mission serialization exceeds declared bounds')
        item = next(iterator, None)
        if item is None:
            stack.pop()
            lines.append('    ' * (depth - 1) + ('},' if stack else '}'))
            continue
        key, value = item
        fields += 1
        prefix = '    ' * depth + '[' + literal(key) + '] = '
        if hasattr(value, 'items'):
            lines.append(prefix + '{')
            stack.append((iter(sorted(value.items(), key=lambda entry: (str(type(entry[0])), entry[0]))), depth + 1))
        else:
            lines.append(prefix + literal(value) + ',')
    return '\n'.join(lines) + '\n'


def place_group(lua, group, name, identity, x, y, direction):
    unit = group.units[1]
    group.name, group.groupId, group.x, group.y = name, identity, x, y
    group.start_time, group.lateActivation, group.uncontrolled = 0, False, False
    unit.name, unit.unitId, unit.type, unit.skill = name + ' Pilot', identity + 1, 'F-22A', 'Client'
    unit.x, unit.y, unit.alt, unit.alt_type, unit.speed = x, y, 6096, 'BARO', 220.97222222222
    unit.heading = 0 if direction > 0 else math.pi
    unit.psi, unit.livery_id = -unit.heading, 'default'
    group.route.spans = None
    for index in (1, 2):
        point = group.route.points[index]
        point.x, point.y = x + direction * (0 if index == 1 else 70000), y
        point.alt, point.alt_type, point.speed = unit.alt, 'BARO', unit.speed
        point.name, point.ETA = 'START' if index == 1 else 'CONTINUE', 0
        point.ETA_locked, point.speed_locked = index == 1, True
        point.type, point.action = 'Turning Point', 'Turning Point'
        point.task = lua.table_from({'id': 'ComboTask', 'params': lua.table_from({'tasks': lua.table()})})


def verify(lua, mission):
    groups = []
    for side, country_id in (('blue', 2), ('red', 0)):
        country = mission.coalition[side].country[1]
        assert country.id == country_id and len(country.plane.group) == 1
        group = country.plane.group[1]
        assert len(group.units) == 1
        assert group.units[1].type == 'F-22A' and group.units[1].skill == 'Client'
        assert group.units[1].alt == 6096 and group.start_time == 0 and not group.lateActivation
        groups.append(group)
    blue, red = groups
    assert blue.groupId != red.groupId and blue.units[1].unitId != red.units[1].unitId
    assert math.isclose(red.units[1].x - blue.units[1].x, 40000, rel_tol=0, abs_tol=1e-6)
    assert serialize('payload', blue.units[1].payload) == serialize('payload', red.units[1].payload)
    assert len(mission.trigrules) == 0 and len(mission.trig.actions) == 0
    assert len(mission.trig.funcStartup) == 0
    assert mission.coalitions.blue[1] == 2 and mission.coalitions.red[1] == 0
    return groups


def build(destination):
    lua = LuaRuntime(unpack_returned_tuples=True)
    with ZipFile(TEMPLATE) as template:
        members = {name: template.read(name) for name in template.namelist()}
    lua.execute(members['mission'].decode('utf-8-sig'))
    mission = lua.globals().mission
    blue = mission.coalition.blue.country[1].plane.group[1]
    center_x, center_y = blue.x, blue.y
    lua.execute(serialize('duel_red', blue))
    red = lua.globals().duel_red
    place_group(lua, blue, 'F-22 BLUE', 101, center_x - 20000, center_y, 1)
    place_group(lua, red, 'F-22 RED', 201, center_x + 20000, center_y, -1)
    mission.coalition.red.country[1].plane.group = lua.table_from({1: red})
    mission.sortie = 'F-22A Multiplayer 1v1 Test'
    mission.descriptionText = ('Two F-22A Client slots, BLUE USA versus RED Russia. '
                               'Identical loadouts/fuel. Airborne at 20,000 ft, 21.6 nm apart. '
                               'Both players and the host need the same F-22 test package. '
                               'Restart the mission for another round.')
    mission.descriptionBlueTask = 'Select F-22 BLUE. Engage the RED F-22.'
    mission.descriptionRedTask = 'Select F-22 RED. Engage the BLUE F-22.'
    mission.requiredModules = lua.table_from({'F-22A by GrinnelliDesigns': 'F-22A'})
    mission.forcedOptions, mission.trigrules = lua.table(), lua.table()
    mission.weather.clouds = lua.table_from({'density': 0, 'thickness': 200, 'base': 4500, 'iprecptns': 0})
    verify(lua, mission)
    members['mission'] = serialize('mission', mission).encode('utf-8')
    destination.parent.mkdir(parents=True, exist_ok=True)
    if destination.exists():
        raise FileExistsError('Refusing to overwrite an existing mission: ' + str(destination))
    with ZipFile(destination, 'x', compression=ZIP_DEFLATED, compresslevel=6) as output:
        for name, data in sorted(members.items()):
            output.writestr(name, data)
    with ZipFile(destination) as output:
        assert output.testzip() is None
        lua.execute(output.read('mission').decode('utf-8'))
        verify(lua, lua.globals().mission)
    print('Two equal F-22 Client slots and serialized mission structure verified: ' + str(destination))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True)
    build(parser.parse_args().output.resolve())
