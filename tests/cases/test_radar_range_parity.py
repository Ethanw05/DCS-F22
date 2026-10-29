"""Long-range controls, measured-track display and cue boundaries; no DCS claims."""
import math
import unittest

from host import Host
from test_radar_source_contract import system_host, current_frame
from test_radar_resource_tasking import callbacks, physical_frame


class RadarRangeParity(unittest.TestCase):
    def test_saved_range_controls_publish_full_extent_and_remain_bounded(self):
        h = system_host()
        current_frame(h, 10)
        h.update()
        for expected in (160, 210, 260, 260):
            h.env.SetCommand(10607, 1)
            h.env.SetCommand(10607, 0)
            h.update()
            self.assertEqual(h.get('F22_AESA_CONTROL_RANGE'), expected * 1852)
        for _ in range(12):
            h.env.SetCommand(10608, 1)
            h.env.SetCommand(10608, 0)
        h.update()
        self.assertEqual(h.get('F22_AESA_CONTROL_RANGE'), 5 * 1852)

    def test_long_range_measured_tws_target_reaches_hud_without_weapon_authority(self):
        h = system_host()
        for _ in range(3):
            h.env.SetCommand(10607, 1)
            h.env.SetCommand(10607, 0)
        h.env.SetCommand(10602, 1)
        for now, sequence in ((10, 2), (10.1, 4)):
            current_frame(h, now, sequence)
            h.seed({'F22A_01_N': 250 * 1852})
            h.update()
        h.env.SetCommand(10618, 1)
        h.update()
        self.assertEqual(h.get('F22_RADAR_DESIGNATION_VALID'), 1)
        self.assertAlmostEqual(h.get('F22_RADAR_DESIGNATION_RANGE'), 250 * 1852)
        h.load('Systems/Radar_Data_Bridge.lua')
        h.update()
        self.assertEqual(h.get('HUD_TD_VALID'), 1)
        self.assertAlmostEqual(h.get('HUD_TD_RANGE_NM'), 250)
        self.assertEqual(h.get('HUD_AA_TARGET_VALID'), 0)
        self.assertEqual(h.get('HUD_GUN_TARGET_VALID'), 0)
        h.seed({'F22_RADAR_DESIGNATION_RANGE': 260 * 1852 + 1})
        h.update()
        self.assertEqual(h.get('HUD_TD_VALID'), 0)

    def test_stt_contract_preserves_long_range_and_rejects_stale_or_invalid(self):
        h = Host()
        callbacks(h)
        stt = h.load('Systems/Radar_STT.lua')
        h.seed(dict(MAIN_POWER=1, RADAR_PWR=1, F22_RADAR_BACKEND_READY=1,
                    F22N_RADAR_MODE=3, F22_RADAR_STT_VALID=1, F22_STT_MOTION_VALID=1,
                    F22_RADAR_STT_TIME=10, F22_STT_TIME=10, F22_RADAR_STT_SOURCE_ID=42,
                    F22_STT_ID=42, F22_RADAR_STT_RANGE=260*1852,
                    F22_RADAR_STT_AZIMUTH=0, F22_RADAR_STT_ELEVATION=0))
        self.assertEqual(stt.read(h.env.sample, 10).range, 260*1852)
        self.assertIsNone(stt.read(h.env.sample, 10.51))
        for value in (260*1852+1, -1, math.nan, math.inf):
            h.seed({'F22_RADAR_STT_RANGE': value})
            self.assertIsNone(stt.read(h.env.sample, 10))

    def test_long_range_donor_cues_search_without_creating_measured_tracks(self):
        h = Host()
        callbacks(h)
        physical_frame(h)
        h.state.time = 10
        h.seed(dict(F22_DL_RX_SCHEMA=2, F22_DL_RX_EPOCH=1,
                    F22_RADAR_DONOR_READY=1, F22_RADAR_DONOR_TIME=10))
        link = h.load('Systems/Radar_Donor_Link.lua').new(h.env.sample, h.env.publish)
        consumer = h.load('Systems/Radar_Donor_Cue.lua').new(h.env.sample, h.env.publish)
        computer = h.load('Systems/Radar_Computer.lua').new()
        computer.power, computer.mode, computer.clock = True, 'TWS', 10
        pose = h.lua.table_from(dict(north=0, altitude=5000, east=0, heading=0, pitch=0, roll=0))
        donor = h.lua.table_from(dict(source=4294967295, n=250*1852, u=5000, e=0,
                                     vn=0, vu=0, ve=0, epoch=1, observation_known=True,
                                     time=10, received=10, reporter=4, link=1))
        h.seed(dict(F22_RADAR_DONOR_READY=1, F22_RADAR_DONOR_TIME=10))
        link.update(link, 10, donor, True)
        self.assertTrue(link.command(link))
        link.update(link, 10, donor, True)
        base = computer.search_plan(computer, h.lua.table())
        plan = consumer.apply(consumer, 10, pose, base, True, computer)
        self.assertTrue(plan.rf_cued)
        self.assertGreater(plan.cue_range, 250*1852)
        self.assertLessEqual(plan.cue_range, 260*1852)
        self.assertEqual(len(list(computer.tracks.items())), 0)
        self.assertFalse(computer.supportable(computer, None))
        self.assertEqual(h.get('F22_RADAR_DONOR_SOURCE'), 4294967295)
        for invalid in (0, -1, 4294967296, 1.5, math.nan, math.inf):
            h.seed({'F22_DONOR_CUE_SOURCE': invalid})
            self.assertIsNone(consumer.apply(consumer, 10, pose, base, True, computer).rf_cued)
        h.seed({'F22_DONOR_CUE_SOURCE': 4294967295})
        self.assertIsNone(consumer.apply(consumer, 10.3, pose, base, True, computer).rf_cued)


if __name__ == '__main__':
    unittest.main()
