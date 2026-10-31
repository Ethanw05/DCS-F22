"""Original INS estimates and observation provenance; no DCS/INS accuracy claim."""
import math
import re
import unittest
from pathlib import Path

from host import Host
from navigation_ports import avionics_sensors, seed_physical


def publisher():
    h = Host()
    h.execute('''
        function get(k) return get_param_handle(k):get() end
        function put(k,v) get_param_handle(k):set(v) end
        P=dofile(LockOn_Options.script_path..'Systems/Nav_Estimate_Publication.lua')
        owner=P.new(get,put)
        ins=dofile(LockOn_Options.script_path..'Systems/INS_Model.lua').new()
        input={now=2,generation=3,powered=true,aligned=true,aided=true,n=100,e=200,alt=300,
            velocity_valid=true,vn=100,ve=2,vu=3}
        kinematics={valid=true,generation=3,vn=100,ve=2,vu=3,
            physical={valid=true,generation=3,stamp=2,values={
                EFM_PHYSICAL_WORLD_STAMP=100,EFM_PHYSICAL_WORLD_CLOCK_KIND=2}}}
        observed={world_begin=100,world_end=100.001}
        reference={valid=true,currentness={generation=3},values={SOURCE=1,POWER=1,POSITION_READY=1}}
        function produce(now)
            ins:update(input)
            owner:observe(1,ins,input,observed,kinematics)
            return owner:publish(reference,kinematics,now)
        end
        assert(produce(100.001))
    ''')
    return h


def device():
    h = Host()
    h.state.time = 100
    avionics_sensors(h)
    seed_physical(h, clock=2)
    h.seed({'F22_GPS_AID': 1})
    h.execute('''
        function get_mission_route() return {{x=0,y=0,alt=1000},{x=10000,y=0,alt=1000}} end
        function get(k) return get_param_handle(k):get() end
        function put(k,v) get_param_handle(k):set(v) end
        gins=dofile(LockOn_Options.script_path..'Systems/Gins_References.lua').new(get,put,get_base_data())
        gins:reset(true)
    ''')
    h.load('Systems/Navigation_System.lua')
    h.env.post_initialize()
    h.update()
    return h


