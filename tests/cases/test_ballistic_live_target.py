"""Queued native ballistic response versus fresh moving designation evidence."""
import unittest
from host import Host
from nav_position_ports import navigation_packet
from test_radar_target_handoff import radar_packet


class BallisticHost(Host):
    def __init__(self):
        super().__init__()
        self.state.time = 10
        navigation_packet(self)
        self.sensor('getSelfCoordinates', (0, 1000, 0))
        for name in ('getHeading', 'getPitch', 'getRoll'):
            self.sensor(name, 0)
        self.execute('package.loaded.terrain={GetHeight=function()return 100 end}')
        self.load('Systems/AG_Ballistic_Computer.lua')
        self.env.post_initialize()
        self.seed(dict(MAIN_POWER=1, HUD_MODE=7, HUD_AG_SUBMODE=3, EFM_HUD_VALID=1,
            F22_AG_BOMB_SELECTED=1, F22_AG_GUIDED_SELECTED=1, F22_AG_WEAPON_TYPE3=36,
            F22_AG_WEAPON_TYPE4=901, F22_WEAPON_STATION=4, EFM_HUD_VN=200,
            BAY_C_ARG=1, F22_AG_BOMB_ASYNC_SUPPORTED=2))
        self.target()

    def target(self, sequence=1, north=2100, altitude=100, east=0, epoch=7,
               request=4, sample=None, kind=2, packet_epoch=1):
        now = self.state.time
        sample = now if sample is None else sample
        radar_packet(self, now=now, sample=sample, logical=sequence, epoch=epoch, kind=kind)
        self.seed({'F22_AG_DESIGNATION_REQUEST':request})
        prefix = 'F22_AG_DELIVERY_TARGET_'
        self.seed({prefix+k:v for k,v in dict(PACKET_SCHEMA=1, PACKET_SEQUENCE=sequence*2,
            PACKET_EPOCH=packet_epoch, PACKET_TIME=now, VALID=1, SEQUENCE=sequence,
            SOURCE=1, ORIGIN_SOURCE=2, N=north, U=altitude, E=east,
            OBSERVATION_KNOWN=1, SOURCE_LIVE=int(kind != 3), OBSERVATION_TIME=sample,
            OBSERVATION_SEQUENCE=sequence, SOURCE_EPOCH=epoch, SOURCE_REQUEST=request,
            SOURCE_TYPE=kind).items()})

    def response(self):
        """Native response occurs after Lua returns, against its frozen request."""
        if self.get('F22_AG_BOMB_REQUEST_VALID') != 1:
            return
        self.seed(dict(F22_AG_BOMB_NATIVE_VALID=1, F22_AG_BOMB_RESPONSE_SCHEMA=2,
            F22_AG_BOMB_RESULT_TIME=self.get('F22_AG_BOMB_REQUEST_TIME')+.001,
            F22_AG_BOMB_RESPONSE_REQUEST_TIME=self.get('F22_AG_BOMB_REQUEST_TIME'),
            F22_AG_BOMB_RESPONSE_SEQUENCE=self.get('F22_AG_BOMB_REQUEST_SEQUENCE'),
            F22_AG_BOMB_IMPACT_N=2000, F22_AG_BOMB_IMPACT_U=self.get('F22_AG_BOMB_REQUEST_GROUND_LEVEL'),
            F22_AG_BOMB_IMPACT_E=0, F22_AG_BOMB_FALL_TIME=10))
        for field in ('STATION', 'TYPE3', 'TYPE4'):
            self.seed({'F22_AG_BOMB_RESPONSE_'+field:self.get('F22_AG_BOMB_REQUEST_'+field)})
        self.seed({'F22_AG_BOMB_HEIGHT_ENVELOPE_VALID':1,
                   'F22_AG_BOMB_HEIGHT_ENVELOPE_SEQUENCE':self.get('F22_AG_BOMB_REQUEST_SEQUENCE')})
        plane = self.get('F22_AG_BOMB_REQUEST_GROUND_LEVEL')
        for name, offset in (('LOW', -50), ('HIGH', 50)):
            self.seed({'F22_AG_BOMB_'+name+'_'+axis:value for axis,value in
                       dict(N=2000-offset*.4, U=plane+offset, E=0, T=10-offset*.002).items()})
        if self.get('F22_AG_BOMB_REQUEST_TRAJECTORY') == 1:
            self.seed(dict(F22_AG_BOMB_TRAJECTORY_READY=1, F22_AG_BOMB_POINT_COUNT=17))
            origin = self.get('F22_AG_BOMB_REQUEST_N')
            for index in range(17):
                fraction = index/16
                self.seed({f'F22_AG_BOMB_{index:02d}_'+axis:value for axis,value in
                    dict(N=origin+(2000-origin)*fraction, U=1000+(plane-1000)*fraction,
                         E=0, T=10*fraction).items()})

    def step(self, refresh=None, response=True):
        self.state.time += .05
        navigation_packet(self)
        if refresh:
            self.target(**refresh)
        self.update()
        if response:
            self.response()


