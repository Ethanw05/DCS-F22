"""Native IFF envelope: actual Lua owner, independent packet and parameter ports."""
import math
import unittest
from host import Host


def native_frame(h, now=10, epoch=7, request=0, active=False, source=None, raw=1):
    h.state.time = now
    h.seed(dict(EFM_POWER_OWNER=1, EFM_PHYSICAL_VALID=1, EFM_PHYSICAL_GENERATION=3,
        EFM_PHYSICAL_STAMP=20, F22_AP_CLOCK=20, EFM_PHYSICAL_CLOCK_KIND=1,
        EFM_PHYSICAL_WORLD_STAMP=now, EFM_PHYSICAL_WORLD_CLOCK_KIND=2,
        F22_ELECTRICAL_VALID=1, MAIN_POWER=1, EFM_MISSION_POWER_AVAILABLE=1))
    values = dict(SEQUENCE=2, SCHEMA=2, EPOCH=epoch, TIME=now, AVAILABLE=1,
        ACTIVE=int(active), REASON=0, REQUEST=request, RADAR_GENERATION=1,
        COUNT=int(source is not None), RESPONDER_APPLIED=1, API_REASON=0, PHYSICAL_GENERATION=3)
    h.seed({'F22_IFF_NATIVE_'+k:v for k,v in values.items()})
    if source is not None:
        row = dict(TRACK=source, REQUEST=request, RADAR_GENERATION=1, RECEIVED_TIME=now,
            RAW_STATUS=raw, IDENTITY=1 if raw==1 else -1, IDENTITY_TIME_KNOWN=0, IDENTITY_TIME=-100)
        h.seed({'F22_IFF_NATIVE_01_'+k:v for k,v in row.items()})


