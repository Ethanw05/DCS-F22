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
                 "Cya", "OmxMax", "Aldop", "CyMax", "AoA_table", "AoA_drag_factor"):
        match = re.search(r"\b" + name + r"(?:\[\])?\s*=\s*\{([^}]+)\}", text)
        if not match:
            raise ValueError("Missing EFM array: " + name)
        data[name] = [float(value) for value in match[1].split(",") if value.strip()]
    for name in ("Cy0", "cx_gear", "cx_brk", "cx_flap", "cy_flap"):
        data[name] = float(re.search(r"\b" + name + r"\s*=\s*([0-9.]+)", text)[1])
    for header, names in (
        ("ThrustDeck.h", ("dry_anchor_mach", "ab_anchor_mach", "dry_anchor_n", "ab_anchor_n",
                          "static_dry_n", "static_ab_n")),
        ("EngineController.h", ("idle_flow_kg_s", "dry_flow_kg_s", "augmentation_flow_kg_s")),
    ):
        source = (ROOT / "EFM/source" / header).read_text()
        for name in names:
            match = re.search(r"\bconstexpr double " + name + r"\s*=\s*([0-9.]+)\s*;", source)
            if not match:
                raise ValueError(f"Missing EFM constant {header}: {name}")
            data[name] = float(match[1])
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
    setting = "ab" if afterburner else "dry"
    anchor_mach, anchor_n = data[setting + "_anchor_mach"], data[setting + "_anchor_n"]
    thrust = interpolate(data["mach_table"], data[name], mach)
    if mach > anchor_mach:
        thrust = anchor_n * math.exp(-(min(mach, 2.4) - anchor_mach))
    static_n = data["static_" + setting + "_n"]
    t = min(1, mach * sound / 100)
    thrust = static_n + (thrust - static_n) * t * t * (3 - 2 * t)
    flow = (data["dry_flow_kg_s"] + (data["augmentation_flow_kg_s"] if afterburner else 0)) * ratio * (1 + .5 * mach)
    return 2 * thrust * ratio, 2 * flow


def smooth_unit(t):
    t = min(1.0, max(0.0, t))
    return t * t * (3 - 2 * t)


def wave_drag_factor(mach):
    """Mirror of RAPTOR.cpp wave_drag_factor (Mach only, 01-M2); keep in sync."""
    rise = smooth_unit((mach - 0.9) / 0.2)
    taper = 1.0 - 0.4 * smooth_unit((mach - 1.2) / 0.4)
    return 1.0 + 0.5 * rise * taper


def polar_fit(data, mach, alpha_limit):
    """Nonnegative B/B4 fit to the EFM's wind-axis drag polar over 0..alpha_limit deg.

    The EFM applies Cy along the body normal and Cx along the airpath
    (RAPTOR.cpp wing forces), so the normal force tilts back by alpha. SFM's
    Cy/Cx are wind-axis: CL = Cy cos a - Cx sin a, CD = Cx cos a + Cy sin a.
    Fitting the AoA drag table alone omitted Cy sin a and gave the AI ~1/20
    of the player's induced drag (BlackBox 2026-12-09: EFM CD/CL^2 ~0.3).
    """
    cya = interpolate(data["mach_table"], data["Cya"], mach)
    cymax = interpolate(data["mach_table"], data["CyMax"], mach)
    cx0 = interpolate(data["mach_table"], data["cx0"], mach) * wave_drag_factor(mach)
    samples = []
    for i in range(1, 81):
        alpha = alpha_limit * i / 80
        cy = data["Cy0"] + min(cya * alpha, cymax)
        cx = cx0 + interpolate(data["AoA_table"], data["AoA_drag_factor"], alpha)
        sin, cos = math.sin(math.radians(alpha)), math.cos(math.radians(alpha))
        lift = cy * cos - cx * sin
        samples.append((lift * lift, lift ** 4, cx * cos + cy * sin - cx0))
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


