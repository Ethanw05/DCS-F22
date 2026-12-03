"""Production NAV GPS indication under independent host/avionics clock faults."""
import unittest
from navigation_ports import seed_physical
from test_navigation_parity import navigation_device


class GPSObservationLifecycle(unittest.TestCase):
    def frame(self, h, now, clock=None, generation=3):
        h.state.time = now
        seed_physical(h, clock=now if clock is None else clock, generation=generation)
        h.execute('gins:update()')
        h.update()

    def test_stopped_producer_expires_and_age_uses_independent_model_time(self):
        h = navigation_device()
        self.assertEqual(h.get('F22_GPS_OBSERVATION_VALID'), 1)
        h.state.time = 30
        h.update()
        self.assertEqual(h.get('F22_GPS_OBSERVATION_VALID'), 0)
        self.assertEqual(h.get('F22_GPS_OBSERVATION_TIME'), 10)
        self.assertEqual(h.get('F22_GPS_OBSERVATION_AGE'), 20)
        self.frame(h, 30.05)
        self.assertEqual(h.get('F22_GPS_OBSERVATION_VALID'), 1)
        self.assertEqual(h.get('F22_GPS_OBSERVATION_AGE'), 0)

    def test_fresh_world_stamp_cannot_hide_stopped_avionics_clock(self):
        h = navigation_device()
        self.frame(h, 11, clock=10)
        self.assertEqual(h.get('F22_GPS_OBSERVATION_VALID'), 0)
        self.assertEqual(h.get('F22_GPS_OBSERVATION_AGE'), 1)

    def test_paused_model_does_not_create_false_loss(self):
        h = navigation_device()
        for _ in range(100):
            h.update()
        self.assertEqual(h.get('F22_GPS_OBSERVATION_VALID'), 1)
        self.assertEqual(h.get('F22_GPS_OBSERVATION_AGE'), 0)

    def test_power_loss_clears_history_and_restore_requires_current_source(self):
        h = navigation_device()
        h.seed({'MAIN_POWER': 0})
        h.update()
        for key in ['TIME', 'AGE']:
            self.assertEqual(h.get('F22_GPS_OBSERVATION_' + key), -1)
        h.state.time = 11
        h.seed({'MAIN_POWER': 1})
        h.update()
        self.assertEqual(h.get('F22_GPS_OBSERVATION_VALID'), 0)
        self.frame(h, 11.05)
        self.assertEqual(h.get('F22_GPS_OBSERVATION_VALID'), 1)

    def test_invalid_clock_clears_history(self):
        for value in [float('nan'), float('inf'), -1]:
            with self.subTest(value=value):
                h = navigation_device()
                h.seed({'F22_AP_CLOCK': value})
                h.update()
                self.assertEqual(h.get('F22_GPS_OBSERVATION_VALID'), 0)
                self.assertEqual(h.get('F22_GPS_OBSERVATION_AGE'), -1)

    def test_clock_rewind_does_not_reuse_previous_fix(self):
        h = navigation_device()
        self.frame(h, 11, clock=1)
        self.assertEqual(h.get('F22_GPS_OBSERVATION_VALID'), 0)
        self.assertEqual(h.get('F22_GPS_OBSERVATION_TIME'), -1)
        self.frame(h, 11.05, clock=1.05)
        self.assertEqual(h.get('F22_GPS_OBSERVATION_VALID'), 1)

    def test_world_rewind_retires_old_generation(self):
        h = navigation_device()
        self.frame(h, 1, clock=11)
        self.assertEqual(h.get('F22_GPS_OBSERVATION_VALID'), 0)
        self.assertEqual(h.get('F22_GPS_OBSERVATION_AGE'), -1)
        self.frame(h, 1.05, clock=11.05)
        self.assertEqual(h.get('F22_GPS_OBSERVATION_VALID'), 0)
        self.frame(h, 1.10, clock=11.10, generation=4)
        self.frame(h, 1.15, clock=11.15, generation=4)
        self.assertEqual(h.get('F22_GPS_OBSERVATION_VALID'), 1)

    def test_receiver_loss_ages_last_fix_and_recovery_renews_it(self):
        h = navigation_device()
        h.seed({'F22_GPS_FAILURE': 1})
        self.frame(h, 10.1)
        self.assertEqual(h.get('F22_GPS_OBSERVATION_VALID'), 0)
        self.assertAlmostEqual(h.get('F22_GPS_OBSERVATION_AGE'), .1)
        self.assertEqual(h.get('F22_INS_COASTING'), 1)
        h.seed({'F22_GPS_FAILURE': 0})
        self.frame(h, 10.2)
        self.assertEqual(h.get('F22_GPS_OBSERVATION_VALID'), 1)
        self.assertEqual(h.get('F22_INS_COASTING'), 0)

    def test_velocity_loss_does_not_invent_gps_loss(self):
        h = navigation_device()
        h.seed({'EFM_HUD_KINEMATICS_VALID': 0})
        h.update()
        self.assertEqual(h.get('F22_GPS_OBSERVATION_VALID'), 1)

    def test_invalid_position_ages_observation(self):
        h = navigation_device()
        h.sensor('getSelfCoordinates', (float('nan'), 1000, 0))
        self.frame(h, 10.1)
        self.assertEqual(h.get('F22_GPS_OBSERVATION_VALID'), 0)
        self.assertAlmostEqual(h.get('F22_GPS_OBSERVATION_AGE'), .1)


if __name__ == '__main__':
    unittest.main()
