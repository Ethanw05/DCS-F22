"""Flight-test driver checks; observations are explicit ports, not DCS evidence."""
import csv
import json
import math
from pathlib import Path
import sys
import tempfile
import unittest
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'tools'))
from convoy_flight_test import analyze, build
from build_convoy_stress import read_mission
from zipfile import ZipFile


class Pilot:
    def __init__(self, failed=None):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        module = self.lua.execute((ROOT / 'tools/diagnostics/SystemsTestDriver.lua').read_text())
        self.s = dict(nav_valid=1, own_valid=1, own_n=0, own_e=0, target_n=10000, target_e=0,
                      waypoint=1, range_nm=10000/1852, nav_auto=0, route_count=3, ap_active=0,
                      ap_mode=0, ap_clock=0, ap_alt_ft=9144*3.280839895, physical_valid=1,
                      physical_stamp=0, physical_owner=1, physical_clock_kind=1,
                      generation=1, fcs_valid=1, fcs_mode=0, fcs_display_valid=1,
                      fcs_display_mode=0, cm_valid=1, flare=120, chaff=120, com_ready=1, com_time=0,
                      com_selected=1, com_sequence=2, com_generation=1, com_request_generation=1,
                      com1_valid=1, com1_hz=305000000, com2_valid=1, com2_hz=127500000,
                      com3_valid=1, com3_hz=251000000, export_n=0, export_e=0, export_alt=9144,
                      export_flare=120, export_chaff=120)
        self.failed, self.time, self.rows, self.commands = failed, 0, [], []
        self.driver = module.new(self.command, lambda *_: None)

    def command(self, device, command, value):
        self.commands.append((device, command, value))
        if value <= 0: return
        s = self.s
        if (device, command) == (8, 10830): s.update(waypoint=2, target_n=20000)
        if (device, command) == (8, 10831): s.update(waypoint=1, target_n=10000)
        if (device, command) == (35, 11460): s['com_selected'] = value
        if (device, command) == (35, 11461) and self.failed != 'radio':
            s[f"com{int(s['com_selected'])}_hz"] = value*1000
        if device == 20 and command in (11114, 11115):
            name = 'flare' if command == 11114 else 'chaff'
            s[name] -= 1
            if self.failed != 'cm': s['export_'+name] -= 1
        if (device, command) == (25, 10950): s.update(ap_active=1, ap_mode=2)
        if (device, command) == (25, 10953): s.update(ap_active=0, ap_mode=0)

    def step(self):
        self.time = round(self.time+.1, 6)
        s = self.s
        s.update(ap_clock=self.time, physical_stamp=self.time, com_time=self.time,
                 own_n=self.time*250, export_n=self.time*250)
        s['range_nm'] = math.hypot(s['target_n']-s['own_n'], s['target_e']-s['own_e'])/1852
        if self.failed == 'nav': s['range_nm'] += 2
        if self.failed == 'ap' and self.driver.stage == 'altitude_hold': s['export_alt'] = 9400
        self.rows.append(dict(s, time=self.time, stage=self.driver.stage, shots=0))
        self.driver.tick(self.driver, self.time, self.lua.table_from(s))

    def run(self):
        for _ in range(1000):
            if self.driver.stage == 'done': break
            self.step()
        assert self.driver.stage == 'done'
        return dict(self.driver.checks.items())

    def analyze(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)/'result.json'
            path.write_text(json.dumps(dict(status=self.driver.result, reason=self.driver.reason, scenario='systems')))
            with path.with_suffix('.csv').open('w', newline='') as stream:
                writer = csv.DictWriter(stream, fieldnames=list(self.rows[0]))
                writer.writeheader(); writer.writerows(self.rows)
            return analyze(path)


