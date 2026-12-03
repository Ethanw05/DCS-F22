"""R-RAD-004/010/014/016/017: actual resource and bounded RF request owners.

These synthetic clocks/inputs verify software policy, not aircraft calibration,
integrated CPU budgets, DCS callback ordering, or actual RF illumination.
"""
import math
import unittest
from host import Host


def callbacks(h):
    h.execute('local handles={}; function sample(k) local p=handles[k]; '
              'if not p then p=get_param_handle(k); handles[k]=p end; return p:get() end; '
              'function publish(k,v) get_param_handle(k):set(v) end')


def physical_frame(h, stamp=1, generation=1):
    h.seed(dict(EFM_POWER_OWNER=1, EFM_PHYSICAL_VALID=1,
        EFM_PHYSICAL_GENERATION=generation, EFM_PHYSICAL_STAMP=stamp,
        EFM_PHYSICAL_CLOCK_KIND=1, F22_AP_CLOCK=stamp, MAIN_POWER=1,
        F22_ELECTRICAL_VALID=1, EFM_MISSION_POWER_AVAILABLE=1,
        EFM_ENVIRONMENT_VALID=1, EFM_EQUIPMENT_TEMP_C=20, EFM_THERMAL_FAULT=0,
        F22_AESA_ARRAY_KNOWN=1, F22_AESA_ARRAY_HEALTH=1))


def cue(h, slot=1, source=41, age=.1, signal=2, degrees=0):
    p = f'F22_TACTICAL_{slot:02}_'
    angle = math.radians(degrees)
    h.seed({p+'VALID': 1, p+'SOURCE': source, p+'RF_DIRECTION_VALID': 1,
        p+'RF_GENERAL': 1, p+'AFFILIATION': -1, p+'RF_AGE': age,
        p+'RF_SIGNAL': signal, p+'RF_WORLD_N': math.cos(angle),
        p+'RF_WORLD_U': 0, p+'RF_WORLD_E': math.sin(angle)})


