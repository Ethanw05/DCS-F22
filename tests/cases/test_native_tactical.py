"""Requirements exercised through the compiled native owner and actual Lua ingress."""
import math
import os
from pathlib import Path
import sys
import unittest

from host import ROOT
sys.path.insert(0, str(ROOT / 'tools'))
import benchmark_hotpaths as bench
from benchmark_tactical_publication import workload
from verify_native_tactical import Native, step


class NativeTactical(unittest.TestCase):
    def setUp(self):
        self.native = Native(Path(os.environ['F22_TACTICAL_TEST_DLL']))
        self.addCleanup(self.native.close)
        self.host = bench.host()
        self.host.env.native_command = lambda command: self.native.command(self.native.pointer, int(command))
        self.host.execute('function dispatch_action(_,c,v) if c==10853 then native_command(v)end end')
        self.host.execute(workload(1))
        self.frame = 0

    def advance(self):
        self.frame += 1
        return step(self.host, self.native, self.frame)

    def set(self, name, value):
        self.host.env['values'][name] = value

    def get(self, name):
        return self.native.get(self.native.pointer, name.encode())

    def run_direct(self, changes, now=None):
        self.native.feed(changes)
        return self.native.update(self.native.pointer, now if now is not None else 100 + self.frame * .05)

    def row(self, source=1):
        for index in range(1, 65):
            prefix = f'F22_TACTICAL_{index:02d}_'
            if self.get(prefix + 'RADAR_SOURCE') == source:
                return prefix
        self.fail('Radar observation not published')

    def test_normal_picture_and_both_defensive_displays_publish(self):
        self.advance()
        self.assertGreater(self.get('F22_TACTICAL_COUNT'), 0)
        self.assertEqual(self.get('F22_TACTICAL_SEQUENCE') % 2, 0)
        self.assertEqual(self.get('F22_TSD_VALID'), 1)
        self.assertEqual(self.get('F22_DEFENSIVE_VALID'), 1)
        self.assertEqual(self.get('F22_DEF_OV_VALID'), 1)

    def test_odd_ingress_cannot_publish(self):
        self.advance()
        self.assertFalse(self.run_direct({'F22_TACTICAL_INPUT_SEQUENCE': 9}))
        self.assertEqual(self.get('F22_TACTICAL_SEQUENCE') % 2, 1)
        self.assertEqual(self.get('F22_TSD_VALID'), 0)
        self.assertEqual(self.get('F22_DEF_OV_VALID'), 0)

    def test_duplicate_request_does_not_run_fusion_twice(self):
        self.advance()
        before = self.get('F22_TACTICAL_SEQUENCE')
        self.assertTrue(self.run_direct({}))
        self.assertEqual(self.get('F22_TACTICAL_SEQUENCE'), before)

    def test_stale_ingress_retires_visible_outputs(self):
        self.advance()
        self.assertFalse(self.run_direct({}, 101))
        self.assertEqual(self.get('F22_TACTICAL_COUNT'), 0)
        self.assertEqual(self.get('F22_DONOR_VALID'), 0)
        self.assertEqual(self.get('F22_DEFENSIVE_VALID'), 0)

    def test_missing_conversion_does_not_become_a_healthy_zero(self):
        self.advance()
        self.native.fault(self.native.pointer, b'F22_TACTICAL_INPUT_TIME', b'')
        self.assertFalse(self.run_direct({}))
        self.assertEqual(self.get('F22_TSD_VALID'), 0)

    def test_torn_ingress_rejected(self):
        self.advance()
        self.native.torn(self.native.pointer, b'F22_TACTICAL_INPUT_POWER', b'F22_TACTICAL_INPUT_SEQUENCE')
        self.assertFalse(self.run_direct({}))
        self.assertEqual(self.get('F22_TACTICAL_SEQUENCE') % 2, 1)

    def test_native_write_failure_leaves_odd_packet_then_recovers(self):
        self.advance()
        row = self.row()
        self.native.fault(self.native.pointer, b'', (row + 'AZ').encode())
        self.host.env.step(2)
        self.native.feed(dict(self.host.env['values']))
        self.native.feed({'F22_RADAR_TACTICAL_01_AZ': .3})
        self.assertFalse(self.native.update(self.native.pointer, 100.1))
        self.assertEqual(self.get('F22_TACTICAL_SEQUENCE') % 2, 1)
        self.assertEqual(self.get('F22_DEF_OV_VALID'), 0)
        self.native.fault(self.native.pointer, b'', b'')
        self.assertTrue(self.native.update(self.native.pointer, 100.1))
        self.assertEqual(self.get(row + 'AZ'), .3)

    def test_generation_reset_retires_selected_donor(self):
        self.advance()
        self.host.env.picture.command(self.host.env.picture, 11140)
        self.advance()
        self.assertEqual(self.get('F22_DONOR_VALID'), 1)
        epoch = self.get('F22_TACTICAL_EPOCH')
        self.host.env.picture.reset(self.host.env.picture)
        self.advance()
        self.assertEqual(self.get('F22_DONOR_VALID'), 0)
        self.assertGreater(self.get('F22_TACTICAL_EPOCH'), epoch)

    def test_watchdog_withdrawal_does_not_poison_cached_display_gates(self):
        self.advance()
        self.host.env.picture.command(self.host.env.picture, 11140)
        self.advance()
        self.set('F22_TACTICAL_NATIVE_TIME', 0)
        self.advance()
        for key in ('F22_TSD_VALID', 'F22_DEFENSIVE_VALID', 'F22_DEF_OV_VALID',
                    'F22_DONOR_VALID', 'F22_TACTICAL_DONOR_VALID'):
            self.assertEqual(self.get(key), 1, key)

    def test_power_loss_clears_tracks_and_recovers(self):
        self.advance()
        self.host.execute('picture:update(100.1,{},false)')
        self.native.feed(dict(self.host.env['values']))
        self.assertTrue(self.native.update(self.native.pointer, 100.1))
        self.assertEqual(self.get('F22_TACTICAL_COUNT'), 0)
        self.assertEqual(self.get('F22_DEF_OV_VALID'), 0)
        for i in range(1, 65):
            self.assertEqual(self.get(f'F22_TACTICAL_{i:02d}_VALID'), 0)
        self.advance()
        self.assertGreater(self.get('F22_TACTICAL_COUNT'), 0)

    def test_expired_radar_packet_cannot_refresh_observation(self):
        self.advance()
        self.set('F22_RADAR_TACTICAL_SCHEMA', 0)
        for _ in range(6):
            self.advance()
        self.assertGreater(self.get(self.row() + 'RADAR_AGE'), .25)

    def test_torn_radar_packet_keeps_previous_observation(self):
        self.advance()
        before = self.get(self.row() + 'AZ')
        self.set('F22_RADAR_TACTICAL_01_AZ', .4)
        self.native.torn(self.native.pointer, b'F22_RADAR_TACTICAL_01_N', b'F22_RADAR_TACTICAL_SEQUENCE')
        self.advance()
        self.assertEqual(self.get(self.row() + 'AZ'), before)

    def test_invalid_radar_flag_rejects_whole_batch(self):
        self.set('F22_RADAR_TACTICAL_01_VELOCITY_VALID', 2)
        self.advance()
        for index in range(1, 65):
            self.assertEqual(self.get(f'F22_TACTICAL_{index:02d}_RADAR_SOURCE'), 0)

    def test_invalid_rf_geometry_is_not_sanitized_into_boresight(self):
        self.host.execute('rf[1].az=0/0')
        self.advance()
        self.assertEqual(self.get('F22_DEFENSIVE_COUNT'), 0)

    def test_unknown_donor_clock_stays_unknown_without_weapon_authority(self):
        self.advance()
        for i in range(1, 65):
            p = f'F22_TACTICAL_{i:02d}_'
            if self.get(p + 'DATALINK'):
                self.assertEqual(self.get(p + 'DATALINK_OBSERVATION_KNOWN'), 0)
            self.assertEqual(self.get(p + 'WEAPON_AUTHORITY'), 0)

    def test_invalid_donor_identity_rejects_packet(self):
        self.set('F22_DL_RX_01_PPLI', 1)
        self.set('F22_DL_RX_01_AFFILIATION', 1)
        self.advance()
        self.assertEqual(self.get('F22_DONOR_COUNT'), 0)

    def test_friendly_protection_and_conflict_are_independent(self):
        self.host.execute('rf[1].affiliation=1;rf[1].identity_time=100')
        self.set('F22_RADAR_TACTICAL_01_HOSTILE', 1)
        self.set('F22_RADAR_TACTICAL_01_IDENTITY_KNOWN', 1)
        self.set('F22_RADAR_TACTICAL_01_IDENTITY_TIME', 100)
        self.advance()
        p = self.row()
        self.assertEqual(self.get(p + 'AFFILIATION'), 1)
        self.assertEqual(self.get(p + 'FRIENDLY_PROTECTED'), 1)
        self.assertEqual(self.get(p + 'IDENTITY_CONFLICT'), 1)

    def test_defensive_detail_and_donor_commands_reach_native_owner(self):
        self.advance()
        for command in (10908, 11140):
            self.host.env.picture.command(self.host.env.picture, command)
        self.advance()
        self.assertEqual(self.get('F22_DEFENSIVE_DETAIL'), 1)
        self.assertEqual(self.get('F22_DONOR_VALID'), 1)
        self.host.env.picture.command(self.host.env.picture, 11144)
        self.advance()
        self.assertEqual(self.get('F22_DONOR_AWARENESS_ACCEPTED'), 1)
        self.assertEqual(self.get('F22_DONOR_WEAPON_AUTHORITY'), 0)

    def test_nav_and_passive_layers_preserve_control_semantics(self):
        self.host.env.picture.command(self.host.env.picture, 10915)
        self.host.env.picture.command(self.host.env.picture, 10916)
        self.advance()
        self.assertEqual(self.get('F22_TSD_NAV_LAYER'), 1)
        self.assertEqual(self.get('F22_TSD_PASSIVE_LAYER'), 0)

    def test_no_pose_disables_display_without_fabricating_coordinates(self):
        self.host.execute('sensors.getHeading=function()error("missing")end')
        self.advance()
        self.assertEqual(self.get('F22_TSD_VALID'), 0)
        self.assertEqual(self.get('F22_DEF_OV_VALID'), 0)

    def test_irst_withdrawal_removes_old_infrared_observations(self):
        for key, value in {'SEQ': 2, 'TIME': 100, 'EPOCH': 1, 'READY': 1,
                           '01_VALID': 1, '01_ID': 700, '01_TIME': 100, '01_AZ': -.2, '01_EL': 0}.items():
            self.set('F22_IRST_' + key, value)
        self.advance()
        self.assertTrue(any(self.get(f'F22_TACTICAL_{i:02d}_SOURCES') >= 16 for i in range(1, 65)))
        self.set('F22_IRST_READY', 0)
        self.advance()
        self.assertFalse(any(self.get(f'F22_TACTICAL_{i:02d}_SOURCES') >= 16 for i in range(1, 65)))

    def test_all_five_sensors_and_three_wingmen_reach_native_fusion(self):
        from benchmark_native_tactical import CAPACITY
        from benchmark_tactical_publication import workload
        self.host.execute(workload(64, True))
        self.host.execute(CAPACITY)
        self.advance()
        observed = [set() for _ in range(5)]
        for track in range(self.native.tracks(self.native.pointer)):
            for sensor in range(5):
                source = self.native.source(self.native.pointer, track, sensor)
                if source:
                    observed[sensor].add(source)
        self.assertEqual([len(rows) for rows in observed], [64, 16, 16, 64, 16])
        self.assertTrue({800, 801, 802}.issubset(observed[3]))
        self.assertEqual(self.get('F22_TACTICAL_COUNT'), 64)
        self.assertEqual(self.get('F22_TSD_VALID'), 1)


if __name__ == '__main__':
    unittest.main()
