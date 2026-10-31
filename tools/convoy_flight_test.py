"""Build/install the opt-in DCS convoy flight test, or verify its recorded result."""
import argparse
import hashlib
import json
import math
import shutil
import csv
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED

from build_convoy_stress import read_mission
from build_ew_gauntlet import lua

ROOT = Path(__file__).resolve().parents[1]
DIAGNOSTICS = ROOT / "tools/diagnostics"
MISSION_NAME = "F22-Convoy-AutoTest.miz"


def build(destination, scenario="convoy"):
    source = ROOT / "Missions/QuickStart/F-22A_Convoy_Stress_40.miz"
    with ZipFile(source) as archive:
        entries = {n: archive.read(n) for n in archive.namelist()}
    mission = read_mission(entries["mission"])
    script = (DIAGNOSTICS / "ConvoyTestMission.lua").read_text(encoding="utf-8")
    rule = mission["trigrules"][1]["actions"][1]
    assert rule["predicate"] == "a_do_script"
    rule["text"] = (rule["text"] + "\n" + script if scenario == "convoy"
                    else "env.info('F22_SYSTEMS_AUTOTEST mission ready')")
    mission["trig"]["actions"][1] = "a_do_script(" + lua(rule["text"]) + ");"
    entries["mission"] = ("mission = " + lua(mission) + "\n").encode("utf-8")
    assert read_mission(entries["mission"]) == mission
    destination.parent.mkdir(parents=True, exist_ok=True)
    with ZipFile(destination, "w", ZIP_DEFLATED) as archive:
        for name, data in entries.items():
            archive.writestr(name, data)


def install(profile):
    profile = profile.resolve()
    assert profile.is_dir(), "Use an existing DCS Saved Games profile"
    targets = {}
    for name in ("ConvoyTestDriver.lua", "ConvoyTestRead.lua", "SystemsTestDriver.lua",
                 "SystemsTestRead.lua", "SystemsTestSchema.lua", "AllSystemsDriver.lua",
                 "AllSystemsRead.lua", "AllSystemsHost.lua", "AllNavigationCases.lua",
                 "AllRadarCases.lua", "AllFlightEWCases.lua", "AllWeaponsCases.lua",
                 "AllInterfaceCases.lua", "AllCockpitObserver.lua", "GMTDiagnostic.lua",
                 "SDBDiagnostic.lua", "SarPhaseDiagnostic.lua"):
        targets[DIAGNOSTICS / name] = profile / "Scripts/F22ConvoyTest" / name
    targets[DIAGNOSTICS / "F22ConvoyAutoTest.lua"] = profile / "Scripts/Hooks/F22ConvoyAutoTest.lua"
    for source, target in targets.items():
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)
        assert source.read_bytes() == target.read_bytes()
    mission = profile / "Missions" / MISSION_NAME
    build(mission)
    systems = profile / "Missions/F22-Systems-AutoTest.miz"
    build(systems, "systems")
    from all_systems_mission import build_all
    combined = profile / "Missions/F22-All-Systems-AutoTest.miz"
    build_all(combined)
    files = list(targets.values()) + [mission, systems, combined]
    mod = profile / "Mods/aircraft/F-22A"
    files += [mod / name for name in (
        "bin/F22.dll", "Cockpit/Scripts/Systems/AG_Radar_System.lua",
        "Cockpit/Scripts/Systems/Weapon_System.lua", "Cockpit/Scripts/Systems/AG_Stores.lua",
        "Cockpit/Scripts/Systems/AG_Release_Status.lua", "Cockpit/Scripts/Systems/Navigation_System.lua",
        "Cockpit/Scripts/Systems/COM_Controller.lua", "Cockpit/Scripts/Systems/EW_System.lua",
        "Cockpit/Scripts/Systems/Flight_Guidance.lua", "Cockpit/Scripts/Systems/COM_Radio_Config.lua",
        "Cockpit/Scripts/Systems/MFD_Controller.lua", "Cockpit/Scripts/Systems/Pilot_Warning_System.lua")]
    manifest = {str(p): hashlib.sha256(p.read_bytes()).hexdigest() for p in files}
    manifest_path = profile / "Scripts/F22ConvoyTest/installation.json"
    manifest_path.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    return {"mission": str(mission), "systems_mission": str(systems), "all_systems_mission": str(combined),
            "manifest": str(manifest_path), "files": manifest}