class RadarResourceTasking(unittest.TestCase):
    def resource(self):
        h = Host()
        callbacks(h)
        physical_frame(h)
        r = h.load('Systems/Radar_Resource.lua').new(h.env.sample)
        self.assertEqual(r.update(r, 100, True), 1)
        return h, r

    def test_resource_uses_progress_elapsed_time_without_mixing_clock_origins(self):
        h, r = self.resource()
        self.assertEqual(r.update(r, 100.25, True), 1)
        self.assertEqual(r.update(r, 100.250001, True), 0)
        self.assertFalse(r.health_known)
        physical_frame(h, 2)
        self.assertEqual(r.update(r, 100.3, True), 1)
        self.assertEqual(r.update(r, 100.3, True), 1)
        self.assertIsNone(h.get('F22_AESA_DWELLS'))
        r.reset(r, True)
        self.assertEqual(r.update(r, 100.31, True), 0)
        physical_frame(h, 2.01)
        self.assertEqual(r.update(r, 100.32, True), 1)
        self.assertEqual(r.update(r, 90, True), 0)
        physical_frame(h, 0, 2)
        self.assertEqual(r.update(r, 90.01, True), 1)

    def test_resource_finite_type_domains_and_recovery(self):
        cases = [('EFM_EQUIPMENT_TEMP_C', value) for value in
            (None, 'bad', float('nan'), float('inf'), -float('inf'))]
        cases += [('F22_AESA_ARRAY_HEALTH', value) for value in
            (None, 'bad', float('nan'), float('inf'), -.01, 1.01)]
        cases += [(name, value) for name in ('EFM_MISSION_POWER_AVAILABLE',
            'F22_ELECTRICAL_VALID', 'EFM_THERMAL_FAULT')
            for value in (None, 'bad', .5, float('nan'))]
        cases += [(name, 0) for name in ('EFM_ENVIRONMENT_VALID', 'F22_AESA_ARRAY_KNOWN')]
        for field, bad in cases:
            with self.subTest(field=field, bad=bad):
                h, r = self.resource()
                h.seed({field: bad})
                self.assertEqual(r.update(r, 100.01, True), 0)
                self.assertFalse(r.health_known)
                physical_frame(h, 1.02)
                self.assertEqual(r.update(r, 100.02, True), 1)

    def test_health_known_zero_differs_from_unavailable(self):
        for overrides in ({'EFM_MISSION_POWER_AVAILABLE': 0},
                          {'F22_ELECTRICAL_VALID': 0}, {'EFM_THERMAL_FAULT': 1},
                          {'F22_AESA_ARRAY_HEALTH': 0}):
            h, r = self.resource()
            h.seed(overrides)
            self.assertEqual(r.update(r, 100.01, True), 0)
            self.assertTrue(r.health_known)
            r.publish(r, h.env.publish)
            self.assertEqual(h.get('F22_RADAR_SERVICE_HEALTH_KNOWN'), 1)
            self.assertEqual(h.get('F22_RADAR_SERVICE_STATE'), 0)
        h, r = self.resource()
        self.assertEqual(r.update(r, 100.01, False), 0)
        self.assertTrue(r.health_known)

    def test_declared_thermal_policy_and_array_minimum(self):
        for temperature, array, expected in ((20, 1, 1), (60, 1, 1),
                (80, 1, .5), (80, .3, .3), (100, 1, 0), (-50, 1, 1)):
            h, r = self.resource()
            h.seed(dict(EFM_EQUIPMENT_TEMP_C=temperature, F22_AESA_ARRAY_HEALTH=array))
            self.assertAlmostEqual(r.update(r, 100.01, True), expected)
            r.publish(r, h.env.publish)
            self.assertEqual(h.get('F22_RADAR_SERVICE_RESOURCE'), expected)

    def test_physical_generation_clock_and_torn_groups_withdraw(self):
        bad_groups = [{'EFM_POWER_OWNER': 0}, {'EFM_PHYSICAL_VALID': 0},
            {'EFM_PHYSICAL_GENERATION': 0}, {'EFM_PHYSICAL_GENERATION': .5},
            {'EFM_PHYSICAL_CLOCK_KIND': 2}, {'F22_AP_CLOCK': 1.251},
            {'EFM_PHYSICAL_STAMP': 2}, {'EFM_PHYSICAL_STAMP': float('nan')}]
        for overrides in bad_groups:
            h, r = self.resource()
            h.seed(overrides)
            self.assertEqual(r.update(r, 100.01, True), 0)
            self.assertFalse(r.health_known)
        h, r = self.resource()
        h.execute('local original=sample; function torn(k) local value=original(k); '
            'if k=="EFM_EQUIPMENT_TEMP_C" then get_param_handle("EFM_PHYSICAL_STAMP"):set(1.1) end; '
            'return value end')
        r.get = h.env.torn
        r.physical.get = h.env.torn
        self.assertEqual(r.update(r, 100.01, True), 0)

    def tasking(self):
        h = Host()
        callbacks(h)
        h.seed(dict(F22_TACTICAL_SEQUENCE=2, F22_TACTICAL_TIME=10, F22_TACTICAL_SCHEMA=2, F22_TACTICAL_EPOCH=1))
        task = h.load('Systems/Radar_Sensor_Tasking.lua')
        pose = h.lua.table_from(dict(heading=0, pitch=0, roll=0))
        return h, task, pose

    def test_rf_priority_cap_and_original_observation_age(self):
        h, task, pose = self.tasking()
        for i in range(1, 65):
            cue(h, slot=i, source=100+i, signal=1+i%3, degrees=i-32)
        result = task.read(h.env.sample, 10.2, pose)
        expected = sorted(range(1, 65), key=lambda i: (-(1+i%3), 100+i))[:16]
        self.assertEqual(len(result), 16)
        self.assertEqual([result[i+1].source for i in range(16)], [100+i for i in expected])
        self.assertAlmostEqual(result[1].age, .3)

    def test_rf_wrong_types_inactive_slots_torn_and_recovery(self):
        h, task, pose = self.tasking()
        cue(h)
        self.assertEqual(len(task.read(h.env.sample, 10, pose)), 1)
        for field in ('RF_AGE', 'RF_SIGNAL'):
            for bad in (None, 'bad', float('nan'), float('inf')):
                h.seed({'F22_TACTICAL_01_'+field: bad})
                self.assertEqual(len(task.read(h.env.sample, 10, pose)), 0)
                cue(h)
                self.assertEqual(len(task.read(h.env.sample, 10, pose)), 1)
        h.seed({'F22_TACTICAL_02_VALID': 0, 'F22_TACTICAL_02_RF_AGE': 'bad'})
        self.assertEqual(len(task.read(h.env.sample, 10, pose)), 1)
        h.execute('local original=sample; function changed(k) local value=original(k); '
            'if k=="F22_TACTICAL_01_RF_WORLD_N" then get_param_handle("F22_TACTICAL_SEQUENCE"):set(4) end; '
            'return value end')
        self.assertEqual(len(task.read(h.env.changed, 10, pose)), 0)
        self.assertEqual(len(task.read(h.env.sample, float('nan'), pose)), 0)

    def test_rf_sample_age_and_friend_direction_domains(self):
        h, task, pose = self.tasking()
        for field, value in (('AFFILIATION', 1), ('AFFILIATION', 3),
                ('RF_DIRECTION_VALID', 0), ('RF_GENERAL', 0), ('RF_SIGNAL', 4),
                ('SOURCE', .5), ('RF_WORLD_N', float('nan'))):
            cue(h)
            h.seed({'F22_TACTICAL_01_'+field: value})
            self.assertEqual(len(task.read(h.env.sample, 10, pose)), 0)
        cue(h, age=3.4, signal=2)
        self.assertEqual(len(task.read(h.env.sample, 10.2, pose)), 0)
        cue(h, age=3.4, signal=1)
        self.assertEqual(len(task.read(h.env.sample, 10.2, pose)), 1)
        self.assertEqual(len(task.read(h.env.sample, 11, pose)), 0)

    def test_rf_source_tokens_use_identifier_domain_independently_of_geometry(self):
        h,task,pose=self.tasking()
        for source in (1,3000000000,4294967295):
            cue(h,source=source)
            result=task.read(h.env.sample,10,pose)
            self.assertEqual(len(result),1)
            self.assertEqual(result[1].source,source)
        for bad in (0,-1,.5,4294967296,float('nan'),float('inf'),'bad'):
            cue(h,source=bad)
            self.assertEqual(len(task.read(h.env.sample,10,pose)),0)

    def test_search_requests_never_create_measurement_or_support_authority(self):
        h, task, pose = self.tasking()
        cue(h)
        computer = h.load('Systems/Radar_Computer.lua').new()
        computer.power, computer.clock, computer.mode = True, 10, 'TWS'
        state = task.new()
        base = computer.search_plan(computer, h.lua.table())
        plan = state.update(state, 10, computer, base, task.read(h.env.sample, 10, pose), True)
        self.assertTrue(plan.rf_cued)
        adapter = h.load('Systems/AESA_Control.lua').new(h.env.sample, h.env.publish)
        adapter.publish(adapter, 10, computer, 1, True, False, plan)
        computer.update(computer, 0, h.lua.table(), 1, True)
        self.assertEqual(len(list(computer.tracks.items())), 0)
        self.assertIsNone(computer.selected)
        self.assertEqual(h.get('F22_AESA_CONTROL_CUE_VALID'), 1)
        self.assertIsNone(h.get('F22_AESA_DWELLS'))
        for i in range(1, 9):
            h.seed({f'F22_MSL_{i:02}_SUPPORT_REQUIRED': 1, f'F22_MSL_{i:02}_TARGET': i+10})
        adapter.publish(adapter, 10, computer, 1, True, False, plan)
        self.assertIsNone(h.get('F22_AESA_PRIORITY_11'))
        required = h.lua.table_from([99])
        support = computer.search_plan(computer, required)
        result = state.update(state, 10.1, computer, support, task.read(h.env.sample, 10.1, pose), True)
        self.assertIsNone(result.rf_cued)
        self.assertEqual(result.support_overdue, 1)
        state.command(state, 'azimuth', 10.1)
        self.assertFalse(bool(state.update(state, 11, computer, base, task.read(h.env.sample, 10.1, pose), True).rf_cued))


if __name__ == '__main__':
    unittest.main()
