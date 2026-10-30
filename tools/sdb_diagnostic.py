"""Install the opt-in SDB diagnostic in the existing DCS profile."""
import argparse
import hashlib
import json
import shutil
from pathlib import Path

from all_systems_mission import build_all

ROOT = Path(__file__).resolve().parents[1]


def install(profile):
    assert profile.is_dir(), "Use the existing normal Saved Games/DCS profile"
    destination = profile / "Scripts/F22ConvoyTest"
    files = []
    for name in ("AllSystemsHost.lua", "AllSystemsDriver.lua", "AllSystemsRead.lua",
                 "AllWeaponsCases.lua", "ConvoyTestDriver.lua", "ConvoyTestRead.lua", "SDBDiagnostic.lua",
                 "F22ConvoyAutoTest.lua"):
        source = ROOT / "tools/diagnostics" / name
        target = (profile / "Scripts/Hooks" if name == "F22ConvoyAutoTest.lua" else destination) / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)
        assert source.read_bytes() == target.read_bytes()
        files.append(target)
    mission = profile / "Missions/F22-SDB-Diagnostic.miz"
    build_all(mission, sdb=True)
    mod = profile / "Mods/aircraft/F-22A"
    files += [mission, mod / "bin/F22.dll", mod / "Weapons/GBU_39.lua",
              mod / "Cockpit/Scripts/Systems/Weapon_System.lua"]
    manifest = destination / "installation.json"
    identity = json.loads(manifest.read_text()) if manifest.exists() else {}
    identity.update({str(p): hashlib.sha256(p.read_bytes()).hexdigest() for p in files})
    manifest.write_text(json.dumps(identity, indent=2))
    return {"mission": str(mission), "manifest": str(manifest)}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--install", type=Path, required=True)
    print(json.dumps(install(parser.parse_args().install), indent=2))
