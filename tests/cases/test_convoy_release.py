"""Replay the retest's encoded button, 5 Hz GMT refresh and closed-bay wait.

The log proves inputs/LAR eligibility, not native cache or bay state. Those
unlogged ports are supplied explicitly to isolate consent cancellation.
"""
import unittest
from test_sdb_integration import SdbCockpit
from test_radar_target_handoff import radar_packet


class ConvoyRelease(SdbCockpit):
    def __init__(self):
        super().__init__()
        h = self.h
        h.execute('payload[4].weapon.level4=547;payload[6].weapon.level4=547')
        for _ in range(20):
            h.tick()
        h.state.time = 192.8
        h.sensor('getSelfCoordinates', (-319282.981, 868.466, 629278.701))
        h.sensor('getPitch', -.1155); h.sensor('getRoll', -.0929)
        self.sequence, self.request, self.epoch = 234, 16, 7
        self.live, self.cache = True, True
        self.sample()
        self.tick()
        h.env.weapon_command = self.weapon_command
        h.execute('function dispatch_action(device,command,value) '
                  'if device==4 then weapon_command(command,value) end end')
        h.load('Systems/Combat_System.lua'); h.env.post_initialize()
        self.hot_command = h.env.SetCommand
        h.env.update, h.env.SetCommand = self.weapon_update, self.weapon_command

    def sample(self):
        h = self.h
        radar_packet(h, now=h.state.time, sample=h.state.time, kind=2,
                     logical=self.sequence, epoch=self.epoch, valid=int(self.live))
        # Same convoy geometry scale as the retest, original request16 retained.
        h.seed(dict(F22_AG_DESIGNATION_REQUEST=self.request,
                    F22_AG_DESIGNATION_NORTH=-323187.32+(self.sequence-234)*1.4,
                    F22_AG_DESIGNATION_ALTITUDE=5.04, F22_AG_DESIGNATION_EAST=628628.36))
        self.mark_update()

    def press(self, down=True):
        self.hot_command(10718, 16.375 if down else 16.25)

    def tick(self, cache=None):
        super().tick(self.cache if cache is None else cache)

    def run_hold(self, steps=33, change=None):
        max_door = 0
        for index in range(1, steps+1):
            if index % 10 == 0:
                self.sequence += 1
                if change:
                    change(self, index)
                self.sample()
            # Match the prior committed delivery; never fake a cache for a future tuple.
            self.tick()
            max_door = max(max_door, self.h.env.draw[600] or 0)
        return max_door


class ConvoyReleaseRetest(unittest.TestCase):
    def test_recorded_encoded_hold_survives_updates_until_bay_opens(self):
        c = ConvoyRelease(); h = c.h
        c.press()
        maximum = c.run_hold()
        self.assertGreaterEqual(maximum, .98)
        self.assertEqual(h.env.launches, 1)
        self.assertEqual(h.env.launched_station, 4)

    def test_same_association_updates_delivery_geometry_and_original_observation(self):
        c = ConvoyRelease(); c.cache = False; c.press()
        c.run_hold(25)
        h = c.h
        self.assertEqual(h.get('F22_AG_RELEASE_CONSENT'), 1)
        self.assertEqual(h.get('F22_AG_DELIVERY_TARGET_SOURCE_REQUEST'), 16)
        self.assertEqual(h.get('F22_AG_DELIVERY_TARGET_OBSERVATION_SEQUENCE'), c.sequence)
        self.assertEqual(h.get('F22_AG_DELIVERY_TARGET_N'), h.get('F22_AG_DESIGNATION_NORTH'))
        self.assertEqual(h.get('F22_AG_DELIVERY_TARGET_OBSERVATION_TIME'), h.get('F22_AG_DESIGNATION_TIME'))
        self.assertEqual(h.env.launches, 0)

    def test_changed_request_epoch_or_source_loss_cancels_without_replay(self):
        for field,value in (('request',17), ('epoch',8), ('live',False)):
            c = ConvoyRelease(); c.press()
            c.run_hold(20, lambda owner,index: setattr(owner,field,value))
            self.assertEqual(c.h.env.launches, 0, field)
            self.assertEqual(c.h.get('F22_AG_RELEASE_CONSENT'), 0, field)
            c.request, c.epoch, c.live = 16, 7, True
            c.sample(); c.run_hold(30)
            self.assertEqual(c.h.env.launches, 0, field)
            c.press(False); c.press(); c.run_hold(30)
            self.assertEqual(c.h.env.launches, 1, field)

    def test_missing_native_cache_still_prevents_release_with_open_bay(self):
        c = ConvoyRelease(); c.cache = False; c.press()
        self.assertGreaterEqual(c.run_hold(30), .98)
        self.assertEqual(c.h.env.launches, 0)
        c.cache = True; c.run_hold(8)
        self.assertEqual(c.h.env.launches, 1)

    def test_legacy_saved_release_uses_the_same_program_owner(self):
        for value in (1, None):
            c = ConvoyRelease()
            c.weapon_command(10026, value)
            c.run_hold()
            self.assertEqual(c.h.env.launches, 1, value)
            c.weapon_command(10026, 0)
            self.assertEqual(c.h.get('F22_AG_RELEASE_CONSENT'), 0)

    def test_hold_reason_reaches_existing_stores_text_and_bounded_diagnostics(self):
        c = ConvoyRelease(); c.cache = False; h = c.h; rows = []
        h.env.log = h.lua.table_from(dict(INFO=1, write=lambda name,level,message: rows.append((name,message))))
        c.press(); c.run_hold(45)
        self.assertEqual(h.get('F22_SMS_STATUS_TEXT'), 'WAIT GUIDANCE')
        self.assertEqual(h.get('F22_AG_RELEASE_INHIBIT_REASON'), 14)
        inputs = [row for row in rows if row[0] == 'F22_RELEASE_INPUT']
        gates = [row for row in rows if row[0] == 'F22_AG_RELEASE_GATE']
        self.assertEqual(len(inputs), 1)
        self.assertIn('command=10803 value=1 held=1 consumed=0', inputs[0][1])
        self.assertLessEqual(len(gates), 4)  # Four samples/s, not a physics-callback log flood.
        self.assertIn('label=WAIT GUIDANCE', gates[-1][1])
        c.press(False); h.command(10007, 1); c.press(); c.tick()
        self.assertEqual(h.get('F22_SMS_STATUS_TEXT'), 'MASTER SAFE')
        self.assertEqual(h.env.launches, 0)

    def test_success_ack_records_native_event_and_actual_inventory_decrease(self):
        c = ConvoyRelease(); h = c.h; rows = []
        h.env.log = h.lua.table_from(dict(INFO=1, write=lambda name,level,message: rows.append((name,message))))
        c.press(); c.run_hold(25)
        self.assertEqual(h.env.launches, 1)
        h.execute('payload[4].count=3')
        h.shot(station=4, kind=547)
        c.tick()
        acknowledgements = [text for name,text in rows if name == 'F22_AG_RELEASE_ACK']
        self.assertEqual(len(acknowledgements), 1)
        self.assertIn('accepted=true', acknowledgements[0])
        self.assertIn('native_id=71', acknowledgements[0])
        self.assertIn('count_before=4 count_now=3', acknowledgements[0])


if __name__ == '__main__':
    unittest.main()
