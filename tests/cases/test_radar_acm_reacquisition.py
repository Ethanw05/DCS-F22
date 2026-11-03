"""A rejected or lost target remains acquirable in the selected ACM pattern."""
import math
import os
import unittest

from test_radar_source_contract import current_frame, system_host


def gun_radar(pattern=10604):
    h = system_host()
    h.seed({'HUD_MODE': 5})
    h.env.SetCommand(pattern, 1)
    return h


def report(h, now, stamp=None, angle=0, source=42, valid=True):
    sequence = (h.get('F22_AESA_SEQUENCE') or 0) + 2
    current_frame(h, now, sequence, source=source)
    h.seed({'F22A_01_N': 5000*math.cos(math.radians(angle)),
            'F22A_01_E': 5000*math.sin(math.radians(angle)),
            'F22A_01_TIME': now if stamp is None else stamp,
            'F22A_01_VALID': int(valid)})
    h.update()


def locked(h):
    report(h, 10)
    report(h, 10.1)
    report(h, 10.2)
    assert h.get('F22_RADAR_STT_VALID') == 1


class AcmReacquisition(unittest.TestCase):
    def test_gun_vertical_reject_reacquires_same_source_without_mode_change(self):
        for cancel in (10664, 10609):
            with self.subTest(cancel=cancel):
                h = gun_radar()
                locked(h)
                h.env.SetCommand(cancel, 1)
                report(h, 10.25, stamp=10.2)
                self.assertEqual(h.get('F22_RADAR_STT_VALID'), 0)
                self.assertEqual(h.get('F22_RADAR_MODE_TEXT'), 'VACQ')
                self.assertEqual(h.get('F22_ACM_MODE'), 2)
                report(h, 10.3)
                self.assertEqual(h.get('F22_RADAR_MODE_TEXT'), 'ACQ')
                self.assertEqual(h.get('F22_RADAR_STT_VALID'), 0)
                report(h, 10.4)
                self.assertEqual(h.get('F22_RADAR_STT_VALID'), 1)
                self.assertEqual(h.get('F22_RADAR_STT_SOURCE_ID'), 42)
                self.assertEqual(h.get('HUD_MODE'), 5)

    def test_lost_lock_returns_to_vertical_and_requires_a_new_measurement(self):
        h = gun_radar()
        locked(h)
        report(h, 10.8, stamp=10.2)
        self.assertEqual(h.get('F22_RADAR_STT_VALID'), 0)
        self.assertEqual(h.get('F22_ACM_MODE'), 2)
        report(h, 10.85, stamp=10.2)
        self.assertEqual(h.get('F22_RADAR_STT_VALID'), 0)
        report(h, 10.9)
        self.assertEqual(h.get('F22_RADAR_STT_VALID'), 1)
        self.assertEqual(h.get('F22_RADAR_STT_SOURCE_ID'), 42)

    def test_rejected_target_can_leave_and_reenter_each_acm_gate(self):
        for pattern in (10604, 10605, 10622):
            with self.subTest(pattern=pattern):
                h = gun_radar(pattern)
                locked(h)
                h.env.SetCommand(10664, 1)
                report(h, 10.3, angle=30)
                self.assertEqual(h.get('F22_RADAR_STT_VALID'), 0)
                self.assertNotEqual(h.get('F22_RADAR_MODE_TEXT'), 'ACQ')
                report(h, 10.4)
                self.assertEqual(h.get('F22_RADAR_MODE_TEXT'), 'ACQ')
                report(h, 10.5)
                self.assertEqual(h.get('F22_RADAR_STT_VALID'), 1)

    def test_rejection_does_not_expire_from_time_or_packet_copies(self):
        h = gun_radar()
        locked(h)
        h.env.SetCommand(10664, 1)
        for now in (10.3, 10.6, 11, 14, 18):
            report(h, now, stamp=10.2)
            self.assertEqual(h.get('F22_RADAR_STT_VALID'), 0)
            self.assertEqual(h.get('F22_RADAR_MODE_TEXT'), 'VACQ')
        report(h, 18.1)
        self.assertEqual(h.get('F22_RADAR_MODE_TEXT'), 'ACQ')
        report(h, 18.2)
        self.assertEqual(h.get('F22_RADAR_STT_VALID'), 1)

    def test_rejecting_an_unconfirmed_request_cancels_before_reacquisition(self):
        h = gun_radar()
        report(h, 10)
        self.assertEqual(h.get('F22_RADAR_MODE_TEXT'), 'ACQ')
        h.env.SetCommand(10664, 1)
        report(h, 10.05, stamp=10)
        self.assertEqual(h.get('F22_RADAR_MODE_TEXT'), 'VACQ')
        report(h, 10.1)
        self.assertEqual(h.get('F22_RADAR_STT_VALID'), 0)
        report(h, 10.2)
        self.assertEqual(h.get('F22_RADAR_STT_VALID'), 1)

    def test_explicit_pattern_selection_can_retry_retained_return(self):
        h = gun_radar()
        locked(h)
        h.env.SetCommand(10664, 1)
        report(h, 10.25, stamp=10.2)
        h.env.SetCommand(10604, 1)
        report(h, 10.3, stamp=10.2)
        self.assertEqual(h.get('F22_RADAR_MODE_TEXT'), 'ACQ')
        self.assertEqual(h.get('F22_RADAR_STT_VALID'), 0)
        report(h, 10.4)
        self.assertEqual(h.get('F22_RADAR_STT_VALID'), 1)

    def test_delayed_measurement_from_before_reject_cannot_rearm_acquisition(self):
        h = gun_radar()
        locked(h)
        report(h, 10.6, stamp=10.2)
        h.env.SetCommand(10664, 1)
        for now in (10.65, 10.7):
            report(h, now, stamp=10.5)
            self.assertEqual(h.get('F22_RADAR_MODE_TEXT'), 'VACQ')
        report(h, 10.8)
        self.assertEqual(h.get('F22_RADAR_MODE_TEXT'), 'ACQ')
        report(h, 10.9)
        self.assertEqual(h.get('F22_RADAR_STT_VALID'), 1)

    def test_lost_native_file_recovers_without_reselecting_vertical(self):
        h = gun_radar()
        locked(h)
        report(h, 10.3, valid=False)
        self.assertEqual(h.get('F22_RADAR_STT_VALID'), 0)
        self.assertEqual(h.get('F22_ACM_MODE'), 2)
        report(h, 10.4)
        self.assertEqual(h.get('F22_RADAR_MODE_TEXT'), 'ACQ')
        report(h, 10.5)
        self.assertEqual(h.get('F22_RADAR_STT_VALID'), 1)

    @unittest.skipUnless(os.environ.get('F22_RADAR_INTERLEAVE_EXE'), 'Requires compiled native radar bridge')
    def test_native_measurements_reacquire_after_repeated_gun_vertical_rejects(self):
        from test_radar_interleave import OwnerBridge
        h = gun_radar()
        bridge = OwnerBridge('--acm-bridge')
        self.addCleanup(bridge.close)
        tick = 0

        def acquire():
            nonlocal tick
            for _ in range(500):
                tick += 1
                bridge.step(h, tick*.02)
                if h.get('F22_RADAR_STT_VALID') == 1:
                    return h.get('F22_RADAR_STT_SOURCE_ID')
            self.fail('Native measured target did not acquire in vertical mode')

        source = acquire()
        for _ in range(2):
            h.env.SetCommand(10664, 1)
            tick += 1
            bridge.step(h, tick*.02)
            self.assertEqual(h.get('F22_RADAR_STT_VALID'), 0)
            self.assertEqual(h.get('F22_ACM_MODE'), 2)
            self.assertEqual(acquire(), source)
        self.assertGreater(h.get('F22_AESA_TRACK_DWELLS'), 0)


if __name__ == '__main__':
    unittest.main()
