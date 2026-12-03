"""R-RAD-001/011/017/020: current sensing owner and bounded raw evidence.

New host ports and requirement-derived events only; no retired fixture imports
or historical test expected answers. Telemetry is evidence, never authority.
"""
import unittest
from host import Host
from test_radar_source_contract import system_host, current_frame


def telemetry(limit=200):
    h = Host()
    h.execute("rows={};reads={};function sample_parameter(k) "
              "reads[k]=true;return get_param_handle(k):get() end;"
              "function write_row(row) rows[#rows+1]=row end;"
              "recorder=dofile(LockOn_Options.script_path..'Systems/Radar_Telemetry.lua')"
              f".new(sample_parameter,write_row,{limit})")
    return h


def measurements(h):
    return [str(row).split(',') for _, row in h.env.rows.items()
            if str(row).startswith('v2,aesa,')]


def source(h, stamp=10, sequence=2, generation=1, identity=84, now=10):
    h.seed(dict(F22_AESA_READY=1, F22_AESA_SEQUENCE=sequence,
                F22_AESA_GENERATION=generation, F22_AESA_TIME=now))
    h.seed({'F22A_01_'+key: value for key, value in
            dict(VALID=1, ID=identity, TIME=stamp, N=1200, U=2000, E=3000,
                 VN=10, VU=0, VE=-20, FILTER_VALID=1, VELOCITY_VALID=1,
                 ASSOCIATION_VALID=1).items()})


class RadarCleanupTelemetry(unittest.TestCase):
    def test_only_original_sample_changes_create_new_measurement_rows(self):
        h = telemetry()
        source(h)
        h.execute('recorder:observations(10)')
        first = measurements(h)
        self.assertEqual(len(first), 1)
        self.assertEqual(first[0][3:7], ['1', '1', '84', '10'])
        source(h, sequence=4)
        h.execute('recorder:observations(10.2)')
        self.assertEqual(len(measurements(h)), 1)
        source(h, stamp=10.1, sequence=6)
        h.execute('recorder:observations(10.2)')
        self.assertEqual(len(measurements(h)), 2)
        self.assertEqual(measurements(h)[1][6], '10.1')
        self.assertEqual(h.get('F22A_01_TIME'), 10.1)

    def test_changed_or_writing_commit_does_not_poison_deduplication(self):
        h = telemetry()
        source(h, sequence=3)
        h.execute('recorder:observations(10)')
        self.assertEqual(measurements(h), [])
        source(h, sequence=4)
        h.execute("local read=sample_parameter;recorder_get=read;"
                  "local actual=get_param_handle;get_param_handle=function(k) "
                  "local value=actual(k);if k=='F22A_01_N' then return {get=function() "
                  "actual('F22_AESA_SEQUENCE'):set(5);return value:get() end} end;return value end")
        h.execute('recorder:observations(10)')
        self.assertEqual(measurements(h), [])
        # Restore the actual handle port; same original timestamp can recover.
        h.env.get_param_handle = h.state.handle
        source(h, sequence=6)
        h.execute('recorder:observations(10.1)')
        self.assertEqual(len(measurements(h)), 1)
        self.assertEqual(measurements(h)[0][6], '10')

    def test_generation_retires_dedup_cache_without_relabeling_sample_time(self):
        h = telemetry()
        source(h)
        h.execute('recorder:observations(10)')
        source(h, generation=2, identity=88, sequence=4)
        h.execute('recorder:observations(10.1)')
        rows = measurements(h)
        self.assertEqual(len(rows), 2)
        self.assertEqual(rows[1][3:7], ['2', '1', '88', '10'])

    def test_pause_rewind_zero_and_capacity_have_explicit_diagnostic_policy(self):
        h = telemetry()
        source(h, stamp=0, now=0)
        h.execute('recorder:sample(0);recorder:sample(10);before_pause=#rows;recorder:sample(10)')
        self.assertEqual(len(h.env.rows), h.env.before_pause)
        h.seed({'F22_AESA_READY': 0})
        h.execute('recorder:sample(10.05);recorder:sample(0)')
        # A source-clock rewind is an explicit new recording segment.
        segments = [str(row) for _, row in h.env.rows.items()
                    if str(row).startswith('v1,segment,')]
        self.assertIn('v1,segment,0', segments)
        self.assertEqual(segments.count('v1,segment,0'), 2)
        self.assertEqual(h.get('F22A_01_TIME'), 0)
        capped = telemetry(limit=12)
        source(capped)
        capped.execute('for i=1,100 do recorder:sample(10+i*.2)end')
        self.assertEqual(len(capped.env.rows), 12)
        self.assertEqual(capped.env.rows[12], 'v1,limit,record_cap')

    def test_retired_measurement_channels_are_never_queried_or_promoted(self):
        h = telemetry()
        source(h)
        h.seed(dict(F22_RADAR_OBSERVATIONS_READY=1, F22_RADAR_OBSERVATION_COUNT=1,
                    F22O_01_ID=999, F22O_01_AGE=0, F22_AG_RETURN_COUNT=1,
                    F22G_1_N=999, F22N_RADAR_CONTACT_01_RANGE=999))
        h.execute('recorder:observations(10)')
        self.assertEqual(len(measurements(h)), 1)
        self.assertEqual(measurements(h)[0][5], '84')
        keys = [str(key) for key, _ in h.env.reads.items()]
        self.assertFalse(any(key.startswith(('F22O_', 'F22G_', 'F22N_RADAR_CONTACT_')) for key in keys))
        self.assertIsNone(h.get('F22_RADAR_STT_VALID'))

    def test_owned_snapshot_retirement_clears_selected_and_tactical_source(self):
        h = system_host()
        current_frame(h, 10)
        h.env.SetCommand(10602, 1)
        h.update()
        current_frame(h, 10.1, 4)
        h.update()
        h.env.SetCommand(10618, 1)
        h.update()
        self.assertEqual(h.get('F22_RADAR_TACTICAL_01_SOURCE'), 42)
        self.assertEqual(h.get('F22_RADAR_SELECTED_VALID'), 1)
        h.seed(dict(F22_RADAR_OBSERVATIONS_READY=1, F22_RADAR_OBSERVATION_COUNT=1,
                    F22O_01_ID=42, F22O_01_AGE=0))
        current_frame(h, 10.2, 6, source=84)
        h.update()
        sources = {h.get(f'F22_RADAR_TACTICAL_{i:02}_SOURCE') for i in range(1, 65)
                   if h.get(f'F22_RADAR_TACTICAL_{i:02}_VALID') == 1}
        self.assertEqual(sources, {84})
        self.assertEqual(h.get('F22_RADAR_SELECTED_VALID'), 0)
        reader = h.load('Systems/Radar_Tactical_Snapshot.lua').new(h.get)
        packet = reader.read(reader, 10.2)
        self.assertIsNotNone(packet)
        self.assertEqual(len(packet.contacts), 1)
        self.assertEqual(packet.contacts[1].SOURCE, 84)
        self.assertEqual(packet.contacts[1].MEASUREMENT_SOURCE, 2)


if __name__ == '__main__':
    unittest.main()
