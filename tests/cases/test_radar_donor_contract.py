"""I-RAD-004: actual donor consent and search consumer; no aircraft truth source."""
import unittest
from host import Host
from test_radar_resource_tasking import callbacks, physical_frame


class RadarDonorContract(unittest.TestCase):
    def setup_chain(self, known=True):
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
        donor = h.lua.table_from(dict(source=84, n=10000, u=5000, e=0, vn=20, vu=0, ve=0,
            epoch=1, observation_known=known, time=10, received=10, reporter=4, link=1))
        return h, link, consumer, computer, pose, donor

    def offer(self, h, link, donor, now=10, generation=1, powered=True):
        h.state.time = now
        physical_frame(h, 1+now-10, generation)
        h.seed(dict(F22_RADAR_DONOR_READY=1, F22_RADAR_DONOR_TIME=now))
        link.update(link, now, donor, powered)

    def request(self, h, link, donor):
        self.offer(h, link, donor)
        self.assertTrue(link.command(link))
        link.update(link, 10, donor, True)
        self.assertEqual(h.get('F22_DONOR_CUE_VALID'), 1)

    def test_consent_to_search_and_feedback_never_create_owned_tracks(self):
        h, link, consumer, computer, pose, donor = self.setup_chain()
        self.offer(h, link, donor)
        base = computer.search_plan(computer, h.lua.table())
        self.assertEqual(h.get('F22_DONOR_HANDOFF_AVAILABLE'), 1)
        self.assertEqual(h.get('F22_DONOR_CUE_VALID'), 0)
        self.assertIsNone(consumer.apply(consumer, 10, pose, base, True, computer).rf_cued)
        self.request(h, link, donor)
        plan = consumer.apply(consumer, 10, pose, base, True, computer)
        self.assertTrue(plan.rf_cued)
        self.assertEqual(plan.cue_request, 2*h.get('F22_DONOR_CUE_REQUEST'))
        self.assertEqual(h.get('F22_RADAR_DONOR_STATUS'), 1)
        self.assertEqual(len(list(computer.tracks.items())), 0)
        self.assertIsNone(computer.selected)
        self.assertFalse(computer.supportable(computer, None))
        self.assertIsNone(h.get('F22_AESA_DWELLS'))
        h.seed({'F22_AESA_CUE_REQUEST': plan.cue_request, 'F22_AESA_CUE_TIME': 10})
        consumer.apply(consumer, 10, pose, base, True, computer)
        self.assertEqual(h.get('F22_RADAR_DONOR_STATUS'), 2)
        self.assertEqual(len(list(computer.tracks.items())), 0)

    def test_intent_lease_preserves_original_observation_and_requires_new_press(self):
        h, link, consumer, computer, pose, donor = self.setup_chain()
        self.request(h, link, donor)
        request = h.get('F22_DONOR_CUE_REQUEST')
        self.offer(h, link, donor, 12)
        self.assertEqual(h.get('F22_DONOR_CUE_VALID'), 1)
        self.assertEqual(h.get('F22_DONOR_CUE_OBS_TIME'), 10)
        self.assertEqual(h.get('F22_DONOR_CUE_RECEIVE_TIME'), 10)
        self.offer(h, link, donor, 14.000001)
        self.assertEqual(h.get('F22_DONOR_CUE_VALID'), 0)
        self.offer(h, link, donor, 14.01)
        self.assertEqual(h.get('F22_DONOR_CUE_VALID'), 0)
        self.assertTrue(link.command(link))
        link.update(link, 14.01, donor, True)
        self.assertGreater(h.get('F22_DONOR_CUE_REQUEST'), request)
        self.assertEqual(h.get('F22_DONOR_CUE_OBS_TIME'), 10)

    def test_power_generation_and_role_loss_cancel_without_replay(self):
        for event in ('power', 'generation', 'receiver_epoch', 'role'):
            h, link, consumer, computer, pose, donor = self.setup_chain()
            self.request(h, link, donor)
            base = computer.search_plan(computer, h.lua.table())
            consumer.apply(consumer, 10, pose, base, True, computer)
            if event == 'power':
                self.offer(h, link, donor, 10.1, powered=False)
                self.offer(h, link, donor, 10.2)
                self.assertEqual(h.get('F22_DONOR_CUE_VALID'), 0)
            elif event == 'generation':
                self.offer(h, link, donor, 10.1, generation=2)
                self.assertEqual(h.get('F22_DONOR_CUE_VALID'), 0)
            elif event == 'receiver_epoch':
                h.seed({'F22_DL_RX_EPOCH': 2})
                self.offer(h, link, donor, 10.1)
                self.assertEqual(h.get('F22_DONOR_CUE_VALID'), 0)
            else:
                consumer.apply(consumer, 10.1, pose, base, False, computer)
                result = consumer.apply(consumer, 10.1, pose, base, True, computer)
                self.assertIsNone(result.rf_cued)

    def test_unknown_original_time_stays_unknown_and_is_not_extrapolated(self):
        h, link, consumer, computer, pose, donor = self.setup_chain(known=False)
        donor.time = None
        self.request(h, link, donor)
        self.offer(h, link, donor, 12)
        self.assertEqual(h.get('F22_DONOR_CUE_OBSERVATION_KNOWN'), 0)
        self.assertEqual(h.get('F22_DONOR_CUE_OBS_TIME'), -100)
        base = computer.search_plan(computer, h.lua.table())
        plan = consumer.apply(consumer, 12, pose, base, True, computer)
        self.assertTrue(plan.rf_cued)
        self.assertAlmostEqual(plan.cue_range, 15000)

    def test_stale_future_wrong_type_torn_and_current_recovery(self):
        for field, bad in [('TIME', 9), ('TIME', 11), ('N', 'bad'),
                           ('VN', float('nan')), ('SEQUENCE', 3), ('EPOCH', 2)]:
            h, link, consumer, computer, pose, donor = self.setup_chain()
            self.request(h, link, donor)
            base = computer.search_plan(computer, h.lua.table())
            h.seed({'F22_DONOR_CUE_'+field: bad})
            self.assertIsNone(consumer.apply(consumer, 10, pose, base, True, computer).rf_cued)
            link.update(link, 10, donor, True)
            self.assertTrue(consumer.apply(consumer, 10, pose, base, True, computer).rf_cued)
        h, link, consumer, computer, pose, donor = self.setup_chain()
        base = computer.search_plan(computer, h.lua.table())
        h.execute('local original=sample; function changed(k) local value=original(k); '
            'if k=="F22_DONOR_CUE_N" then get_param_handle("F22_DONOR_CUE_SEQUENCE"):set(999) end; '
            'return value end')
        # Construct before consent so the result cannot be explained by its
        # deliberate block against an already outstanding request.
        changed = h.load('Systems/Radar_Donor_Cue.lua').new(h.env.changed, h.env.publish)
        self.request(h, link, donor)
        self.assertIsNone(changed.apply(changed, 10, pose, base, True, computer).rf_cued)

    def test_new_receipt_cannot_renew_old_original_sample(self):
        h, link, consumer, computer, pose, donor = self.setup_chain()
        self.request(h, link, donor)
        donor.received = 24
        self.offer(h, link, donor, 24)
        self.assertEqual(h.get('F22_DONOR_HANDOFF_AVAILABLE'), 0)
        self.assertFalse(link.command(link))
        donor.time = 24
        self.offer(h, link, donor, 24)
        self.assertTrue(link.command(link))
        link.update(link, 24, donor, True)
        self.assertEqual(h.get('F22_DONOR_CUE_VALID'), 1)
        self.assertEqual(h.get('F22_DONOR_CUE_OBS_TIME'), 24)

    def test_full_uint32_source_token_reaches_search_without_local_authority(self):
        h, link, consumer, computer, pose, donor = self.setup_chain()
        donor.source = 3000000000
        self.request(h, link, donor)
        base = computer.search_plan(computer, h.lua.table())
        result = consumer.apply(consumer, 10, pose, base, True, computer)
        self.assertTrue(result.rf_cued)
        self.assertEqual(h.get('F22_RADAR_DONOR_SOURCE'), 3000000000)
        self.assertEqual(len(list(computer.tracks.items())), 0)

    def test_missing_clock_and_source_changes_retire_consent(self):
        h, link, consumer, computer, pose, donor = self.setup_chain()
        self.request(h, link, donor)
        h.env.get_model_time = None
        self.assertFalse(link.command(link))
        self.assertEqual(h.get('F22_DONOR_CUE_VALID'), 0)
        h.env.get_model_time = h.lua.eval('function() return 10 end')
        self.offer(h, link, donor, 10.1)
        self.assertEqual(h.get('F22_DONOR_CUE_VALID'), 0)
        donor.source = 88
        self.offer(h, link, donor, 10.2)
        self.assertEqual(h.get('F22_DONOR_CUE_VALID'), 0)


if __name__ == '__main__':
    unittest.main()