class SystemsAutomation(unittest.TestCase):
    def test_full_sequence_and_independent_report(self):
        p = Pilot(); checks = p.run()
        self.assertEqual(len(checks), 12)
        self.assertEqual(set(checks.values()), {'PASS'})
        self.assertEqual(json.loads('{'+p.driver.summary(p.driver)+'}')['checks'], checks)
        self.assertEqual(p.analyze()['status'], 'PASS')
        self.assertEqual(p.s['com1_hz'], 305000000)
        self.assertEqual(p.s['ap_active'], 0)
        self.assertNotIn((16, 10718, 1), p.commands)

    def test_radio_requests_without_achieved_tuning_fail(self):
        p = Pilot('radio'); checks = p.run()
        self.assertEqual(checks['radio1'], 'FAIL')
        self.assertEqual(checks['radio2'], 'FAIL')
        self.assertEqual(checks['radio3'], 'FAIL')
        self.assertEqual(checks['altitude_hold'], 'PASS', 'Independent cases still run')
        self.assertEqual(p.analyze()['status'], 'FAIL')

    def test_countermeasure_cockpit_count_without_export_change_fails(self):
        p = Pilot('cm'); checks = p.run()
        self.assertEqual(checks['flare'], 'FAIL'); self.assertEqual(checks['chaff'], 'FAIL')
        self.assertEqual(p.analyze()['status'], 'FAIL')

    def test_engaged_autopilot_that_does_not_hold_altitude_fails(self):
        p = Pilot('ap'); checks = p.run()
        self.assertEqual(checks['altitude_hold'], 'FAIL')
        self.assertEqual(checks['ap_disconnect'], 'PASS')
        self.assertEqual(p.analyze()['status'], 'FAIL')

    def test_navigation_geometry_error_is_not_a_valid_flag_pass(self):
        p = Pilot('nav'); checks = p.run()
        self.assertEqual(checks['navigation'], 'FAIL')
        self.assertEqual(checks['waypoint_restore'], 'FAIL')
        self.assertEqual(p.analyze()['status'], 'FAIL')

    def test_independent_report_rejects_stale_physical_data(self):
        p = Pilot(); p.run()
        for row in p.rows: row['physical_stamp'] = 0
        self.assertIn('physical_freshness', p.analyze()['reasons'])

    def test_reset_aborts_instead_of_joining_two_aircraft_lifetimes(self):
        p = Pilot()
        while p.driver.stage == 'warmup': p.step()
        p.step(); p.s['generation'] = 2; p.step()
        self.assertEqual(p.driver.result, 'ERROR')
        self.assertEqual(p.driver.reason, 'physical_generation_changed')

    def test_real_reader_schema_and_torn_physical_data(self):
        runtime = LuaRuntime(unpack_returned_tuples=True)
        schema = (ROOT / 'tools/diagnostics/SystemsTestSchema.lua').read_text()
        reader = (ROOT / 'tools/diagnostics/SystemsTestRead.lua').read_text()
        runtime.execute('''
        reads=0; tear=false
        function LoGetSelfData() return {Name='F-22A',Position={x=100,y=9000,z=200}} end
        function LoGetModelTime() return 10 end
        function LoGetSnares() return {flare=120,chaff=120} end
        function get_param_handle(name) return {get=function()
          if name=='F22_COM_RESULT_SEQUENCE' then return 2 end
          if name=='EFM_PHYSICAL_STAMP' then reads=reads+1; return tear and reads or 10 end
          return 1
        end} end
        ''')
        source = 'local schema=(function()\n'+schema+'\nend)()\n'+reader
        values = runtime.execute(source).split(',')
        self.assertEqual(len(values), len(runtime.execute(schema))+6)
        self.assertEqual(list(map(float, values[:4])), [10, 100, 200, 9000])
        runtime.execute('tear=true; reads=0')
        with self.assertRaisesRegex(Exception, 'Physical publication changed'):
            runtime.execute(source)

    def test_systems_mission_has_route_and_no_armed_convoy_script(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)/'F22-Systems-AutoTest.miz'
            build(path, 'systems')
            with ZipFile(path) as archive: mission = read_mission(archive.read('mission'))
            text = mission['trigrules'][1]['actions'][1]['text']
            self.assertNotIn('convoy.run()', text)
            self.assertIn('F22_SYSTEMS_AUTOTEST', text)


if __name__ == '__main__': unittest.main()
