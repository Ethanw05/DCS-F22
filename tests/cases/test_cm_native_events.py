"""Real native-warning snapshot -> CM controls -> native effect count ports."""
import unittest
from test_cm_lifecycle import CMHost


class WarningCM(CMHost):
    def __init__(self):
        super().__init__()
        self.env.chaff = self.env.flare = 200
        self.epoch = 1
        self.source = 101
        self.live = True
        self.decision = 4
        self.publish_warning()
        self.tick()

    def publish_warning(self):
        now = self.state.time
        self.seed({'F22_MWS_POWER': 1, 'F22_MWS_READY': 1,
                   'EFM_PHYSICAL_WORLD_STAMP': now, 'EFM_PHYSICAL_WORLD_CLOCK_KIND': 2,
                   'F22_MWS_NATIVE_SCHEMA': 1, 'F22_MWS_NATIVE_EPOCH': self.epoch,
                   'F22_MWS_NATIVE_SEQUENCE': 2, 'F22_MWS_NATIVE_READY': 1,
                   'F22_MWS_NATIVE_TIME': now, 'F22_MWS_NATIVE_01_VALID': int(self.live),
                   'F22_MWS_NATIVE_01_SOURCE': self.source,
                   'F22_MWS_NATIVE_01_TIME': now, 'F22_MWS_NATIVE_01_AZ': .2,
                   'F22_MWS_NATIVE_01_EL': 0, 'F22_MWS_NATIVE_01_THREAT': 1,
                   'F22_MWS_NATIVE_01_DECISION': self.decision,
                   'F22_MWS_NATIVE_01_EVIDENCE_TIME': now})

    def step(self, seconds=.05):
        self.state.time += seconds
        self.seed({'EFM_PHYSICAL_STAMP': self.state.time, 'F22_AP_CLOCK': self.state.time})
        self.publish_warning()
        self.update()

    def mode(self, number):
        for _ in range(number - 1):
            self.press(11107)


class NativeThreatCountermeasures(unittest.TestCase):
    def test_manual_programs_survive_missing_sensor_in_all_modes(self):
        for mode in (1, 2, 3):
            h = CMHost()
            for _ in range(mode - 1):
                h.press(11107)
            h.press(11100)
            for _ in range(40):
                h.tick()
            self.assertEqual(h.get('F22_CM_COMPLETED_SEQUENCE'), 1, mode)
            self.assertEqual(h.env.calls, 8, mode)

    def test_new_decision_with_old_evidence_cannot_trigger(self):
        h = WarningCM()
        h.mode(3)
        h.press(11111)
        h.seed({'F22_MWS_NATIVE_01_EVIDENCE_TIME': h.state.time - 4})
        h.update()
        self.assertEqual(h.env.calls, 0)

    def test_auto_requires_authorization_and_deduplicates_persistent_threat(self):
        h = WarningCM()
        h.mode(3)
        h.step()
        self.assertEqual(h.env.calls, 0)
        h.press(11111)
        for _ in range(80):
            h.step()
        self.assertEqual(h.get('F22_CM_COMPLETED_SEQUENCE'), 1)
        self.assertEqual((h.env.chaff, h.env.flare), (196, 196))
        h.source = 102
        for _ in range(40):
            h.step()
        self.assertEqual(h.get('F22_CM_COMPLETED_SEQUENCE'), 2)

    def test_semi_requires_current_event_and_separate_consent_each_time(self):
        h = WarningCM()
        h.mode(2)
        h.step()
        self.assertEqual(h.get('F22_CM_AWAITING_CONSENT'), 1)
        self.assertEqual(h.env.calls, 0)
        h.press(11111)
        for _ in range(40):
            h.step()
        self.assertEqual(h.get('F22_CM_COMPLETED_SEQUENCE'), 1)
        h.source = 102
        h.step()
        self.assertEqual(h.get('F22_CM_AWAITING_CONSENT'), 1)
        before = h.env.calls
        h.live = False
        h.step()
        h.press(11111)
        h.step()
        self.assertEqual(h.get('F22_CM_AWAITING_CONSENT'), 0)
        self.assertEqual(h.env.calls, before)

    def test_stale_torn_or_disabled_sensor_revokes_and_does_not_rearm(self):
        for name, value in [('F22_MWS_NATIVE_SEQUENCE', 3),
                            ('F22_MWS_NATIVE_TIME', 0), ('F22_MWS_POWER', 0),
                            ('F22_MWS_READY', 0), ('F22_MWS_NATIVE_SCHEMA', 99)]:
            h = WarningCM()
            h.mode(3)
            h.press(11111)
            h.seed({name: value})
            h.update()
            self.assertEqual(h.env.calls, 0, name)
            self.assertEqual(h.get('F22_CM_AUTHORIZED'), 0, name)
            h.step()
            self.assertEqual(h.env.calls, 0, name)

    def test_stopped_physical_publisher_cannot_keep_auto_available(self):
        h = WarningCM()
        h.mode(3)
        h.press(11111)
        h.state.time += .3
        h.seed({'F22_MWS_NATIVE_TIME': h.state.time,
                'F22_MWS_NATIVE_01_TIME': h.state.time,
                'F22_MWS_NATIVE_01_EVIDENCE_TIME': h.state.time})
        h.update()
        self.assertEqual(h.env.calls, 0)
        self.assertEqual(h.get('F22_CM_AUTHORIZED'), 0)
        self.assertEqual(h.get('F22_CM_AUTO_AVAILABLE'), 0)
    def test_epoch_change_revokes_auto_consent(self):
        h = WarningCM()
        h.mode(3)
        h.press(11111)
        h.epoch = 2
        h.step()
        self.assertEqual(h.get('F22_CM_AUTHORIZED'), 0)
        self.assertEqual(h.env.calls, 0)

    def test_held_threat_and_diagnostic_button_cannot_create_event(self):
        h = WarningCM()
        h.mode(3)
        h.press(11111)
        h.decision = 5
        h.publish_warning()
        h.press(11110)
        h.step()
        self.assertEqual(h.env.calls, 0)

    def test_dispatch_without_native_count_change_never_reports_completion(self):
        h = WarningCM()
        h.env.effects = False
        h.mode(3)
        h.press(11111)
        for _ in range(40):
            h.step()
        self.assertEqual(h.get('F22_CM_COMPLETED_SEQUENCE'), 0)
        self.assertEqual(h.get('F22_CM_UNCONFIRMED'), 1)
        self.assertEqual(h.env.calls, 2)

    def test_ten_editable_programs_preserve_original_direct_mapping(self):
        h = CMHost()
        self.assertEqual(h.get('F22_CM_DIRECT_BANK'), 2)
        for bank in range(1, 11):
            self.assertEqual(h.get('F22_CM_PROGRAM_SELECTED'), bank)
            self.assertGreater(h.get(f'F22_CM_PROGRAM_{bank}_CYCLES'), 0)
            h.press(10910)
        self.assertEqual(h.get('F22_CM_PROGRAM_SELECTED'), 1)
        h.press(11102)
        h.tick()
        self.assertEqual(h.get('F22_CM_RUNNING_BANK'), 3)


if __name__ == '__main__':
    unittest.main()
