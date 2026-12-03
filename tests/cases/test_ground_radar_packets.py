"""R-RAD-003/015 and D-R-RAD-003: actual Lua ground owner and packet ports."""
import math
import unittest
from host import Host


def ground_host():
    h = Host()
    h.state.time = 10
    h.execute("ground=dofile(LockOn_Options.script_path..'Systems/AG_Radar_System.lua').new("
              "function(k) return get_param_handle(k):get() end,"
              "function(k,v) get_param_handle(k):set(v) end,function() end);"
              "ground.terrain={GetHeight=function() return 0 end}")
    h.env.pose = h.lua.table_from(dict(north=0,altitude=1000,east=0,heading=0,pitch=0,roll=0,time=10))
    h.seed(dict(F22_AG_NATIVE_SCHEMA=1,F22_AG_NATIVE_SEQUENCE=2,F22_AG_NATIVE_SOURCE_EPOCH=1,
        F22_AG_GMT_READY=1,F22_AG_GMT_LAST_TIME=10,F22_AG_GMT_COUNT=0,
        F22_AG_NATIVE_MAP=1,F22_AG_NATIVE_SEA=0,
        F22_AG_RADAR_NATIVE_READY=1,F22_AG_VIDEO_SOURCE_PRESENT=0,
        F22_AESA_SEQUENCE=2,F22_AESA_GENERATION=1,F22_AESA_TIME=10,F22_AESA_READY=1,
        F22_AESA_SURFACE_DISCOVERY_SEQUENCE=0,F22_AESA_SURFACE_DISCOVERY_WORK=0))
    # Configure actual native storage for the committed group, without healthy
    # defaults for a missing schema, source generation, ready flag or clock.
    for field in ('VALID','ID','TYPE','TIME','N','U','E','VN','VU','VE','VELOCITY_VALID',
                  'ASSOCIATION_VALID','ACQUIRING','MEMORY','ASPECT','REQUEST_SEQUENCE'):
        h.seed({'F22_AG_NATIVE_TRACK_'+field: 0})
    for key in ('VALID','TIME','RANGE_FT','VELOCITY_KT'):
        h.seed({'F22_AG_AGR_'+key: 0})
    return h


def update(h, now=10):
    h.state.time = now
    h.execute(f'assert(ground:update(pose,{now},0,true,true))')


def selected(h, kind=2, association=1, stamp=10):
    seq = h.execute('return ground.track_sequence')
    h.seed({'F22_AG_NATIVE_TRACK_'+key: value for key,value in dict(VALID=1,
        ID=71 if kind!=3 else 0,TYPE=kind,TIME=stamp,N=2000,U=0,E=0,VN=5,VU=0,VE=0,
        VELOCITY_VALID=1 if kind!=3 else 0,ASSOCIATION_VALID=association,
        ACQUIRING=0,MEMORY=0,ASPECT=0,REQUEST_SEQUENCE=seq).items()})


