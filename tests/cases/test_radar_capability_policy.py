"""R-RAD-007/008/013/017: selected radar and RF-only imagery credit.

These cases execute current owners through the new host port. They establish
software selection and collection provenance, not DCS imagery or SAR physics.
"""
import unittest
from host import Host


class RadarCapabilityPolicy(unittest.TestCase):
    def collection(self):
        h = Host()
        h.execute("collection=dofile(LockOn_Options.script_path.."
                  "'Systems/AG_Radar_Collection.lua').new("
                  "function(k) return get_param_handle(k):get() end)")
        return h

    def packet(self, h, stamp, jobs, work, generation=1, sequence=2):
        h.seed(dict(F22_AESA_READY=1, F22_AESA_SEQUENCE=sequence,
                    F22_AESA_GENERATION=generation, F22_AESA_TIME=stamp,
                    F22_AESA_SURFACE_DISCOVERY_SEQUENCE=jobs,
                    F22_AESA_SURFACE_DISCOVERY_WORK=work))

    def sample(self, h, now):
        h.env.now = now
        return h.execute('return collection:sample(now)')

    def test_selected_radar_does_not_select_unqualified_additions(self):
        h = Host()
        profile = h.load('Systems/Equipment_Profile.lua')
        self.assertEqual(profile.id, 'public_f22_manual_recovery')
        self.assertEqual(profile.revision, 2)
        self.assertTrue(profile.supports('radar'))
        for capability in ('coherent_sar', 'targeting_pod', 'hmd', 'irds',
                           'diagnostic_weapon_truth', 'unrecognized_radar_mode'):
            self.assertFalse(profile.supports(capability), capability)

    def test_only_new_completed_rf_discovery_earns_credit_once(self):
        h = self.collection()
        self.packet(h, 0, 0, 0)
        self.assertEqual(self.sample(h, 0), 0)  # True zero time is admissible.
        self.packet(h, .1, 1, .25, sequence=4)
        self.assertEqual(self.sample(h, .1), .25)
        for _ in range(20):
            self.assertEqual(self.sample(h, .1), 0)  # Pause/display re-entry.
        # A publication update, profile selection or rendering request is not
        # completed RF discovery; the completed-work counters stay unchanged.
        h.seed(dict(F22_AG_VIDEO_ENABLE=1, F22_AG_VIDEO_FROZEN=0,
                    F22_AG_MODE=1, F22_AG_EXPANSION=3))
        self.packet(h, .2, 1, .25, sequence=6)
        self.assertEqual(self.sample(h, .2), 0)
        self.packet(h, .3, 2, .5, sequence=8)
        self.assertEqual(self.sample(h, .3), .25)

    def test_generation_and_unavailable_transport_require_new_baseline(self):
        h = self.collection()
        self.packet(h, 10, 5, 2)
        self.assertEqual(self.sample(h, 10), 0)
        self.packet(h, 10.1, 6, 2.25, sequence=4)
        self.assertEqual(self.sample(h, 10.1), .25)
        self.packet(h, 10.2, 100, 80, generation=2, sequence=6)
        self.assertEqual(self.sample(h, 10.2), 0)  # No cross-epoch RF credit.
        h.seed({'F22_AESA_READY': 0})
        self.assertEqual(self.sample(h, 10.3), 0)
        self.packet(h, 10.4, 101, 80.25, generation=2, sequence=8)
        self.assertEqual(self.sample(h, 10.4), 0)  # Recovery rebaselines.
        self.packet(h, 10.5, 102, 80.5, generation=2, sequence=10)
        self.assertEqual(self.sample(h, 10.5), .25)

    def test_changed_commit_marker_rejects_partial_work_and_rebases(self):
        h = Host()
        h.execute("collection=dofile(LockOn_Options.script_path.."
                  "'Systems/AG_Radar_Collection.lua').new(function(k) "
                  "local v=get_param_handle(k):get(); "
                  "if interrupt and k=='F22_AESA_SURFACE_DISCOVERY_WORK' then "
                  "interrupt=false; get_param_handle('F22_AESA_SEQUENCE'):set(6) "
                  "end; return v end)")
        self.packet(h, 10, 0, 0)
        self.assertEqual(self.sample(h, 10), 0)
        self.packet(h, 10.1, 1, .25, sequence=4)
        h.env.interrupt = True
        self.assertEqual(self.sample(h, 10.1), 0)
        self.packet(h, 10.2, 2, .5, sequence=8)
        self.assertEqual(self.sample(h, 10.2), 0)
        self.packet(h, 10.3, 3, .75, sequence=10)
        self.assertEqual(self.sample(h, 10.3), .25)

    def test_invalid_and_excessive_packets_never_create_collection_credit(self):
        for key, value in [('F22_AESA_SEQUENCE', 3),
                           ('F22_AESA_SEQUENCE', '2'),
                           ('F22_AESA_GENERATION', 0),
                           ('F22_AESA_SURFACE_DISCOVERY_WORK', float('nan')),
                           ('F22_AESA_SURFACE_DISCOVERY_WORK', float('inf')),
                           ('F22_AESA_SURFACE_DISCOVERY_WORK', -1),
                           ('F22_AESA_TIME', 9), ('F22_AESA_TIME', 10.1)]:
            with self.subTest(key=key, value=value):
                h = self.collection()
                self.packet(h, 10, 0, 0)
                self.assertEqual(self.sample(h, 10), 0)
                self.packet(h, 10, 1, .25, sequence=4)
                h.seed({key: value})
                self.assertEqual(self.sample(h, 10), 0)
        h = self.collection()
        self.packet(h, 10, 0, 0)
        self.assertEqual(self.sample(h, 10), 0)
        self.packet(h, 10.1, 1, 129, sequence=4)
        self.assertEqual(self.sample(h, 10.1), 0)
        self.packet(h, 10.2, 2, 129.25, sequence=6)
        self.assertEqual(self.sample(h, 10.2), .25)


if __name__ == '__main__':
    unittest.main()
