"""Actual OTHR/option click transport reaches the existing IFF page and owners."""
import unittest

from test_ufc_numeric_submission import EntryCockpit


class IffUfc(unittest.TestCase):
    def open_iff(self):
        cockpit = EntryCockpit()
        cockpit.click('ICP_OTHR_PNT')
        self.assertEqual(cockpit.h.get('F22_UFC_ROW_5'), 'IFF')
        cockpit.click('ICP_OP5_PNT')
        self.assertEqual(cockpit.h.get('F22_UFC_PAGE'), 'IFF')
        self.assertEqual(cockpit.trace, [])
        return cockpit

    def test_physical_other_menu_preserves_existing_rows_and_opens_iff(self):
        c = self.open_iff()
        self.assertEqual(c.h.get('F22_UFC_ROW_1'), 'AUTO OFF')
        self.assertEqual(c.h.get('F22_UFC_ROW_2'), 'SCAN IFF')
        self.assertEqual(c.h.get('F22_UFC_ROW_3'), 'LOS IFF')
        c.click('ICP_OTHR_PNT')
        self.assertEqual(c.h.get('F22_UFC_ROW_1'), 'AUDIO')
        self.assertEqual(c.h.get('F22_UFC_ROW_2'), 'KNEEBOARD')
        self.assertEqual(c.h.get('F22_UFC_ROW_4'), 'COCKPIT PREFS')
        c.h.seed({'WoW': 1})
        c.update()
        self.assertEqual(c.h.get('F22_UFC_ROW_3'), 'GROUND SERVICES')
        self.assertEqual(c.h.get('F22_UFC_ROW_5'), 'IFF')

    def test_existing_iff_options_dispatch_once_to_their_existing_owners(self):
        c = self.open_iff()
        for option, owner, command, edges in (
            (1, 'RADAR_COMPUTER', 10631, (1,)),
            (2, 'RADAR_COMPUTER', 10619, (1,)),
            (3, 'RADAR_COMPUTER', 10625, (1,)),
            (4, 'RWR_SYSTEM', 11130, (1, 0)),
        ):
            with self.subTest(option=option):
                c.trace.clear()
                c.click(f'ICP_OP{option}_PNT')
                expected = [('dispatch', c.h.env.devices[owner], command, value) for value in edges]
                self.assertEqual(c.trace, expected)
        c.trace.clear()
        c.click('ICP_OP5_PNT')
        self.assertEqual(c.trace, [])  # Status row does not fabricate an acknowledgement.
        self.assertEqual(c.h.get('F22_UFC_ROW_5'), 'XPDR OFF')
        c.h.seed({'F22_RADAR_IFF_AUTO': 1, 'F22_IFF_RESPONDER_REQUESTED': 1,
                  'F22_IFF_RESPONDER_READY': 0, 'F22_IFF_RESPONDER_HOST_READY': 0})
        c.update()
        self.assertEqual(c.h.get('F22_UFC_ROW_1'), 'AUTO ON')
        self.assertEqual(c.h.get('F22_UFC_ROW_5'), 'XPDR UNAV')

    def test_power_loss_prevents_menu_selection_and_iff_requests(self):
        c = self.open_iff()
        c.h.seed({'MAIN_POWER': 0})
        c.update()
        c.click('ICP_OTHR_PNT')
        c.click('ICP_OP5_PNT')
        c.click('ICP_OP2_PNT')
        self.assertEqual(c.h.get('F22_UFC_PAGE'), '')
        self.assertEqual(c.trace, [])


if __name__ == '__main__':
    unittest.main()