def sfm_aldop(data, mach):
    """SFM departure AoA: legacy SFM threshold, raised to the AoA where the AI
    reaches Cymax (Cymax/Cya) but never past the EFM FCS Aldop. The legacy
    values alone capped AI lift at 55-75% of Cymax from M0.6 up."""
    legacy_m = [0, .2, .4, .6, .7, .8, .9, 1, 1.1, 1.2, 1.3, 1.4, 1.6, 1.8, 2.2, 2.5, 3.9]
    legacy_alpha = [30, 30, 30, 25, 25, 21.7, 20.1, 18.9, 17.4, 17, 16, 15, 13, 12, 10, 9, 7]
    value = lambda key: interpolate(data["mach_table"], data[key], mach)
    return max(interpolate(legacy_m, legacy_alpha, mach),
               min(value("Aldop"), value("CyMax") / value("Cya")))


def model():
    data = source_data()
    aero = {key: data[key] for key in ("Cy0", "cx_gear", "cx_flap", "cy_flap")}
    aero.update(Mzalfa=6, Mzalfadt=.8, kjx=2, kjz=.00125, Czbe=-.016,
                cx_brk=data["cx_brk"] * 1.2, table_data=[])
    for mach in MACH:
        value = lambda key, m=mach: interpolate(data["mach_table"], data[key], m)
        # Below M0.2 the EFM's Cya fades toward 0.015 (low-speed lift ramp), which
        # would give a polar several times steeper and a 50-60 deg Aldop; reuse
        # the M0.2 polar and Aldop there.
        polar_mach = max(mach, .2)
        aldop = sfm_aldop(data, polar_mach)
        cymax_alpha = interpolate(data["mach_table"], data["CyMax"], polar_mach) / interpolate(
            data["mach_table"], data["Cya"], polar_mach)
        b2, b4 = polar_fit(data, polar_mach, min(aldop, cymax_alpha))
        aero["table_data"].append([mach, value("cx0") * wave_drag_factor(mach), value("Cya"), b2, b4,
                                   value("OmxMax"), aldop, value("CyMax")])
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
        flow = (data["idle_flow_kg_s"] + (data["dry_flow_kg_s"] - data["idle_flow_kg_s"]) * fraction) / data["dry_flow_kg_s"]
        thrust_k.append(0 if speed == 0 else thrust)
        tsfc_k.append(flow / thrust)
    engine["extended"].update(
        thrust_rpm_responce=dict(RPM=rpm, K=thrust_k),
        TSFC_throttle_responce=dict(RPM=rpm, K=tsfc_k),
        rpm_throttle_responce=dict(throttle=[0, .85, 1], RPM=[67, 100, 100]))
    return dict(aerodynamics=aero, engine=engine)


def check_aircraft_thrust(data):
    """F-22A.lua thrust_sum_* (kgf, two engines) must follow the EFM static thrust."""
    text = (ROOT / "F-22A.lua").read_text()
    for key, name in (("thrust_sum_max", "static_dry_n"), ("thrust_sum_ab", "static_ab_n")):
        match = re.search(r"\b" + key + r"\s*=\s*([0-9.]+)", text)
        expected = 2 * data[name] / G
        if not match or abs(float(match[1]) - expected) > 0.01:
            raise SystemExit(f"F-22A.lua {key} must be {expected:.2f} (2 * {name} / g)")


def check_aircraft_speed():
    """F-22A.lua V_max_h (m/s) must be Mach_max at H_max (ISA sound speed)."""
    text = (ROOT / "F-22A.lua").read_text()
    value = {}
    for key in ("Mach_max", "H_max", "V_max_h"):
        match = re.search(r"\b" + key + r"\s*=\s*([0-9.]+)", text)
        if not match:
            raise SystemExit(f"F-22A.lua is missing {key}")
        value[key] = float(match[1])
    expected = value["Mach_max"] * atmosphere(value["H_max"])[1]
    if abs(value["V_max_h"] - expected) > 0.01:
        raise SystemExit(f"F-22A.lua V_max_h must be {expected:.2f} (Mach_max at H_max, ISA)")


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
    check_aircraft_thrust(source_data())
    check_aircraft_speed()
    if args.check:
        if not OUTPUT.is_file() or OUTPUT.read_text() != content:
            raise SystemExit("AI SFM is stale; regenerate and rerun performance checks")
        print("AI SFM matches current EFM sources")
    else:
        OUTPUT.write_text(content, encoding="utf-8", newline="\n")
        print(OUTPUT)
