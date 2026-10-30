"""Update the convoy mission's inline script while preserving all other content.

Reads the supplied .miz; writes only the requested source/output mission.
Never launches DCS, installs a mission, or modifies recorded tracks/logs.
"""
import argparse
import copy
import hashlib
import json
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED

from lupa.lua51 import LuaRuntime
from build_ew_gauntlet import lua
from build_ew_trial import plain

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "tools/missions/convoy_stress.lua"


def read_mission(source):
    runtime = LuaRuntime(register_eval=False, register_builtins=False)
    load = runtime.eval("""function(text)
        local environment = {}
        local chunk = assert(loadstring(text))
        setfenv(chunk,environment)
        chunk()
        return environment.mission
    end""")
    return plain(load(source.decode("utf-8-sig")))


def build(source, output):
    if source.suffix.lower() != ".miz" or output.suffix.lower() != ".miz":
        raise ValueError("Only .miz mission input/output are accepted")
    with ZipFile(source) as archive:
        entries = {name: archive.read(name) for name in archive.namelist()}
    original = read_mission(entries["mission"])
    mission = copy.deepcopy(original)
    assert len(mission["trig"]["actions"]) == 1, "Unexpected mission trigger count"
    assert len(mission["trigrules"]) == 1, "Unexpected editor trigger count"
    rule = mission["trigrules"][1]["actions"][1]
    assert rule["predicate"] == "a_do_script"
    script = "local convoy = (function()\n" + SCRIPT.read_text() + "\nend)()\nconvoy.run()\n"
    action = "a_do_script(" + lua(script) + ");"
    mission["trig"]["actions"][1] = action
    rule["text"] = script
    encoded = ("mission = " + lua(mission) + "\n").encode("utf-8")
    assert read_mission(encoded) == mission, "Mission serialization changed values"
    restored = copy.deepcopy(mission)
    restored["trig"]["actions"][1] = original["trig"]["actions"][1]
    restored["trigrules"][1]["actions"][1]["text"] = original["trigrules"][1]["actions"][1]["text"]
    assert restored == original, "Unrelated mission content changed"
    entries["mission"] = encoded
    output.parent.mkdir(parents=True, exist_ok=True)
    with ZipFile(output, "w", ZIP_DEFLATED) as archive:
        for name, content in entries.items():
            archive.writestr(name, content)
    with ZipFile(output) as archive:
        assert all(archive.read(name) == content for name, content in entries.items())
    return {"source": str(source), "output": str(output),
            "source_script_sha256": hashlib.sha256(SCRIPT.read_bytes()).hexdigest(),
            "output_sha256": hashlib.sha256(output.read_bytes()).hexdigest(),
            "only_changed_member": "mission", "preserved_members": sorted(set(entries)-{"mission"})}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--report", type=Path, required=True)
    args = parser.parse_args()
    result = build(args.source, args.output)
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps(result, indent=2), encoding="utf-8")
    print(json.dumps(result, indent=2))
