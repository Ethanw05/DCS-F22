"""Capture current Lua declarations for the offline Blender carriage check."""
import argparse
import hashlib
import json
from pathlib import Path

from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[2]
CLSID = "{F22_BRU61_4X_GBU39}"


def capture():
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute("""
wsType_Air=1;wsType_Airplane=1;wsType_Fighter=1;WSTYPE_PLACEHOLDER=1000000
current_mod_path='port';function _(s)return s end
function pylon(n,k,x,y,z,properties,options)
 return {number=n,position={x,y,z},properties=properties,options=options}
end
function gun_mount()return {}end;function aircraft_task()return {}end
function add_aircraft(a)aircraft=a end
CAP=1;Escort=2;FighterSweep=3;Intercept=4;Reconnaissance=5;GroundAttack=6
CAT_BOMBS=1;wsType_Weapon=4;wsType_Bomb=5;wsType_Bomb_Guided=36
function simple_warhead(m)return {explosive=m}end
function declare_weapon(w)weapon=w;w.wsTypeOfWeapon[4]=902 end
function declare_loadout(l)rack=l end
""")
    files = ["F-22A.lua", "Weapons/GBU_39.lua"]
    hashes = {}
    for filename in files:
        source = (ROOT / filename).read_bytes()
        hashes[filename] = hashlib.sha256(source).hexdigest()
        lua.execute(source.decode("utf-8"))
    stations = []
    for _, station in lua.globals().aircraft.Pylons.items():
        for _, option in station.options.items():
            if option.CLSID == CLSID:
                stations.append(dict(number=station.number, connector=option.connector,
                                     offset=list(option.attach_point_position.values())))
    elements = []
    for _, element in lua.globals().rack.Elements.items():
        args = {}
        if element.DrawArgs:
            args = {int(pair[1]): pair[2] for _, pair in element.DrawArgs.items()}
        elements.append(dict(shape=element.ShapeName, adapter=bool(element.IsAdapter),
                             position=list(element.Position.values()) if element.Position else [0, 0, 0],
                             offset=list(element.attach_point_position.values())
                             if element.attach_point_position else [0, 0, 0],
                             arguments=args))
    assert [s["number"] for s in stations] == [5, 7]
    assert len(elements) == 5 and sum(e["adapter"] for e in elements) == 1
    return dict(source_sha256=hashes, stations=stations, elements=elements)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    options = parser.parse_args()
    options.output.write_text(json.dumps(capture(), indent=2), encoding="utf-8")
