"""Exercise the actual opt-in test pilot and independently challenge its verdict."""
import csv
import json
import sys
import tempfile
import shutil
import unittest
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
from convoy_flight_test import analyze, build
from build_convoy_stress import read_mission
from zipfile import ZipFile


class Pilot:
    def __init__(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        module = self.lua.execute((ROOT / "tools/diagnostics/ConvoyTestDriver.lua").read_text())
        self.commands, self.events, self.rows = [], [], []
        self.driver = module.new(lambda *v: self.commands.append(v), lambda *v: self.events.append(v))
        self.time = 0
        self.s = dict(epoch=1, track_valid=1, association=1, live=1, target_valid=1,
                      track_id=7, track_time=0, request=9, stores=8, armed=0,
                      cursor_x=0, cursor_y=0, target_x=0, target_y=0, fresh_count=5, candidate=1, shots=0)

    def step(self, delta=.1):
        self.time = round(self.time + delta, 6)
        self.s['track_time'] = self.time
        for device, command, value in self.commands:
            if (device, command) == (4, 10806): self.s['armed'] = value
        self.rows.append(dict(self.s, time=self.time, stage=self.driver.stage))
        self.driver.tick(self.driver, self.time, self.lua.table_from(self.s))

    def until(self, stage):
        for _ in range(1500):
            if self.driver.stage in (stage, 'done'): break
            self.step()
        assert self.driver.stage == stage, (self.driver.stage, self.driver.reason)

    def result(self):
        return dict(status=self.driver.result, reason=self.driver.reason)


class ConvoyAutomationTests(unittest.TestCase):
    def test_full_chain_requires_spawn_and_inventory(self):
        p = Pilot(); p.until('release')
        self.assertGreaterEqual(p.driver.streak, 20)
        self.assertIn((16, 10718, 1), p.commands)
        p.s['shots'] = 1
        p.step()
        self.assertEqual(p.driver.stage, 'release', 'A shot event alone cannot pass')
        p.s['stores'] = 7
        p.step()
        self.assertEqual(p.driver.result, 'PASS')
        self.assertEqual(p.commands[-1], (4, 10806, 0))
        self.assertEqual(self.analyze_pilot(p)['status'], 'PASS')

    def analyze_pilot(self, pilot):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'result.json'
            path.write_text(json.dumps(pilot.result()))
            with path.with_suffix('.csv').open('w', newline='') as stream:
                writer = csv.DictWriter(stream, fieldnames=list(pilot.rows[0]))
                writer.writeheader(); writer.writerows(pilot.rows)
            return analyze(path)

    def test_rack_program_requires_all_eight_events_and_inventory_changes(self):
        p = Pilot()
        p.driver.release_quantity = 8
        p.driver.track_duration = 5
        p.driver.altitude_hold_captured = True
        p.until('release')
        self.assertEqual(p.commands.count((4, 10973, 1)), 7)
        self.assertNotIn((25, 10950, 1), p.commands)
        for count in range(1, 8):
            p.s.update(shots=count, stores=8-count)
            p.step()
            self.assertEqual(p.driver.stage, 'release')
        p.s.update(shots=8, stores=1)
        p.step()
        self.assertEqual(p.driver.stage, 'release')
        p.s['stores'] = 0
        p.step()
        self.assertEqual(p.driver.result, 'PASS')

    def test_more_releases_than_programmed_fail(self):
        p = Pilot(); p.until('release')
        p.s.update(shots=2, stores=6)
        p.step()
        self.assertEqual(p.driver.reason, 'released_more_than_programmed')

    def test_no_detection_times_out_without_release(self):
        p = Pilot(); p.s['fresh_count'] = 0
        p.until('done')
        self.assertEqual(p.driver.reason, 'search_timeout')
        self.assertNotIn((16, 10718, 1), p.commands)

    def test_track_loss_is_a_failure_not_reacquisition(self):
        p = Pilot(); p.until('track'); p.s['live'] = 0; p.step()
        self.assertEqual(p.driver.reason, 'track_stale_or_lost')

    def test_changed_target_and_clock_fail(self):
        for key in ('track_id', 'epoch', 'request'):
            p = Pilot(); p.until('track'); p.s[key] += 1; p.step()
            self.assertEqual(p.driver.reason, 'track_identity_changed')
        p = Pilot(); p.step(); p.step(-1)
        self.assertEqual(p.driver.result, 'ERROR')

    def test_master_safe_violation_fails(self):
        p = Pilot(); p.until('safe'); p.s['stores'] = 7; p.step()
        self.assertEqual(p.driver.reason, 'released_while_safe')

    def test_release_command_and_inventory_alone_cannot_pass(self):
        p = Pilot(); p.until('release'); p.s['stores'] = 7; p.until('done')
        self.assertEqual(p.driver.reason, 'release_timeout')
        self.assertNotEqual(self.analyze_pilot(p)['status'], 'PASS')

    def test_analyzer_rejects_false_pass_and_missing_data(self):
        p = Pilot(); p.until('release'); p.s.update(shots=1, stores=7); p.step()
        for row in p.rows:
            if row['stage'] == 'track': row['track_time'] = 0
        self.assertIn('stale_or_invalid_track', self.analyze_pilot(p)['reasons'])
        p.rows = p.rows[-1:]
        self.assertNotEqual(self.analyze_pilot(p)['status'], 'PASS')

    def test_generated_mission_keeps_convoys_and_adds_observer(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'F22-Convoy-AutoTest.miz'
            build(path)
            with ZipFile(path) as archive:
                m = read_mission(archive.read('mission'))
            text = m['trigrules'][1]['actions'][1]['text']
            self.assertIn('convoy.run()', text)
            self.assertIn('world.addEventHandler(events)', text)
            self.assertIn('F22ConvoyTestShots', text)

    def test_export_reader_rejects_torn_native_snapshot(self):
        runtime = LuaRuntime(unpack_returned_tuples=True)
        runtime.execute('''
        function LoGetSelfData() return {Name='F-22A'} end
        function LoGetModelTime() return 100 end
        reads=0; tear=false
        function get_param_handle(name)
          return {get=function()
            if name=='F22_AG_NATIVE_SOURCE_EPOCH' then return 1 end
            if name=='F22_AG_NATIVE_SEQUENCE' then
              reads=reads+1; return tear and reads*2 or 2
            end
            return 0
          end}
        end
        ''')
        source = (ROOT / 'tools/diagnostics/ConvoyTestRead.lua').read_text()
        self.assertEqual(len(runtime.execute(source).split(',')), 30)
        runtime.execute('tear=true; reads=0')
        with self.assertRaisesRegex(Exception, 'publication changed'):
            runtime.execute(source)

    def test_hook_inert_elsewhere_and_bridge_failure_is_error(self):
        with tempfile.TemporaryDirectory() as directory:
            profile = Path(directory)
            target = profile / 'Scripts/F22ConvoyTest'
            target.mkdir(parents=True); (profile / 'Logs').mkdir()
            for name in ('ConvoyTestDriver.lua', 'ConvoyTestRead.lua'):
                shutil.copyfile(ROOT / 'tools/diagnostics' / name, target / name)
            (target / 'installation.json').write_text('{}')
            runtime = LuaRuntime(unpack_returned_tuples=True)
            runtime.globals().profile = profile.as_posix() + '/'
            runtime.execute('''
            clock=0; calls=0; mission='ordinary.miz'
            lfs={writedir=function() return profile end}
            log={INFO=1,write=function() end}
            net={dostring_in=function(_,code)
              calls=calls+1
              if code:find('SetCommand',1,true) then return 'OK' end
              return nil,'bridge failure'
            end}
            DCS={getMissionFilename=function() return mission end,
              getModelTime=function() return clock end, setPause=function() end,
              setUserCallbacks=function(value) callbacks=value end}
            ''')
            runtime.execute((ROOT / 'tools/diagnostics/F22ConvoyAutoTest.lua').read_text())
            runtime.execute('callbacks.onSimulationStart(); callbacks.onSimulationFrame()')
            self.assertEqual(runtime.globals().calls, 0)
            runtime.execute("mission='/Missions/F22-Convoy-AutoTest.miz'; callbacks.onSimulationStart()")
            runtime.execute('for i=1,120 do clock=i*.11; callbacks.onSimulationFrame() end')
            reports = [p for p in (profile / 'Logs').glob('*.json') if '.identity.' not in p.name]
            self.assertEqual(len(reports), 1)
            self.assertEqual(json.loads(reports[0].read_text())['status'], 'ERROR')

    def test_mission_event_excludes_other_weapons_and_other_aircraft(self):
        runtime = LuaRuntime(unpack_returned_tuples=True)
        runtime.execute('''
        world={event={S_EVENT_SHOT=1},addEventHandler=function(v) handler=v end}
        env={info=function() end}; timer={getTime=function() return 10 end}
        function shot(name,weapon)
          handler:onEvent({id=1,initiator={getName=function() return name end},
            weapon={getTypeName=function() return weapon end}})
        end
        ''')
        runtime.execute((ROOT / 'tools/diagnostics/ConvoyTestMission.lua').read_text())
        runtime.execute("shot('Raptor 1-2','F22_GBU39'); shot('Raptor 1-1','AIM_120')")
        self.assertEqual(runtime.globals().F22ConvoyTestShots, 0)
        runtime.execute("shot('Raptor 1-1','F22_GBU39')")
        self.assertEqual(runtime.globals().F22ConvoyTestShots, 1)


if __name__ == '__main__':
    unittest.main()
