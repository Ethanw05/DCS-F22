"""Native common-terminal rows must survive the actual Lua/fusion consumers."""
import unittest
from test_datalink_admission import receiver


class CommonProtocol(unittest.TestCase):
    def test_native_wingman_ppli_does_not_invalidate_surveillance_snapshot(self):
        h = receiver()
        h.seed({'F22_DL_RX_COUNT': 2, 'F22_DL_RX_01_FLIGHT': 1})
        row = dict(SOURCE=300, REPORTER=4294967294, LINK=2, TIME=100,
                   OBSERVATION_KNOWN=0, OBSERVATION_TIME=0, RECEIVE_TIME=100,
                   N=20000, U=3000, E=0, VN=100, VU=0, VE=0,
                   AFFILIATION=-1, PPLI=0, FLIGHT=0)
        h.seed({'F22_DL_RX_02_' + key: value for key, value in row.items()})
        h.execute("""
            batch=reader:update(100,true)
            tracks=dofile(LockOn_Options.script_path..'Systems/Tactical_Tracks.lua').new()
            tracks:update(100,{datalink=batch},true)
        """)
        self.assertEqual(len(h.env.batch.contacts), 2)
        self.assertEqual(len(h.env.tracks.contacts), 2)
        contacts = {row.datalink.source: row for _, row in h.env.tracks.contacts.items()}
        self.assertEqual(contacts[4294967294].affiliation, 3)
        self.assertTrue(contacts[4294967294].datalink.ppli)
        self.assertFalse(contacts[4294967294].datalink.observation_known)
        self.assertEqual(contacts[300].affiliation, -1)

    def test_new_surveillance_does_not_extend_old_ppli_identity(self):
        h = receiver()
        h.seed({'F22_DL_RX_TIME': 20, 'F22_DL_RX_COUNT': 2,
                'F22_DL_RX_01_TIME': 10, 'F22_DL_RX_01_RECEIVE_TIME': 10,
                'F22_DL_RX_01_FLIGHT': 1, 'F22_DL_RX_01_VN': 0})
        row = dict(SOURCE=4294967294, REPORTER=300, LINK=2, TIME=20,
                   OBSERVATION_KNOWN=0, OBSERVATION_TIME=0, RECEIVE_TIME=20,
                   N=10000, U=3000, E=0, VN=0, VU=0, VE=0,
                   AFFILIATION=-1, PPLI=0, FLIGHT=0)
        h.seed({'F22_DL_RX_02_' + key: value for key, value in row.items()})
        h.execute("""
            tracks=dofile(LockOn_Options.script_path..'Systems/Tactical_Tracks.lua').new()
            tracks:update(20,{datalink=reader:update(20,true)},true)
        """)
        self.assertEqual(len(h.env.tracks.contacts), 1)
        self.assertEqual(h.env.tracks.contacts[1].affiliation, 3)
        self.assertEqual(h.env.tracks.contacts[1].datalink.time, 20)
        row['TIME'], row['RECEIVE_TIME'] = 35, 35
        h.seed({'F22_DL_RX_01_' + key: value for key, value in row.items()})
        h.seed({'F22_DL_RX_TIME': 36.01, 'F22_DL_RX_COUNT': 1, 'F22_DL_RX_SEQUENCE': 3})
        h.execute('tracks:update(36.01,{datalink=reader:update(36.01,true)},true)')
        self.assertEqual(len(h.env.tracks.contacts), 1)
        self.assertEqual(h.env.tracks.contacts[1].affiliation, -1)
        self.assertFalse(h.env.tracks.contacts[1].flight)

    def test_retired_custom_link_rows_do_not_reenter_common_protocol(self):
        h = receiver()
        h.seed({'F22_DL_RX_01_LINK': 1, 'F22_DL_RX_01_FLIGHT': 1})
        batch = h.execute('return reader:update(100,true)')
        self.assertEqual(len(batch.contacts), 0)

    def test_flight_membership_requires_own_friendly_ppli(self):
        for changes in ({'PPLI': 0}, {'AFFILIATION': -1}, {'REPORTER': 123}):
            h = receiver()
            h.seed({'F22_DL_RX_01_FLIGHT': 1})
            h.seed({'F22_DL_RX_01_' + key: value for key, value in changes.items()})
            batch = h.execute('return reader:update(100,true)')
            self.assertEqual(len(batch.contacts), 0, changes)


if __name__ == '__main__':
    unittest.main()
