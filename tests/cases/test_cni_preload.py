"""Mission startup tuning reaches COM/nav owners without fabricating reception."""
import math
import unittest
from host import Host
from navigation_ports import avionics_sensors, seed_physical

SUNBEAM = {
    'F22_COM1_KHZ': 127500, 'F22_COM2_KHZ': 251500, 'F22_COM3_KHZ': 251000,
    'F22_TCN_CHANNEL': 10, 'F22_TCN_BAND': 1, 'F22_TCN_MODE': 2,
}


def host(properties):
    h = Host()
    h.env.get_aircraft_property = h.lua.eval('function(values) return function(name) return values[name] end end')(
        h.lua.table_from(properties))
    h.seed({'MAIN_POWER': 1})
    return h


class CniPreload(unittest.TestCase):
    def test_ils_mission_tuning_and_invalid_channel_rejection(self):
        for value in [0, 109000, 109125, 112100, math.nan, '109100']:
            self.assertEqual(host({'F22_ILS_KHZ': value}).load('Systems/CNI_Preload.lua').ils(110300), 110300)
        h = host({'F22_ILS_KHZ': 109100})
        h.seed({'F22_ILS_LOC_VALID': 0, 'F22_ILS_GS_VALID': 0})
        avionics_sensors(h)
        seed_physical(h, clock=0)
        h.load('Systems/Flight_Guidance.lua')
        h.env.post_initialize()
        self.assertEqual(h.get('F22_ILS_FREQ_KHZ'), 109100)
        self.assertEqual(h.get('F22_ILS_LOC_VALID'), 0)
        self.assertEqual(h.get('F22_ILS_GS_VALID'), 0)

    def test_starting_frequencies_and_preset_one_reach_native_requests(self):
        h = host(SUNBEAM)
        h.load('Systems/COM_Controller.lua')
        h.env.post_initialize()
        h.update()
        for i, hz in enumerate([127500000, 251500000, 251000000], 1):
            self.assertEqual(h.get(f'F22_COM{i}_REQUEST_HZ'), hz)
            self.assertEqual(h.get(f'F22_COM{i}_UI_VALID'), 0)
        h.env.SetCommand(11460, 2)
        h.env.SetCommand(11461, 260000)
        h.update()
        h.update()
        self.assertEqual(h.get('F22_COM2_REQUEST_HZ'), 260000000)
        h.env.SetCommand(11462, 1)
        h.update()
        self.assertEqual(h.get('F22_COM2_REQUEST_HZ'), 251500000)

    def test_tacan_starts_on_mission_selection_and_accepts_manual_changes(self):
        h = host(SUNBEAM)
        avionics_sensors(h)
        seed_physical(h, clock=0)
        h.seed({'F22_TCN_BRG_VALID': 0, 'F22_TCN_RANGE_VALID': 0})
        h.load('Systems/Flight_Guidance.lua')
        h.env.post_initialize()
        self.assertEqual(h.get('F22_TCN_CHANNEL'), 10)
        self.assertEqual(h.get('F22_TCN_BAND'), 1)
        self.assertEqual(h.get('F22_TCN_MODE'), 2)
        h.env.SetCommand(10933, 1)
        h.env.SetCommand(10935, 1)
        h.update()
        self.assertEqual(h.get('F22_TCN_CHANNEL'), 11)
        self.assertEqual(h.get('F22_TCN_BAND'), 0)
        self.assertEqual(h.get('F22_TCN_BRG_VALID'), 0)
        self.assertEqual(h.get('F22_TCN_RANGE_VALID'), 0)

    def test_absent_or_failed_property_api_preserves_defaults(self):
        h = Host()
        preload = h.load('Systems/CNI_Preload.lua')
        self.assertEqual(preload.radio(1, 305000000), 305000000)
        self.assertEqual(preload.tacan(), (1, 0, 2))
        h.execute('get_aircraft_property=function() error("unavailable") end')
        self.assertEqual(preload.radio(2, 127500000), 127500000)
        self.assertEqual(preload.tacan(), (1, 0, 2))

    def test_invalid_frequencies_do_not_create_invalid_native_requests(self):
        for value in [0, -1, math.nan, math.inf, '251500', 200000, 251501, 400000]:
            h = host({'F22_COM2_KHZ': value})
            preload = h.load('Systems/CNI_Preload.lua')
            self.assertEqual(preload.radio(2, 127500000), 127500000)

    def test_partial_tacan_selection_is_rejected_as_a_whole(self):
        for values in [
            {'F22_TCN_CHANNEL': 10},
            dict(SUNBEAM, F22_TCN_CHANNEL=127),
            dict(SUNBEAM, F22_TCN_BAND=2),
            dict(SUNBEAM, F22_TCN_MODE=5),
        ]:
            self.assertEqual(host(values).load('Systems/CNI_Preload.lua').tacan(), (1, 0, 2))