class LiveTargetBallistics(unittest.TestCase):
    def test_preplanned_hud_uses_delivery_target_without_live_designation(self):
        h = BallisticHost()
        h.seed({'HUD_AG_TARGET_VALID': 0, 'F22_AG_GUIDANCE_PROFILE': 1,
            'F22_AG_DELIVERY_TARGET_PACKET_SCHEMA': 2,
            'F22_AG_DELIVERY_TARGET_SOURCE': 2,
            'F22_AG_DELIVERY_TARGET_ORIGIN_SOURCE': 4,
            'F22_AG_DELIVERY_TARGET_SOURCE_LIVE': 0,
            'F22_AG_DELIVERY_TARGET_OBSERVATION_KNOWN': 0,
            'F22_AG_DELIVERY_TARGET_OBSERVATION_TIME': -100,
            'F22_AG_DELIVERY_TARGET_OBSERVATION_SEQUENCE': 0,
            'F22_AG_DELIVERY_TARGET_SOURCE_EPOCH': 0,
            'F22_AG_DELIVERY_TARGET_SOURCE_REQUEST': 0,
            'F22_AG_DELIVERY_TARGET_SOURCE_TYPE': 0})
        h.update()
        self.assertEqual(h.get('F22_AG_HUD_TARGET_VALID'), 1)
        self.assertEqual(h.get('HUD_AG_TARGET_VALID'), 0)
        h.seed({'F22_AG_DELIVERY_TARGET_VALID': 0})
        h.update()
        self.assertEqual(h.get('F22_AG_HUD_TARGET_VALID'), 0)
        self.assertEqual(h.get('F22_AG_HUD_TARGET_CUE_VALID'), 0)

    def test_five_hz_same_track_updates_do_not_discard_twenty_hz_responses(self):
        h = BallisticHost(); h.update(); h.response()
        for index in range(1, 13):
            change = dict(sequence=1+index//4, north=2100+index, east=index) if index % 4 == 0 else None
            h.step(refresh=change)
            self.assertEqual(h.get('F22_AG_SOLUTION_VALID'), 1, index)
            self.assertEqual(h.get('F22_AG_SOLUTION_TARGET_SEQUENCE'), h.get('F22_AG_DELIVERY_TARGET_SEQUENCE'))
            self.assertEqual(h.get('F22_AG_SOLUTION_TARGET_N'), h.get('F22_AG_DELIVERY_TARGET_N'))
            self.assertEqual(h.get('F22_AG_SOLUTION_TARGET_E'), h.get('F22_AG_DELIVERY_TARGET_E'))
            self.assertAlmostEqual(h.get('F22_AG_SOLUTION_TIME'), h.state.time-.05)
            self.assertAlmostEqual(h.get('F22_AG_SOLUTION_NATIVE_TIME'), h.state.time-.049)
            self.assertAlmostEqual(h.get('F22_AG_CROSS_TRACK_M'), -h.get('F22_AG_DELIVERY_TARGET_E'))

    def test_target_epoch_request_and_packet_generation_changes_retire_pending(self):
        for changed in (dict(epoch=8), dict(request=5), dict(packet_epoch=2), dict(kind=3)):
            h = BallisticHost(); h.update(); h.response()
            h.step(refresh=dict(sequence=2, **changed))
            self.assertEqual(h.get('F22_AG_SOLUTION_VALID'), 0, changed)
            h.step()
            self.assertEqual(h.get('F22_AG_SOLUTION_VALID'), 1, changed)

    def test_stale_or_withdrawn_source_cannot_be_refreshed_by_response(self):
        for invalid in ({'F22_AG_DESIGNATION_VALID':0}, {'F22_AG_NATIVE_SOURCE_EPOCH':8},
                        {'F22_AG_DELIVERY_TARGET_PACKET_SEQUENCE':3},
                        {'F22_AG_DELIVERY_TARGET_PACKET_TIME':9}):
            h = BallisticHost(); h.update(); h.response(); h.seed(invalid); h.step()
            self.assertEqual(h.get('F22_AG_SOLUTION_VALID'), 0, invalid)
            self.assertEqual(h.get('F22_AG_BOMB_REQUEST_VALID'), 0, invalid)

    def test_weapon_power_clock_and_native_response_mismatch_retire_authority(self):
        for invalid in ({'F22_WEAPON_STATION':6}, {'F22_AG_WEAPON_TYPE4':902},
                        {'MAIN_POWER':0}, {'F22_AG_BOMB_NATIVE_VALID':0},
                        {'F22_AG_BOMB_RESPONSE_STATION':6}, {'F22_AG_BOMB_RESPONSE_SCHEMA':1}):
            h = BallisticHost(); h.update(); h.response(); h.seed(invalid); h.step()
            self.assertEqual(h.get('F22_AG_SOLUTION_VALID'), 0, invalid)
        h = BallisticHost(); h.update(); h.response(); h.state.time = 1; h.step()
        self.assertEqual(h.get('F22_AG_SOLUTION_VALID'), 0)

    def test_no_response_is_not_hidden_by_republishing_an_old_solution(self):
        h = BallisticHost(); h.update(); h.response(); h.step(response=False)
        self.assertEqual(h.get('F22_AG_SOLUTION_VALID'), 1)
        h.step(refresh=dict(sequence=2, north=2101), response=False)
        self.assertEqual(h.get('F22_AG_SOLUTION_VALID'), 0)
        self.assertEqual(h.get('F22_AG_AUTO_RELEASE'), 0)

    def test_regressing_observation_and_fixed_coordinate_changes_are_not_live_updates(self):
        for change in (dict(sequence=2, sample=9.9), dict(sequence=2, kind=3, north=2200)):
            h = BallisticHost(); h.update(); h.response(); h.step(refresh=change)
            self.assertEqual(h.get('F22_AG_SOLUTION_VALID'), 0, change)

    def test_noisy_height_refresh_interpolates_only_guided_lar_inside_native_bracket(self):
        h = BallisticHost(); h.update(); h.response()
        for index, altitude in enumerate((100.2, 98, 110, 95, 100), 2):
            old_plane = h.get('F22_AG_BOMB_REQUEST_GROUND_LEVEL')
            h.step(refresh=dict(sequence=index, altitude=altitude))
            self.assertEqual(h.get('F22_AG_SOLUTION_VALID'), 1, altitude)
            self.assertAlmostEqual(h.get('F22_AG_SOLUTION_IMPACT_U'), altitude)
            self.assertAlmostEqual(h.get('F22_AG_SOLUTION_IMPACT_N'), 2000-(altitude-old_plane)*.4)
            self.assertEqual(h.get('F22_AG_SOLUTION_TARGET_U'), altitude)
            self.assertEqual(h.get('F22_AG_LAR_ESTIMATED'), 1)
            self.assertAlmostEqual(h.get('F22_AG_SOLUTION_TIME'), h.state.time-.05)

    def test_bracket_boundary_is_usable_but_extrapolation_is_rejected(self):
        for delta in (-50, 50, -50.001, 50.001):
            h = BallisticHost(); h.update(); h.response()
            h.step(refresh=dict(sequence=2, altitude=100+delta))
            self.assertEqual(h.get('F22_AG_SOLUTION_VALID'), int(abs(delta) <= 50), delta)

    def test_unguided_uses_actual_terrain_path_without_height_interpolation(self):
        h = BallisticHost()
        h.seed(dict(F22_AG_GUIDED_SELECTED=0, F22_AG_WEAPON_TYPE3=9))
        h.update(); h.response()
        h.seed({'F22_AG_BOMB_HEIGHT_ENVELOPE_VALID':0})
        h.step(refresh=dict(sequence=2, altitude=120, north=2200))
        self.assertEqual(h.get('F22_AG_SOLUTION_VALID'), 1)
        self.assertEqual(h.get('F22_AG_TERRAIN_PATH_VALID'), 1)
        self.assertEqual(h.get('F22_AG_LAR_ESTIMATED'), 0)
        self.assertAlmostEqual(h.get('F22_AG_SOLUTION_IMPACT_U'), 100, delta=.01)
        h.seed({'F22_AG_BOMB_TRAJECTORY_READY':0})
        h.step(refresh=dict(sequence=3, altitude=130))
        self.assertEqual(h.get('F22_AG_SOLUTION_VALID'), 0)

    def test_bad_envelope_and_torn_response_withdraw_solution(self):
        for field,value in (('HEIGHT_ENVELOPE_VALID',0), ('HEIGHT_ENVELOPE_SEQUENCE',0), ('LOW_N',float('nan')),
                            ('HIGH_T',float('inf')), ('LOW_U',101), ('LOW_U',-100),
                            ('HIGH_T',11), ('LOW_T',9)):
            h = BallisticHost(); h.update(); h.response()
            h.seed({'F22_AG_BOMB_'+field:value})
            h.step(refresh=dict(sequence=2, altitude=101))
            self.assertEqual(h.get('F22_AG_SOLUTION_VALID'), 0, field)
        h = BallisticHost(); h.update(); h.response()
        h.execute('package.loaded.terrain.GetHeight=function() '
                  'local p=get_param_handle("F22_AG_BOMB_RESPONSE_SEQUENCE");p:set(p:get()+1);return 100 end')
        h.step()
        self.assertEqual(h.get('F22_AG_SOLUTION_VALID'), 0)

    def test_vacuum_oracle_quantifies_estimated_plane_interpolation_error(self):
        import math
        h = Host(); module = h.load('Systems/AG_Ballistic_Height.lua')
        maximum = 0
        for height in (300, 1000, 6000, 13716):
            fall = math.sqrt(2*height/9.81)
            middle = h.lua.table_from(dict(n=300*fall, u=100, e=0))
            h.seed({'F22_AG_BOMB_HEIGHT_ENVELOPE_VALID':1,
                    'F22_AG_BOMB_HEIGHT_ENVELOPE_SEQUENCE':7, 'F22_AG_BOMB_RESPONSE_SEQUENCE':7})
            for name, offset in (('LOW',-50), ('HIGH',50)):
                time = math.sqrt(2*(height-offset)/9.81)
                h.seed({'F22_AG_BOMB_'+name+'_'+axis:value for axis,value in
                       dict(N=300*time, U=100+offset, E=0, T=time).items()})
            for offset in range(-50, 51):
                point, _ = module.adjust(h.get, middle, fall, 100, 100+offset)
                maximum = max(maximum, abs(point.n-300*math.sqrt(2*(height-offset)/9.81)))
        self.assertLess(maximum, 2.9)  # Independent vacuum oracle, not native drag accuracy.


if __name__ == '__main__':
    unittest.main()
