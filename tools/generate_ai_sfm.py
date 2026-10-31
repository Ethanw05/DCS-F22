"""Bake the player EFM's steady-state performance into DCS AI SFM tables.

Run without flags to regenerate, or --check to reject stale generated data.
This is a standard-atmosphere approximation, not a second flight-model owner.
See docs/overhaul/AI-SFM-ALIGNMENT-20261031.md for contracts and limitations.
"""
import argparse
import hashlib
import math
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "FM/AI_SFM.lua"
SOURCE_NAMES = ("RAPTOR.h", "RAPTOR.cpp", "EngineController.h",
                "VehicleSystems.h", "ThrustDeck.h", "VehicleIntegration.h")
MACH = [0, .1, .2, .3, .4, .6, .8, .9, 1, 1.1, 1.2, 1.4, 1.6,
        1.8, 1.9, 2, 2.1, 2.2, 2.3, 2.4, 2.8, 3.9]
HEIGHT = sorted(set(range(0, 22001, 1000)) | {10668, 19500})
G = 9.80665


def source_data():
    text = (ROOT / "EFM/source/RAPTOR.h").read_text()
    data = {}
    for name in ("mach_table", "idle_thrust", "max_thrust", "ab_thrust", "cx0",
                 "Cya", "OmxMax", "CyMax", "AoA_table", "AoA_drag_factor"):
        match = re.search(r"\b" + name + r"(?:\[\])?\s*=\s*\{([^}]+)\}", text)
        if not match:
            raise ValueError("Missing EFM array: " + name)
        data[name] = [float(value) for value in match[1].split(",") if value.strip()]
    for name in ("Cy0", "cx_gear", "cx_brk", "cx_flap", "cy_flap"):
        data[name] = float(re.search(r"\b" + name + r"\s*=\s*([0-9.]+)", text)[1])
    if len(data["mach_table"]) != 13:
        raise ValueError("Review mapping after EFM table shape changes")
    return data


def interpolate(axis, values, value):
    if value <= axis[0]:
        return values[0]
    for i in range(1, len(axis)):
        if value <= axis[i]:
            fraction = (value - axis[i - 1]) / (axis[i] - axis[i - 1])
            return values[i - 1] + fraction * (values[i] - values[i - 1])
    return values[-1]


def atmosphere(height):
    """ISA density ratio and sound speed; geometric/geopotential difference omitted."""
    temperature = 288.15 - .0065 * min(height, 11000)
    pressure = 101325 * (temperature / 288.15) ** (G / (287.05 * .0065))
    if height > 11000:
        pressure *= math.exp(-G * (min(height, 20000) - 11000) / (287.05 * temperature))
    if height > 20000:
        temperature += .001 * (height - 20000)
        pressure *= (temperature / 216.65) ** (-G / (287.05 * .001))
    return pressure / (287.05 * temperature) / 1.225, math.sqrt(1.4 * 287.05 * temperature)


def engine_point(data, mach, height, afterburner=False):
    """Two healthy engines, fully settled MIL or maximum augmentation; N and kg/s."""
    ratio, sound = atmosphere(height)
    name = "ab_thrust" if afterburner else "max_thrust"
    anchor_mach, anchor_n = (2.2, 536500) if afterburner else (1.8, 230000)
    thrust = interpolate(data["mach_table"], data[name], mach)
    if mach > anchor_mach:
        thrust = anchor_n * math.exp(-(min(mach, 2.4) - anchor_mach))
    static_n = 155688 if afterburner else 112654
    t = min(1, mach * sound / 100)
    thrust = static_n + (thrust - static_n) * t * t * (3 - 2 * t)
    flow = (6.5 if afterburner else 1.5) * ratio * (1 + .5 * mach)
    return 2 * thrust * ratio, 2 * flow


def polar_fit(data, mach):
    """Nonnegative B/B4 fit to EFM AoA drag over the attached 0..20 degree range."""
    cya = interpolate(data["mach_table"], data["Cya"], mach)
    cymax = interpolate(data["mach_table"], data["CyMax"], mach)
    limit = min(20, cymax / cya)
    samples = []
    for i in range(1, 81):
        alpha = limit * i / 80
        cy = data["Cy0"] + cya * alpha
        drag = interpolate(data["AoA_table"], data["AoA_drag_factor"], alpha)
        samples.append((cy * cy, cy ** 4, drag))
    aa = sum(a * a for a, _, _ in samples)
    ab = sum(a * b for a, b, _ in samples)
    bb = sum(b * b for _, b, _ in samples)
    ay = sum(a * y for a, _, y in samples)
    by = sum(b * y for _, b, y in samples)
    determinant = aa * bb - ab * ab
    candidates = [(ay / aa, 0), (0, by / bb)]
    if determinant > 0:
        candidates.append(((ay * bb - by * ab) / determinant,
                           (by * aa - ay * ab) / determinant))
    candidates = [(a, b) for a, b in candidates if a >= 0 and b >= 0]
    return min(candidates, key=lambda pair: sum(
        (pair[0] * a + pair[1] * b - y) ** 2 for a, b, y in samples))


