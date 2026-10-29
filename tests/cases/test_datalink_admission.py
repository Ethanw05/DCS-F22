"""Actual datalink consumer: uint32 participants, coherent header and source clocks."""
import unittest
from host import Host


def receiver():
    h = Host()
    h.execute('''
        local D=dofile(LockOn_Options.script_path..'Systems/Datalink_Tracks.lua')
        local sensors={getSelfCoordinates=function()return 0,3000,0 end,
            getHeading=function()return 0 end,getPitch=function()return 0 end,
            getRoll=function()return 0 end}
        function read(k)return get_param_handle(k):get()end
        reader=D.new(read,sensors)
    ''')
    h.seed({'F22_DL_RX_SCHEMA': 2, 'F22_DL_RX_OWN': 4294967295,
            'F22_DL_RX_EPOCH': 1, 'F22_DL_RX_SEQUENCE': 2,
            'F22_DL_RX_TIME': 100, 'F22_DL_RX_COUNT': 1})
    row = dict(SOURCE=4294967294, REPORTER=4294967294, LINK=2, TIME=100,
               OBSERVATION_KNOWN=0, OBSERVATION_TIME=0, RECEIVE_TIME=100,
               N=10000, U=3000, E=0, VN=100, VU=0, VE=0,
               AFFILIATION=1, PPLI=1, FLIGHT=0)
    h.seed({'F22_DL_RX_01_' + k: v for k, v in row.items()})
    return h


class DatalinkAdmission(unittest.TestCase):
    def test_display_withdraws_when_native_owner_stops(self):
        h = receiver()
        h.execute("status=dofile(LockOn_Options.script_path..'Systems/Datalink_Status.lua')")
        h.seed({'F22_DATALINK_ENABLE': 1, 'F22_DATALINK_NATIVE_READY': 1,
                'F22_LINK16_TX_ENABLED': 1})
        self.assertEqual(h.execute('return status.read(read,100,true)'), 3)
        self.assertEqual(h.execute('return status.read(read,100.51,true)'), 1)
        self.assertEqual(h.execute('return status.read(read,99,true)'), 1)
        self.assertEqual(h.execute('return status.read(read,math.huge,true)'), 1)
        self.assertEqual(h.execute('return status.read(read,100,false)'), 0)
        h.seed({'F22_LINK16_TX_ENABLED': 0})
        self.assertEqual(h.execute('return status.read(read,100,true)'), 2)
        h.seed({'F22_DATALINK_ENABLE': 0})
        self.assertEqual(h.execute('return status.read(read,100,true)'), 0)

    def test_uint32_ppli_reaches_tactical_picture(self):
        h = receiver()
        batch = h.execute('return reader:update(100,true)')
        self.assertEqual(len(batch.contacts), 1)
        self.assertEqual(batch.contacts[1].source, 4294967294)
        self.assertTrue(batch.contacts[1].ppli)
        self.assertFalse(batch.contacts[1].observation_known)

    def test_unknown_schema_and_malformed_header_do_not_create_tracks(self):
        for name, value in [('SCHEMA', 3), ('SEQUENCE', 2.5), ('EPOCH', -1),
                            ('EPOCH', 1.5), ('OWN', 4294967296), ('COUNT', 65)]:
            h = receiver()
            h.seed({'F22_DL_RX_' + name: value})
            batch = h.execute('return reader:update(100,true)')
            self.assertEqual(len(batch.contacts), 0, name)

    def test_invalid_observation_clock_is_not_coerced_into_unknown(self):
        for name, value in [('OBSERVATION_KNOWN', 2), ('RECEIVE_TIME', -1),
                            ('TIME', -1), ('RECEIVE_TIME', 99), ('SOURCE', 4294967296)]:
            h = receiver()
            h.seed({'F22_DL_RX_01_' + name: value})
            batch = h.execute('return reader:update(100,true)')
            self.assertEqual(len(batch.contacts), 0, name)

    def test_mid_payload_header_mutation_rejects_whole_snapshot(self):
        for suffix in ['SCHEMA', 'OWN', 'TIME', 'COUNT', 'EPOCH', 'SEQUENCE']:
            h = receiver()
            h.env.changed_field = 'F22_DL_RX_' + suffix
            h.execute('''
                local D=dofile(LockOn_Options.script_path..'Systems/Datalink_Tracks.lua')
                local sensors={getSelfCoordinates=function()return 0,3000,0 end,
                    getHeading=function()return 0 end,getPitch=function()return 0 end,
                    getRoll=function()return 0 end}
                reader=D.new(function(k)
                    local value=get_param_handle(k):get()
                    if k=='F22_DL_RX_01_E' then
                        local field=get_param_handle(changed_field)
                        field:set(field:get()+1)
                    end
                    return value
                end,sensors)
            ''')
            batch = h.execute('return reader:update(100,true)')
            self.assertEqual(len(batch.contacts), 0, suffix)


if __name__ == '__main__':
    unittest.main()