class NavEstimatePublication(unittest.TestCase):
    def test_actual_ins_payload_and_distinct_original_times(self):
        h = publisher()
        self.assertEqual(h.get('F22_NAV_ESTIMATE_VALID'), 1)
        self.assertEqual(h.get('F22_NAV_ESTIMATE_N'), 100)
        self.assertEqual(h.get('F22_NAV_ESTIMATE_POSITION_TIME'), 100)
        self.assertEqual(h.get('F22_NAV_ESTIMATE_ESTIMATE_CLOCK'), 2)
        self.assertEqual(h.get('F22_NAV_ESTIMATE_VELOCITY_TIME'), 100)
        self.assertEqual(h.get('F22_NAV_ESTIMATE_CAPTURE_END'), 100.001)
        self.assertAlmostEqual(h.get('F22_NAV_ESTIMATE_TIME_UNCERTAINTY_S'), .001)
        self.assertAlmostEqual(h.get('F22_NAV_ESTIMATE_HEADING_UNCERTAINTY_RAD'), math.radians(.1))

    def test_duplicate_reads_preserve_full_payload_and_do_not_renew_age(self):
        h = publisher()
        h.execute('observed.world_begin=100.04;observed.world_end=100.041;'
                  'kinematics.physical.values.EFM_PHYSICAL_WORLD_STAMP=100.04;'
                  'kinematics.vn=199;assert(produce(100.041))')
        self.assertEqual(h.get('F22_NAV_ESTIMATE_POSITION_TIME'), 100)
        self.assertEqual(h.get('F22_NAV_ESTIMATE_CAPTURE_END'), 100.001)
        self.assertEqual(h.get('F22_NAV_ESTIMATE_VN'), 100)
        h.execute('assert(not owner:publish(reference,kinematics,100.151))')
        self.assertEqual(h.get('F22_NAV_ESTIMATE_VALID'), 0)

    def test_duplicate_clock_changed_estimate_is_unavailable_without_changing_ins(self):
        h = publisher()
        h.execute('input.n=500;assert(not produce(100.01));assert(ins.n==500)')
        self.assertEqual(h.get('F22_NAV_ESTIMATE_N'), 100)
        self.assertEqual(h.get('F22_NAV_ESTIMATE_VALID'), 0)
        h.execute('input.now=2.05;kinematics.physical.stamp=2.05;'
                  'kinematics.physical.values.EFM_PHYSICAL_WORLD_STAMP=100.05;'
                  'observed.world_begin=100.05;observed.world_end=100.051;assert(produce(100.051))')
        self.assertEqual(h.get('F22_NAV_ESTIMATE_N'), 500)

    def test_capture_and_mapping_guards_fail_closed(self):
        patches = [
            'observed.world_end=100.1', 'observed.world_begin=101',
            'observed.world_begin=nil', 'kinematics.physical.stamp=1.9',
            'kinematics.physical.values.EFM_PHYSICAL_WORLD_STAMP=99',
            'kinematics.physical.values.EFM_PHYSICAL_WORLD_STAMP=101',
            'kinematics.physical.values.EFM_PHYSICAL_WORLD_CLOCK_KIND=1',
            'kinematics.generation=4', 'kinematics.valid=false',
            'kinematics.vn=0/0', 'input.generation=4', 'input.aligned=false',
        ]
        for patch in patches:
            with self.subTest(patch=patch):
                h = publisher()
                h.execute('owner.records[1].clock=nil;' + patch + ';assert(not produce(100.01))')
                self.assertEqual(h.get('F22_NAV_ESTIMATE_VALID'), 0)

    def test_channel_generation_loss_and_both_clock_rollbacks_retire_epoch(self):
        h = publisher()
        epoch = h.get('F22_NAV_ESTIMATE_SOURCE_EPOCH')
        h.execute('owner:observe(2,ins,input,observed,kinematics);reference.values.SOURCE=2;'
                  'assert(owner:publish(reference,kinematics,100.002))')
        self.assertGreater(h.get('F22_NAV_ESTIMATE_SOURCE_EPOCH'), epoch)
        epoch = h.get('F22_NAV_ESTIMATE_SOURCE_EPOCH')
        h.execute('reference.values.POSITION_READY=0;assert(not owner:publish(reference,kinematics,100.003))')
        self.assertGreater(h.get('F22_NAV_ESTIMATE_SOURCE_EPOCH'), epoch)
        epoch = h.get('F22_NAV_ESTIMATE_SOURCE_EPOCH')
        h.execute('reference.values.POSITION_READY=1;assert(not owner:publish(reference,kinematics,99))')
        self.assertGreater(h.get('F22_NAV_ESTIMATE_SOURCE_EPOCH'), epoch)
        h = publisher()
        epoch = h.get('F22_NAV_ESTIMATE_SOURCE_EPOCH')
        h.execute('input.now=1;kinematics.physical.stamp=1;'
                  'kinematics.physical.values.EFM_PHYSICAL_WORLD_STAMP=100.05;'
                  'observed.world_begin=100.05;observed.world_end=100.051;assert(not produce(100.051))')
        self.assertGreater(h.get('F22_NAV_ESTIMATE_SOURCE_EPOCH'), epoch)
        h = publisher()
        epoch = h.get('F22_NAV_ESTIMATE_SOURCE_EPOCH')
        h.execute('reference.currentness.generation=4;assert(not owner:publish(reference,kinematics,100.01))')
        self.assertGreater(h.get('F22_NAV_ESTIMATE_SOURCE_EPOCH'), epoch)

    def test_no_marker_or_epoch_wrap_and_reset_invalidates(self):
        h = publisher()
        h.execute('owner.sequence=16777214;assert(not owner:publish(reference,kinematics,100.01))')
        self.assertEqual(h.get('F22_NAV_ESTIMATE_SEQUENCE'), 16777215)
        self.assertEqual(h.get('F22_NAV_ESTIMATE_VALID'), 0)
        h = publisher()
        h.execute('owner.epoch=16777215;owner:reset()')
        self.assertEqual(h.get('F22_NAV_ESTIMATE_VALID'), 0)
        self.assertEqual(h.get('F22_NAV_ESTIMATE_SOURCE_EPOCH'), 16777215)
        h.execute('assert(not produce(100.01))')

    def test_odd_marker_protects_every_payload_write(self):
        h = publisher()
        h.execute('''
            local original=owner.put
            owner.put=function(key,value)
                if key~='F22_NAV_ESTIMATE_SEQUENCE' then
                    assert(get('F22_NAV_ESTIMATE_SEQUENCE')%2==1,'payload visible under even marker')
                end
                original(key,value)
            end
            assert(owner:publish(reference,kinematics,100.01))
            assert(get('F22_NAV_ESTIMATE_SEQUENCE')%2==0)
            owner:reset()
        ''')

    def test_actual_navigation_owner_preserves_coast_and_never_substitutes_outage_truth(self):
        h = device()
        self.assertEqual(h.get('F22_NAV_ESTIMATE_VALID'), 1)
        self.assertEqual(h.get('F22_NAV_ESTIMATE_POSITION_TIME'), 100)
        h.state.time = 100.05
        seed_physical(h, clock=2.05)
        h.seed({'F22_GPS_AID': 0})
        h.state.sensors['getSelfCoordinates'] = h.lua.eval('function() return 99999,88888,77777 end')
        h.execute('gins:update()'); h.update()
        self.assertEqual(h.get('F22_NAV_ESTIMATE_VALID'), 1)
        self.assertAlmostEqual(h.get('F22_NAV_ESTIMATE_N'), 5)
        self.assertEqual(h.get('F22_NAV_ESTIMATE_N'), h.get('F22_NAV_OWN_N'))
        self.assertEqual(h.get('F22_NAV_ESTIMATE_AIDING'), 0)
        h.seed({'F22_GINS_1_POSITION_FAILURE': 1})
        h.execute('gins:update()'); h.update()
        self.assertEqual(h.get('F22_NAV_ESTIMATE_VALID'), 0)
        self.assertEqual(h.get('F22_NAV_OWN_VALID'), 0)

    def test_actual_device_duplicate_and_stopped_physics_cannot_renew_original_time(self):
        h = device()
        h.state.time = 100.01
        h.update()
        self.assertEqual(h.get('F22_NAV_ESTIMATE_POSITION_TIME'), 100)
        self.assertEqual(h.get('F22_NAV_ESTIMATE_CAPTURE_END'), 100)
        h.state.sensors['getSelfCoordinates'] = h.lua.eval('function() return 25,1000,0 end')
        h.update()
        self.assertEqual(h.get('F22_NAV_OWN_N'), 25)
        self.assertEqual(h.get('F22_NAV_ESTIMATE_VALID'), 0)
        self.assertEqual(h.get('F22_NAV_ESTIMATE_N'), 0)
        h.state.time = 100.3
        h.update()
        self.assertEqual(h.get('F22_NAV_ESTIMATE_VALID'), 0)

    def test_native_decoder_names_match_actual_producer(self):
        h = publisher()
        root = Path(__file__).resolve().parents[2]
        header = (root / 'EFM/source/SarNavigationInput.h').read_text()
        names = re.findall(r'"(F22_NAV_ESTIMATE_[A-Z_]+)"', header)
        self.assertEqual(len(names), 24)
        for name in names:
            self.assertIsNotNone(h.get(name), name)


if __name__ == '__main__':
    unittest.main()