class IFFProvider(unittest.TestCase):
    def setUp(self):
        self.h = Host()
        self.p = self.h.load('Systems/IFF_Provider.lua').new()

    def request(self, kind='auto', **extra):
        values = dict(kind=kind, powered=True, time=10, az=0, el=0)
        values.update(extra)
        return self.p.request(self.p, self.h.lua.table_from(values))

    def test_unavailable_cannot_authenticate_synthetic_reply(self):
        self.h.seed(dict(F22_IFF_REPLY_SEQUENCE=99,F22_IFF_RESPONDER_READY=1,F22_RADAR_STT_IFF=1))
        value = self.p.sample(self.p,10)
        self.assertEqual(value.schema,2)
        self.assertFalse(value.provider_ready)
        self.assertFalse(value.available)
        self.assertFalse(self.request()[0])

    def test_control_is_pending_until_matching_native_result(self):
        native_frame(self.h)
        accepted,reason,request,epoch = self.request()
        self.assertTrue(accepted)
        self.assertEqual((reason,epoch),('PENDING',7))
        self.assertEqual(self.h.get('F22_IFF_CONTROL_REQUEST'),request)
        self.assertEqual(self.h.get('F22_IFF_CONTROL_SEQUENCE')%2,0)
        self.assertFalse(self.p.sample(self.p,10).active)
        native_frame(self.h,request=request,active=True,source=4294967295)
        value = self.p.sample(self.p,10)
        self.assertTrue(value.active)
        self.assertTrue(value.rows[1].friendly)
        self.assertFalse(value.rows[1].identity_known)
        self.assertIsNone(value.rows[1].identity_time)

    def test_invalid_envelopes_never_admit_rows(self):
        for key,bad in [('SEQUENCE',3),('SCHEMA',1),('EPOCH',0),('COUNT',65),
                        ('TIME',9.49),('PHYSICAL_GENERATION',4),('ACTIVE',2)]:
            native_frame(self.h,request=1,active=True,source=42)
            self.h.seed({'F22_IFF_NATIVE_'+key:bad})
            self.assertFalse(self.p.sample(self.p,10).available,(key,bad))
        for key,bad in [('TRACK',4294967296),('TRACK',0),('REQUEST',2),('RADAR_GENERATION',2),
                        ('RECEIVED_TIME',8.49),('RAW_STATUS',4),('IDENTITY_TIME_KNOWN',1),
                        ('IDENTITY_TIME',10),('IDENTITY',0)]:
            native_frame(self.h,request=1,active=True,source=42)
            self.h.seed({'F22_IFF_NATIVE_01_'+key:bad})
            self.assertFalse(self.p.sample(self.p,10).available,(key,bad))

    def test_no_reply_never_becomes_hostile(self):
        for raw in [0,2,3]:
            native_frame(self.h,request=1,active=True,source=42,raw=raw)
            value=self.p.sample(self.p,10)
            self.assertTrue(value.available)
            self.assertFalse(value.rows[1].friendly)
            self.assertIsNone(value.rows[1].hostile)

    def test_physical_world_clock_independent_and_current(self):
        native_frame(self.h,request=1,active=True,source=42)
        self.assertTrue(self.p.sample(self.p,10).available) # Spawn clock is 20, World is 10.
        for key,bad in [('EFM_PHYSICAL_WORLD_STAMP',9.74),('EFM_PHYSICAL_WORLD_CLOCK_KIND',1),
                        ('EFM_PHYSICAL_STAMP',19.74),('EFM_PHYSICAL_VALID',0),('MAIN_POWER',0)]:
            native_frame(self.h,request=1,active=True,source=42)
            self.h.seed({key:bad})
            self.assertFalse(self.p.sample(self.p,10).available,key)

    def test_manual_expiry_and_epoch_cancel_without_renewing_start(self):
        native_frame(self.h)
        self.assertTrue(self.request('interrogate_los')[0])
        native_frame(self.h,now=17.9)
        self.p.heartbeat(self.p,17.9,True)
        self.assertEqual(self.h.get('F22_IFF_CONTROL_STARTED'),10)
        self.assertEqual(self.h.get('F22_IFF_CONTROL_EXPIRES'),18)
        self.assertEqual(self.h.get('F22_IFF_CONTROL_MODE'),3)
        self.p.heartbeat(self.p,18.01,True)
        self.assertEqual(self.h.get('F22_IFF_CONTROL_MODE'),0)
        native_frame(self.h)
        self.request()
        native_frame(self.h,epoch=8)
        self.p.heartbeat(self.p,10,True)
        self.assertEqual(self.h.get('F22_IFF_CONTROL_MODE'),0)

    def test_bad_request_does_not_publish_active_control(self):
        native_frame(self.h)
        for values in [dict(kind='fake'),dict(powered=False),dict(time=-1),dict(az=math.inf),
                       dict(el=math.nan),dict(az=4),dict(el=2)]:
            self.assertFalse(self.request(**values)[0])

    def test_responder_requires_native_ack_and_never_fabricates_reply_event(self):
        self.h.execute("responder=dofile(LockOn_Options.script_path..'Systems/Identification_State.lua').responder("
            "function(k)return get_param_handle(k):get()end,function(k,v)get_param_handle(k):set(v)end)")
        r=self.h.env.responder
        r.update(r,10)
        self.assertEqual(self.h.get('F22_IFF_RESPONDER_READY'),0)
        self.assertEqual(self.h.get('F22_IFF_RESPONDER_REQUESTED'),1)
        native_frame(self.h)
        r.update(r,10)
        self.assertEqual(self.h.get('F22_IFF_RESPONDER_READY'),1)
        self.assertEqual(self.h.get('F22_IFF_RESPONDER_HOST_READY'),1)
        r.command(r,11132)
        self.assertEqual(self.h.get('F22_IFF_REPLY_SEQUENCE'),0)
        r.command(r,11131)
        self.assertEqual(self.h.get('F22_IFF_RESPONDER_EMERGENCY_REQUESTED'),1)
        self.assertEqual(self.h.get('F22_IFF_RESPONDER_EMERGENCY'),0)
        self.h.seed({'F22_IFF_NATIVE_RESPONDER_APPLIED':0})
        r.update(r,10)
        self.assertEqual(self.h.get('F22_IFF_RESPONDER_READY'),0)
        self.h.seed({'F22_IFF_NATIVE_RESPONDER_APPLIED':1,'EFM_PHYSICAL_WORLD_STAMP':9})
        r.update(r,10)
        self.assertEqual(self.h.get('F22_IFF_RESPONDER_HOST_READY'),0)

    def test_commit_marker_and_physical_generation_bracket_used_rows(self):
        for changed in ['F22_IFF_NATIVE_SEQUENCE','EFM_PHYSICAL_GENERATION']:
            native_frame(self.h,request=1,active=True,source=42)
            self.h.env.changed_field=changed
            self.h.execute("""
                armed=false
                reader=dofile(LockOn_Options.script_path..'Systems/IFF_Native_State.lua').new(function(k)
                    local value=get_param_handle(k):get()
                    if armed and k=='F22_IFF_NATIVE_01_RAW_STATUS' then
                        local handle=get_param_handle(changed_field)
                        handle:set(handle:get()+2)
                    end
                    return value
                end)
                armed=true
            """)
            self.assertFalse(self.h.env.reader.read(self.h.env.reader,10).available,changed)

if __name__=='__main__': unittest.main()
