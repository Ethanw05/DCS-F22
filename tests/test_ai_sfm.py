"""AI data admission and dimensional checks against compiled EFM owners.

python tests/test_ai_sfm.py --probe <path to ai_sfm_probe.exe>
The generator does not serve as the thrust/fuel oracle.
"""
import argparse
from collections import Counter
import hashlib
import json
import math
from pathlib import Path
import subprocess
import sys
import unittest

from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import generate_ai_sfm as generator

PROBE = None


def as_list(table):
    return [table[i] for i in range(1, len(table) + 1)]


def curve(table, x):
    return generator.interpolate(as_list(table.RPM), as_list(table.K), x)


class AiSfm(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.lua = LuaRuntime(unpack_returned_tuples=True)
        cls.sfm = cls.lua.execute((ROOT / "FM/AI_SFM.lua").read_text())

    def test_generated_source_is_current_and_lua51_loads(self):
        self.assertEqual((ROOT / "FM/AI_SFM.lua").read_text(), generator.render())
        self.assertEqual(self.sfm.engine.typeng, 1)

    def test_registered_aircraft_uses_generated_data(self):
        # Required registration functions only; unknown globals must stay nil.
        self.lua.execute('''
            current_mod_path = ...
            function _(text) return text end
            function pylon(...) return {...} end
            function aircraft_task(task) return task end
            function add_aircraft(aircraft) registered_aircraft = aircraft end
            function gun_mount(name, options) return options end
        ''', ROOT.as_posix())
        self.lua.execute((ROOT / "F-22A.lua").read_text())
        plane = self.lua.globals().registered_aircraft
        self.assertEqual(plane.Name, "F-22A")
        self.assertEqual(plane.M_fuel_max, 8200)
        self.assertAlmostEqual(plane.thrust_sum_max * 9.80665, 225308, delta=.1)
        self.assertAlmostEqual(plane.thrust_sum_ab * 9.80665, 311376, delta=.1)
        self.assertEqual(plane.SFM_Data.engine.extended.thrust_max.thrust[1][1],
                         self.sfm.engine.extended.thrust_max.thrust[1][1])

    def test_all_grid_points_against_native_efm(self):
        self.assertIsNotNone(PROBE, "Run with the compiled EFM probe")
        inputs, expected = [], []
        ext = self.sfm.engine.extended
        for suffix, spool in [("max", 1.025), ("afterburner", 1.1)]:
            thrust = ext["thrust_" + suffix]
            tsfc = ext["TSFC_" + suffix]
            machs, heights = as_list(thrust.M), as_list(thrust.H)
            self.assertEqual(machs, sorted(set(machs)))
            self.assertEqual(heights, sorted(set(heights)))
            self.assertEqual(len(thrust.thrust), len(heights))
            for hi, height in enumerate(heights, 1):
                ratio, sound = generator.atmosphere(height)
                self.assertEqual(len(thrust.thrust[hi]), len(machs))
                for mi, mach in enumerate(machs, 1):
                    n = thrust.thrust[hi][mi]
                    flow = n / 9.80665 * tsfc.TSFC[hi][mi] / 3600
                    self.assertGreater(n, 0)
                    self.assertGreater(flow, 0)
                    inputs.append(f"{mach} {ratio} {sound} {spool}")
                    expected.append((n, flow))
        result = subprocess.run([str(PROBE)], input="\n".join(inputs), text=True,
                                capture_output=True, check=True)
        measured = [tuple(map(float, line.split())) for line in result.stdout.splitlines()]
        self.assertEqual(len(measured), len(expected))
        for native, sfm in zip(measured, expected):
            for actual, mapped in zip(native, sfm):
                self.assertAlmostEqual(actual, mapped, delta=actual * 1e-8)

    def test_cruise_partial_power_tracks_native_fuel(self):
        ext = self.sfm.engine.extended
        thrust_table = ext.thrust_max
        hi = as_list(thrust_table.H).index(10668) + 1
        mi = as_list(thrust_table.M).index(.8) + 1
        ratio, sound = generator.atmosphere(10668)
        inputs, predicted = [], []
        for rpm in [67, 70, 75, 80, 85, 90, 95, 100]:
            spool = .67 + max(0, (rpm - 67) / 33) * .355
            inputs.append(f"0.8 {ratio} {sound} {spool}")
            n = thrust_table.thrust[hi][mi] * curve(ext.thrust_rpm_responce, rpm)
            flow = n / 9.80665 * ext.TSFC_max.TSFC[hi][mi] / 3600
            flow *= curve(ext.TSFC_throttle_responce, rpm)
            predicted.append((n, flow))
        result = subprocess.run([str(PROBE)], input="\n".join(inputs), text=True,
                                capture_output=True, check=True)
        native = [tuple(map(float, line.split())) for line in result.stdout.splitlines()]
        self.assertEqual(len(native), len(predicted))
        for actual, estimate in zip(native, predicted):
            for a, b in zip(actual, estimate):
                self.assertAlmostEqual(a, b, delta=a * 1e-8)

    def test_sunbeam_cruise_and_supercruise_have_dry_thrust_margin(self):
        # Equal mass/altitude, clean, level 1 g: AI must not require AB to cruise.
        aero = as_list(self.sfm.aerodynamics.table_data)
        ext = self.sfm.engine.extended.thrust_max
        hi = as_list(ext.H).index(10668) + 1
        density = generator.atmosphere(10668)[0] * 1.225
        sound = generator.atmosphere(10668)[1]
        for mach in [.8, 1.6]:
            row = next(row for row in aero if row[1] == mach)
            q_area = .5 * density * (mach * sound) ** 2 * 78.06
            cl = 27900 * 9.80665 / q_area
            drag = (row[2] + row[4] * cl ** 2 + row[5] * cl ** 4) * q_area
            mi = as_list(ext.M).index(mach) + 1
            self.assertGreater(ext.thrust[hi][mi], drag * 1.1)
            self.assertLess(cl, row[8])

    def test_no_negative_polar_or_unordered_mach(self):
        rows = as_list(self.sfm.aerodynamics.table_data)
        self.assertEqual([r[1] for r in rows], sorted({r[1] for r in rows}))
        for row in rows:
            self.assertEqual(len(row), 8)
            self.assertTrue(all(math.isfinite(x) and x >= 0 for x in as_list(row)))
            for cl in [0, .1, .5, 1, row[8]]:
                self.assertGreater(row[2] + row[4] * cl ** 2 + row[5] * cl ** 4, 0)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--probe", type=Path, required=True)
    args, remainder = parser.parse_known_args()
    PROBE = args.probe.resolve()
    unittest.main(argv=[sys.argv[0], *remainder])