class GroundRadarPackets(unittest.TestCase):
    def test_failed_writer_cannot_commit_partial_target_authority(self):
        h=ground_host();update(h)
        h.execute('ground:command("acquire",1,true,10)')
        selected(h);update(h)
        self.assertEqual(h.get('F22_AG_DESIGNATION_VALID'),1)
        h.seed({'F22_AG_GMT_LAST_TIME':10.3})
        selected(h,stamp=10.3)
        h.state.time=10.3
        h.execute('original_put=ground.put;ground.put=function(k,v) '
            'if k=="F22_AG_DESIGNATION_TIME" then error("explicit host write failure") end;'
            'return original_put(k,v) end;assert(not ground:update(pose,10.3,0,true,true))')
        self.assertEqual(h.get('F22_AG_NATIVE_CONTROL_SEQUENCE')%2,0)
        for name in ('DESIGNATION_VALID','DESIGNATION_LIVE','TRACK_VALID','TRACK_REQUEST_ACTIVE','VIDEO_ENABLE'):
            self.assertEqual(h.get('F22_AG_'+name),0,name)
        self.assertFalse(h.execute('return dofile(LockOn_Options.script_path..'
            '"Systems/AG_Target_Provenance.lua").read(ground.get,10.3).valid'))
        h.execute('ground.put=original_put;ground:command("acquire",1,true,10.3)')
        selected(h,stamp=10.3);update(h,10.3)
        self.assertEqual(h.get('F22_AG_DESIGNATION_VALID'),1)

    def test_control_transaction_covers_command_and_every_payload_write(self):
        h = ground_host()
        update(h)
        h.execute("writes=0; local put=ground.put; ground.put=function(k,v) "
            "if k~='F22_AG_NATIVE_CONTROL_SEQUENCE' then "
            "assert(get_param_handle('F22_AG_NATIVE_CONTROL_SEQUENCE'):get()%2==1,k); "
            "writes=writes+1 end; return put(k,v) end")
        # Publisher writes use the same guarded sink as the owning object.
        h.execute('ground.protocol.put=ground.put; ground:command("acquire",1,true,10)')
        self.assertGreater(h.execute('return writes'), 5)
        self.assertEqual(h.get('F22_AG_NATIVE_CONTROL_SEQUENCE') % 2, 0)
        self.assertEqual(h.get('F22_AG_NATIVE_CONTROL_TIME'), 10)
        self.assertEqual(h.get('F22_AG_NATIVE_CONTROL_EPOCH'), 1)
        self.assertEqual(h.get('F22_AG_TRACK_REQUEST_ACTIVE'), 1)

    def test_matching_reply_keeps_original_measurement_metadata(self):
        h = ground_host()
        update(h)
        h.execute('ground:command("acquire",1,true,10)')
        selected(h,stamp=10)
        update(h,10.1)
        self.assertEqual(h.get('F22_AG_TRACK_ID'),71)
        self.assertEqual(h.get('F22_AG_TRACK_TYPE'),2)
        self.assertEqual(h.get('F22_AG_DESIGNATION_TIME'),10)
        self.assertEqual(h.get('F22_AG_DESIGNATION_EPOCH'),1)
        self.assertEqual(h.get('F22_AG_DESIGNATION_REQUEST'),h.get('F22_AG_TRACK_REQUEST_SEQUENCE'))
        self.assertEqual(h.get('F22_AG_DESIGNATION_TYPE'),2)
        update(h,10.2)
        self.assertEqual(h.get('F22_AG_DESIGNATION_TIME'),10)  # Receipt is not a new observation.

    def test_unmatched_ack_and_future_sample_do_not_select(self):
        for fault in ('request','future'):
            h = ground_host()
            update(h)
            h.execute('ground:command("acquire",1,true,10)')
            selected(h)
            h.seed({'F22_AG_NATIVE_TRACK_REQUEST_SEQUENCE':999} if fault=='request'
                   else {'F22_AG_NATIVE_TRACK_TIME':10.1})
            update(h)
            self.assertEqual(h.get('F22_AG_TRACK_VALID'),0)
            self.assertEqual(h.get('F22_AG_DESIGNATION_VALID') or 0,0)

    def test_association_ambiguity_coasts_without_designation_authority(self):
        h = ground_host()
        update(h)
        h.execute('ground:command("acquire",1,true,10)')
        selected(h,association=0)
        h.seed({'F22_AG_NATIVE_TRACK_MEMORY':1})
        update(h)
        self.assertEqual(h.get('F22_AG_TRACK_VALID'),1)
        self.assertEqual(h.get('F22_AG_TRACK_COAST'),1)
        self.assertEqual(h.get('F22_AG_TRACK_MOTION_VALID'),0)
        self.assertEqual(h.get('F22_AG_DESIGNATION_VALID') or 0,0)

    def test_fixed_terrain_reply_is_explicit_type3_without_motion(self):
        h = ground_host()
        update(h)
        h.execute('ground:command("acquire",1,true,10)')
        selected(h,kind=3,association=0)
        update(h)
        self.assertEqual(h.get('F22_AG_TRACK_VALID'),1)
        self.assertEqual(h.get('F22_AG_TRACK_ID'),0)
        self.assertEqual(h.get('F22_AG_FIXED_TRACK'),1)
        self.assertEqual(h.get('F22_AG_TRACK_TYPE'),3)
        self.assertEqual(h.get('F22_AG_TRACK_MOTION_VALID'),0)

    def test_source_epoch_retires_request_and_requires_new_consent(self):
        h = ground_host()
        update(h)
        h.execute('ground:command("acquire",1,true,10)')
        selected(h)
        update(h)
        old = h.get('F22_AG_TRACK_REQUEST_SEQUENCE')
        h.seed({'F22_AG_NATIVE_SEQUENCE':4,'F22_AG_NATIVE_SOURCE_EPOCH':2})
        update(h)
        self.assertEqual(h.get('F22_AG_DESIGNATION_VALID'),0)
        self.assertEqual(h.get('F22_AG_TRACK_VALID'),0)
        self.assertEqual(h.get('F22_AG_TRACK_REQUEST_ACTIVE'),0)
        self.assertGreater(h.get('F22_AG_TRACK_REQUEST_SEQUENCE'),old)
        self.assertEqual(h.get('F22_AG_NATIVE_CONTROL_EPOCH'),2)
        h.execute('ground:command("acquire",1,true,10)')
        selected(h)
        update(h)
        self.assertEqual(h.get('F22_AG_TRACK_VALID'),1)

    def test_torn_stale_and_malformed_output_cannot_authenticate_track(self):
        for name,bad in [('F22_AG_NATIVE_SEQUENCE',3),('F22_AG_NATIVE_SCHEMA',2),
                         ('F22_AG_NATIVE_SOURCE_EPOCH',0),('F22_AG_GMT_LAST_TIME',9),
                         ('F22_AG_NATIVE_TRACK_N',float('nan')),('F22_AG_GMT_COUNT',65),
                         ('F22_AG_NATIVE_TRACK_VALID',2),('F22_AG_NATIVE_TRACK_ASSOCIATION_VALID',-1),
                         ('F22_AG_NATIVE_TRACK_N','bad')]:
            h=ground_host()
            update(h)
            h.execute('ground:command("acquire",1,true,10)')
            selected(h)
            h.seed({name:bad})
            update(h)
            self.assertEqual(h.get('F22_AG_TRACK_VALID'),0,name)
        h=ground_host()
        update(h)
        h.execute('ground:command("acquire",1,true,10)')
        selected(h)
        h.execute("local get=ground.protocol.raw_get; ground.protocol.raw_get=function(k) "
            "if k=='F22_AG_NATIVE_TRACK_N' then get_param_handle('F22_AG_NATIVE_SEQUENCE'):set(4) end; return get(k) end")
        update(h)
        self.assertEqual(h.get('F22_AG_TRACK_VALID'),0)

    def test_clock_loss_and_nested_command_leave_completed_unavailable_packet(self):
        h=ground_host()
        update(h)
        h.execute('ground:command("acquire",1,true,10)')
        h.execute('ground:command("axis_x",1,true,0/0)')
        self.assertEqual(h.get('F22_AG_NATIVE_CONTROL_SEQUENCE')%2,0)
        self.assertEqual(h.get('F22_AG_TRACK_REQUEST_ACTIVE'),0)
        self.assertEqual(h.get('F22_AG_RADAR_OPERATING'),0)
        self.assertEqual(h.execute('return ground.model.slew_x'),0)
        self.assertEqual(h.execute('return ground.protocol.depth'),0)


if __name__=='__main__':
    unittest.main()