def analyze(result):
    report = json.loads(result.read_text(encoding="utf-8"))
    if report.get("scenario") == "all":
        from all_systems_report import analyze_all
        return analyze_all(result, report)
    if report.get("scenario") == "systems":
        from systems_flight_report import analyze_systems
        return analyze_systems(result, report)
    with result.with_suffix(".csv").open(newline="", encoding="utf-8") as stream:
        rows = list(csv.DictReader(stream))
    reasons = []
    if report.get("status") != "PASS":
        reasons.append(report.get("reason", "missing_result"))
    required = {"time", "stores", "shots", "fresh_count", "track_time", "track_id", "epoch",
                "request", "track_valid", "association", "live", "target_valid", "armed", "stage"}
    if not rows or not required <= rows[0].keys():
        return {"status": "ERROR", "reasons": ["missing_telemetry"]}
    for row in rows:
        for name in required - {"stage"}:
            value = float(row[name])
            if not math.isfinite(value):
                return {"status": "ERROR", "reasons": ["nonfinite_telemetry"]}
            row[name] = value
    if any(b["time"] <= a["time"] or b["time"] - a["time"] > 1 for a, b in zip(rows, rows[1:])):
        reasons.append("clock_or_sampling_gap")
    if any(not 0 <= r[k] <= 8 or r[k] % 1 for r in rows for k in ("stores", "shots")):
        reasons.append("invalid_inventory_or_shot_count")
    tracked = [r for r in rows if r["stage"] == "track"]
    identities = {(r["track_id"], r["epoch"], r["request"]) for r in tracked}
    if len(identities) != 1 or any(min(identity) <= 0 for identity in identities):
        reasons.append("track_identity")
    if len(tracked) < 2 or tracked[-1]["time"] - tracked[0]["time"] < 19.8:
        reasons.append("short_track")
    if any(not (-.01 <= r["time"] - r["track_time"] <= .75)
           or any(r[k] != 1 for k in ("track_valid", "association", "live", "target_valid")) for r in tracked):
        reasons.append("stale_or_invalid_track")
    if len({r["track_time"] for r in tracked}) < 30:
        reasons.append("insufficient_observations")
    search = [r for r in rows if r["stage"] in ("search", "slew") and r["fresh_count"] >= 5]
    if len(search) < 20:
        reasons.append("insufficient_detection")
    safe = [r for r in rows if r["stage"] == "safe"]
    released = [r for r in rows if r["stage"] == "release"]
    if not safe or any(r["armed"] != 0 or r["shots"] != 0 or r["stores"] != safe[0]["stores"] for r in safe):
        reasons.append("master_safe_not_verified")
    if not safe or not released or not any(r["shots"] > 0 and r["stores"] < safe[0]["stores"] for r in released):
        reasons.append("no_physical_release")
    return {"status": "FAIL" if reasons else "PASS", "reasons": reasons, "samples": len(rows),
            "hook_report": report, "telemetry": str(result.with_suffix('.csv'))}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_mutually_exclusive_group(required=True)
    actions.add_argument("--install", type=Path, metavar="SAVED_GAMES_PROFILE")
    actions.add_argument("--analyze", type=Path, metavar="RESULT_JSON")
    args = parser.parse_args()
    try:
        report = install(args.install) if args.install else analyze(args.analyze)
    except (OSError, ValueError, KeyError, AssertionError) as error:
        report = {"status": "ERROR", "reason": str(error)}
    print(json.dumps(report, indent=2))
    return 1 if report.get("status") in ("FAIL", "ERROR", "INCOMPLETE") else 0


if __name__ == "__main__":
    raise SystemExit(main())