def model():
    data = source_data()
    # Existing SFM departure thresholds remain: EFM Aldop is not an SFM stall law.
    old_m = [0, .2, .4, .6, .7, .8, .9, 1, 1.1, 1.2, 1.3, 1.4, 1.6, 1.8, 2.2, 2.5, 3.9]
    old_alpha = [30, 30, 30, 25, 25, 21.7, 20.1, 18.9, 17.4, 17, 16, 15, 13, 12, 10, 9, 7]
    aero = {key: data[key] for key in ("Cy0", "cx_gear", "cx_flap", "cy_flap")}
    aero.update(Mzalfa=6, Mzalfadt=.8, kjx=2, kjz=.00125, Czbe=-.016,
                cx_brk=data["cx_brk"] * 1.2, table_data=[])
    for mach in MACH:
        b2, b4 = polar_fit(data, mach)
        value = lambda key: interpolate(data["mach_table"], data[key], mach)
        aero["table_data"].append([mach, value("cx0"), value("Cya"), b2, b4,
                                   value("OmxMax"), interpolate(old_m, old_alpha, mach),
                                   value("CyMax")])
    # Retain legacy flight-planning coefficients: their host interpretation is
    # not the EFM's kg/s flow. Actual fuel mapping is in the extended TSFC data.
    engine = dict(Nmg=67, MinRUD=0, MaxRUD=1, MaksRUD=.85, ForsRUD=.91,
                  typeng=1, hMaxEng=22, dcx_eng=.0085, cemax=1.24, cefor=2.56,
                  dpdh_m=6000, dpdh_f=14000, table_data=[], extended={})
    for mach in MACH:
        engine["table_data"].append([mach, engine_point(data, mach, 0)[0],
                                     engine_point(data, mach, 0, True)[0]])
    for afterburner, suffix in [(False, "max"), (True, "afterburner")]:
        points = [[engine_point(data, m, h, afterburner) for m in MACH] for h in HEIGHT]
        engine["extended"]["thrust_" + suffix] = dict(
            M=MACH, H=HEIGHT, thrust=[[p[0] for p in row] for row in points])
        # DCS TSFC is kg/(kgf*h). Thrust is total N, flow is total kg/s.
        engine["extended"]["TSFC_" + suffix] = dict(
            M=MACH, H=HEIGHT, TSFC=[[p[1] * 3600 * G / p[0] for p in row] for row in points])
    # DCS normalizes dry RPM to 100; EFM's corresponding spool is 1.025.
    # One RPM curve cannot retain the EFM's Mach-dependent idle/dry ratio.
    # Fit that ratio at Mach .8, typical Sunbeam cruise, and expose the limitation.
    rpm = [0, 67, 70, 75, 80, 85, 90, 95, 100]
    idle_ratio = interpolate(data["mach_table"], data["idle_thrust"], .8) / interpolate(
        data["mach_table"], data["max_thrust"], .8)
    thrust_k, tsfc_k = [], []
    for speed in rpm:
        fraction = max(0, (speed - 67) / 33)
        thrust = idle_ratio + (1 - idle_ratio) * fraction * fraction
        flow = (.126 + 1.374 * fraction) / 1.5
        thrust_k.append(0 if speed == 0 else thrust)
        tsfc_k.append(flow / thrust)
    engine["extended"].update(
        thrust_rpm_responce=dict(RPM=rpm, K=thrust_k),
        TSFC_throttle_responce=dict(RPM=rpm, K=tsfc_k),
        rpm_throttle_responce=dict(throttle=[0, .85, 1], RPM=[67, 100, 100]))
    return dict(aerodynamics=aero, engine=engine)


def lua(value, indent=0):
    if isinstance(value, (int, float)):
        if not math.isfinite(value):
            raise ValueError("Nonfinite generated coefficient")
        return format(value, ".10g")
    if isinstance(value, list) and all(isinstance(v, (int, float)) for v in value):
        # Wrap large table rows to keep the generated Lua readable and lintable.
        chunks = [", ".join(lua(v) for v in value[i:i + 6]) for i in range(0, len(value), 6)]
        return "{" + (",\n" + " " * (indent + 4)).join(chunks) + "}"
    if isinstance(value, dict):
        entries = [f"{key} = {lua(item, indent + 4)}" for key, item in value.items()]
    else:
        entries = [lua(item, indent + 4) for item in value]
    return "{\n" + "\n".join(" " * (indent + 4) + item + "," for item in entries) + "\n" + " " * indent + "}"


def render():
    header = ["-- Generated by tools/generate_ai_sfm.py; do not hand-edit.",
              "-- AI approximation of this mod's EFM, not authenticated F-22 performance.",
              "-- Thrust: total N; H: m ISA; TSFC: kg/(kgf*h); M: Mach.",
              "-- Partial RPM, high-alpha and nonstandard weather remain approximations."]
    for name in SOURCE_NAMES:
        digest = hashlib.sha256((ROOT / "EFM/source" / name).read_bytes()).hexdigest()
        header.append(f"-- EFM/source/{name} sha256 {digest}")
    return "\n".join(header) + "\nreturn " + lua(model()) + "\n"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    content = render()
    if args.check:
        if not OUTPUT.is_file() or OUTPUT.read_text() != content:
            raise SystemExit("AI SFM is stale; regenerate and rerun performance checks")
        print("AI SFM matches current EFM sources")
    else:
        OUTPUT.write_text(content, encoding="utf-8", newline="\n")
        print(OUTPUT)
