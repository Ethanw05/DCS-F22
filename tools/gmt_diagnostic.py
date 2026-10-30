"""Install the opt-in GMT mission or summarize its actual DCS observations."""
import argparse
import hashlib
import json
import shutil
from pathlib import Path

from all_systems_mission import build_all

ROOT = Path(__file__).resolve().parents[1]
MISSION = "F22-GMT-Diagnostic.miz"


def install(profile):
    assert profile.is_dir(), "Use the existing normal Saved Games/DCS profile"
    destination = profile / "Scripts/F22ConvoyTest"
    files = []
    for name in ("AllSystemsHost.lua", "AllSystemsDriver.lua", "AllSystemsRead.lua",
                 "AllRadarCases.lua", "GMTDiagnostic.lua", "F22ConvoyAutoTest.lua"):
        source = ROOT / "tools/diagnostics" / name
        target = (profile / "Scripts/Hooks" if name == "F22ConvoyAutoTest.lua" else destination) / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)
        assert source.read_bytes() == target.read_bytes()
        files.append(target)
    mission = profile / "Missions" / MISSION
    build_all(mission, gmt=True)
    files += [mission, profile / "Mods/aircraft/F-22A/bin/F22.dll",
              profile / "Mods/aircraft/F-22A/Cockpit/Scripts/Systems/AG_Radar_System.lua"]
    manifest = destination / "installation.json"
    identity = json.loads(manifest.read_text()) if manifest.exists() else {}
    identity.update({str(p): hashlib.sha256(p.read_bytes()).hexdigest() for p in files})
    manifest.write_text(json.dumps(identity, indent=2))
    return {"mission": str(mission), "manifest": str(manifest)}


def summarize(path):
    rows = [json.loads(line) for line in path.read_text().splitlines()]
    rows = [s for s in rows if s.get("case", "").startswith("radar.gmt_")]
    assert rows, "No GMT case samples"
    journal = path.with_name(path.name.replace(".samples.jsonl", ".jsonl"))
    events = [json.loads(line) for line in journal.read_text().splitlines()]
    return {
        "cases": {name: metrics([s for s in rows if s["case"] == name])
                  for name in sorted({s["case"] for s in rows})},
        "journal": events,
        "scope": "In-DCS command-handler diagnostic; physical input delivery and weapon release not tested",
    }


def metrics(rows):
    gmt = [s for s in rows if s["F22_AG_MODE"] in (2, 3)]
    requested = [s for s in gmt if s["F22_AG_TRACK_REQUEST_ACTIVE"] == 1]
    locked = [s for s in requested if s["F22_AG_NATIVE_TRACK_VALID"] == 1]
    live = [s for s in locked if s["F22_AG_DESIGNATION_LIVE"] == 1]
    counts = []
    for s in gmt:
        count = 0
        for i in range(1, min(64, int(s["F22_AG_GMT_COUNT"])) + 1):
            p = f"F22_AG_GMT_{i}_"
            if s[p + "ASSOCIATION_VALID"] == 1 and 0 <= s["time"] - s[p + "TIME"] <= 1:
                count += 1
        counts.append(count)
    return {
        "samples": len(rows), "gmt_samples": len(gmt),
        "first_sample": rows[0]["time"], "last_sample": rows[-1]["time"],
        "max_fresh_search_contacts": max(counts, default=0),
        "first_request": requested[0]["time"] if requested else None,
        "acquisition_seconds": live[0]["time"] - requested[0]["time"] if live else None,
        "live_samples": len(live),
        "max_track_age": max((s["time"] - s["F22_AG_NATIVE_TRACK_TIME"] for s in locked), default=None),
        "track_ids": sorted({s["F22_AG_NATIVE_TRACK_ID"] for s in locked}),
        "last_counters": {k: rows[-1][k] for k in (
            "F22_AG_GMT_QUERY_COUNT", "F22_AG_GMT_GROUND_CANDIDATES", "F22_AG_GMT_SPEED_REJECTS",
            "F22_AG_GMT_ASSOCIATION_REJECTS", "F22_AG_GMT_TERRAIN_REJECTS", "F22_AG_GMT_OBJECT_REJECTS")},
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_mutually_exclusive_group(required=True)
    actions.add_argument("--install", type=Path)
    actions.add_argument("--summarize", type=Path)
    args = parser.parse_args()
    print(json.dumps(install(args.install) if args.install else summarize(args.summarize), indent=2))
