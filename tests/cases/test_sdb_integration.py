"""SDB registration, coordinate owners, rack inventory and release contracts.

Explicit Lua/native ports are offline evidence, not DCS flight qualification.
"""
import unittest
from lupa.lua51 import LuaRuntime
from host import Host, ROOT
from weapon_ports import WeaponHost
from test_radar_target_handoff import radar_packet, read_target
from navigation_ports import avionics_sensors, seed_physical

SDB = '{F22_BRU61_4X_GBU39}'


class SdbCockpit:
    def __init__(self):
        h = self.h = WeaponHost()
        avionics_sensors(h)
        seed_physical(h, clock=h.state.time)
        h.sensor('getSelfCoordinates', (0, 6100, 0))
        h.navigation_alt = 6100
        h.execute('function get_aircraft_draw_argument_value(n)return draw[n]or 0 end;'
                  'function set_aircraft_draw_argument_value(n,v)draw[n]=v end')
        h.execute('''
package.loaded.terrain={GetHeight=function() return 100 end,
 convertLatLonToMeters=function(lat,lon) return (lat-40)*60000,(lon+105)*60000 end,
 convertMetersToLatLon=function(n,e) return 40+n/60000,-105+e/60000 end}
payload={}
for _,station in ipairs({4,6}) do
 payload[station]={count=4,CLSID='{F22_BRU61_4X_GBU39}',
  weapon={level1=4,level2=5,level3=36,level4=902}}
end
''')
        h.load('Systems/Weapon_System.lua')
        h.env.post_initialize()
        h.command(10800, 7)
        h.command(10007, 1)
        for _ in range(20):
            h.tick()
        self.weapon_update, self.weapon_command = h.env.update, h.env.SetCommand
        radar_packet(h, now=h.state.time, logical=0, valid=0, commit=2)
        h.load('Systems/AG_Mark_System.lua')
        h.env.post_initialize()
        self.mark_update, self.mark_command = h.env.update, h.env.SetCommand
        h.env.update, h.env.SetCommand = self.weapon_update, self.weapon_command

    def waypoint(self, north=30000, east=600):
        h = self.h
        h.seed(dict(F22_NAV_TARGET_REQUEST_VALID=1, F22_NAV_TARGET_REQUEST_SEQUENCE=1,
                    F22_NAV_TARGET_REQUEST_N=north, F22_NAV_TARGET_REQUEST_E=east))
        self.mark_command(10843, 1)
        self.mark_command(10843, 0)
        self.mark_update()
        h.tick()

    def tick(self, cache=True):
        h = self.h
        self.mark_update()
        station = h.get('F22_WEAPON_STATION')
        h.seed(dict(F22_AG_SOLUTION_VALID=1, F22_AG_SOLUTION_SCHEMA=2,
                    F22_AG_SOLUTION_TIME=h.state.time, F22_AG_SOLUTION_STATION=station,
                    F22_AG_SOLUTION_SEQUENCE=11, F22_AG_AUTO_RELEASE=1,
                    F22_AG_GUIDANCE_BACKEND_READY=1, F22_AG_GUIDANCE_CACHE_VALID=int(cache),
                    F22_AG_GUIDANCE_CACHE_TIME=h.state.time,
                    F22_AG_GUIDANCE_CACHE_STATION=station,
                    F22_AG_GUIDANCE_CACHE_SOLUTION_SEQUENCE=11))
        for field in ('SOURCE', 'SEQUENCE', 'N', 'U', 'E'):
            h.seed({'F22_AG_GUIDANCE_CACHE_TARGET_'+field: h.get('F22_AG_DELIVERY_TARGET_'+field)})
        h.tick()


class SdbIntegration(unittest.TestCase):
    def test_actual_weapon_and_rack_register_without_replacing_other_mod_ids(self):
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.execute('''
CAT_BOMBS=1;wsType_Weapon=4;wsType_Bomb=5;wsType_Bomb_Guided=36;wsType_Container=32;WSTYPE_PLACEHOLDER=1000000
function _(s)return s end
function simple_warhead(m)return {explosive=m}end
function declare_weapon(w)weapon=w;w.wsTypeOfWeapon[4]=902 end
function declare_loadout(l)rack=l end
''')
        lua.execute((ROOT/'Weapons/GBU_39.lua').read_text())
        w, r = lua.globals().weapon, lua.globals().rack
        self.assertEqual((w.name, w.type, w.scheme), ('F22_GBU39', 6, 'bomb_jdam'))
        self.assertEqual((w.wsTypeOfWeapon[2], w.wsTypeOfWeapon[3]), (5, 36))
        self.assertEqual((r.CLSID, r.Count, r.wsTypeOfWeapon[4]), (SDB, 4, 902))
        # The host chooses bomb vs missile launch using the rack, not its contents.
        # DCS 2.9.31 rejected the original 4/4/32 rack with count unchanged.
        self.assertEqual(tuple(r.attribute[i] for i in (1, 2, 3)), (4, 5, 32))
        self.assertAlmostEqual(r.Weight, 4*w.mass+r.Weight_Empty)
        self.assertAlmostEqual(w.mass, w.fm.mass)
        self.assertLess(w.warhead.explosive, w.mass)
        self.assertEqual(len(r.Elements), 5)
        self.assertTrue(r.Elements[1].IsAdapter)
        for _, element in r.Elements.items():
            self.assertTrue((ROOT/'Shapes'/(element.ShapeName+'.edm')).exists())

    def test_every_preset_obeys_actual_station_catalogue_and_exclusions(self):
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.execute('''
wsType_Air=1;wsType_Airplane=1;wsType_Fighter=1;WSTYPE_PLACEHOLDER=1000000
current_mod_path='port';function _(s)return s end
function pylon(n,k,x,y,z,properties,options)return {number=n,options=options}end
function gun_mount()return {}end;function aircraft_task()return {}end
function add_aircraft(a)aircraft=a end
CAP=1;Escort=2;FighterSweep=3;Intercept=4;Reconnaissance=5;GroundAttack=6
''')
        lua.globals().current_mod_path = ROOT.as_posix()
        lua.execute((ROOT/'F-22A.lua').read_text())
        stations = {p.number: {r.CLSID:r for _, r in p.options.items()}
                    for _, p in lua.globals().aircraft.Pylons.items()}
        self.assertEqual([n for n, rows in stations.items() if SDB in rows], [5, 7])
        payloads = lua.execute((ROOT/'UnitPayloads/F-22A.lua').read_text()).payloads
        self.assertEqual(len(payloads), 20)
        for index in range(1, 21):
            p = payloads[index]
            assigned = {r.num:r.CLSID for _, r in p.pylons.items()}
            self.assertEqual(len(assigned), len(p.pylons))
            for station, clsid in assigned.items():
                if clsid == '<CLEAN>':
                    continue
                self.assertIn(clsid, stations[station], p.name)
                r = stations[station][clsid]
                for _, rule in (r.forbidden.items() if r.forbidden else []):
                    self.assertNotIn(assigned.get(rule.station), list(rule.loadout.values()), p.name)
            if index >= 19:
                self.assertEqual(sum(v == SDB for v in assigned.values()), 2)
                self.assertEqual(len([v for v in assigned.values() if '40EF17B7' in v]), 2)

    def test_waypoint_designation_and_rack_inventory_reach_weapon_and_geo_readback(self):
        c = SdbCockpit(); h = c.h
        c.waypoint()
        point = read_target(h, delivery=True)
        self.assertEqual((point.n, point.u, point.e, point.source), (30000, 100, 600, 3))
        self.assertEqual(h.get('F22_SMS_AVAILABLE'), 8)
        self.assertEqual(h.get('F22_SMS_RACK_COUNT'), 2)
        self.assertEqual(h.get('F22_SMS_STATION_LOAD'), 4)
        self.assertEqual(h.get('F22_SMS_LABEL'), 16)
        self.assertEqual(h.get('F22_AG_GUIDANCE_PROFILE'), 2)
        self.assertEqual(h.get('F22_SMS_TARGET_LAT_TEXT'), 'N40 30.000')
        self.assertEqual(h.get('F22_SMS_TARGET_LON_TEXT'), 'W104 59.400')
        self.assertEqual(h.get('F22_SMS_TARGET_GEO_VALID'), 1)
        h.command(10808, 1)
        self.assertEqual(h.get('HUD_AG_SUBMODE'), 3)  # SDB does not enter CCIP.

    def test_radar_capture_survives_source_reset_as_stored_coordinate(self):
        c = SdbCockpit(); h = c.h
        radar_packet(h, now=h.state.time, sample=h.state.time, kind=3)
        c.mark_update(); h.tick(); h.command(10987, 1)
        p = read_target(h, delivery=True)
        self.assertEqual((p.source, p.delivery_source, p.kind, p.epoch), (4, 2, 0, 0))
        h.seed({'F22_AG_NATIVE_SOURCE_EPOCH': 8})
        c.mark_update(); h.tick()
        self.assertIsNotNone(read_target(h, delivery=True))
        self.assertEqual(h.get('F22_SMS_TARGET_GEO_VALID'), 1)
        self.assertEqual(h.env.launches, 0)

    def test_racks_retain_independent_assigned_coordinates(self):
        c = SdbCockpit(); h = c.h; c.waypoint(30000, 600)
        h.command(10987, 1)
        h.command(10804, 1); h.tick()
        self.assertEqual(h.get('F22_SMS_TARGET_STATION'), 6)
        h.seed({'F22_NAV_TARGET_REQUEST_SEQUENCE':2, 'F22_NAV_TARGET_REQUEST_N':31000,
                'F22_NAV_TARGET_REQUEST_E':900})
        c.mark_command(10843, 1); c.mark_command(10843, 0); c.mark_update(); h.tick()
        h.command(10987, 0); h.command(10987, 1)
        self.assertEqual(read_target(h, delivery=True).n, 31000)
        h.command(10804, 0); h.command(10804, 1); h.tick()
        self.assertEqual(h.get('F22_SMS_TARGET_STATION'), 4)
        self.assertEqual(read_target(h, delivery=True).n, 30000)

    def test_entered_lat_lon_pass_actual_ufc_nav_mark_and_weapon_owners(self):
        c = SdbCockpit(); h = c.h
        h.execute('function get_mission_route()return {{x=0,y=0,alt=1000},'
                  '{x=1000,y=0,alt=100,name="TARGET"}}end')
        h.load('Systems/Navigation_System.lua'); h.env.post_initialize()
        nav_command = h.env.SetCommand
        def send(owner, command, value):
            if owner == 'NAV_SYSTEM': nav_command(command, value)
        h.env.send_entry = send
        h.env.dispatch_action = lambda owner, cmd, value: c.mark_command(cmd, value) \
            if owner == h.env.devices.AG_MARK_SYSTEM else None
        h.seed(dict(HUD_WP_INDEX=2, F22_NAV_FIX_LAT=0, F22_NAV_FIX_LON=0,
                    F22_NAV_FIX_ALT_FT=0, F22_NAV_FIX_GEO_VALID=0, F22_NAV_MARK_ACTIVE=0))
        h.execute("ui=dofile(LockOn_Options.script_path..'Systems/UFC_Controller.lua').new("
                  "function(k)return get_param_handle(k):get()end,"
                  "function(k,v)get_param_handle(k):set(v)end,send_entry,get_base_data());ui:open('STPT',true)")
        # Real numeric-entry owner uses DDMM.MMM / DDDMM.MMM and explicit hemisphere.
        h.execute("ui:option(2);for _,v in ipairs({4,0,3,0,0,0,0})do ui:digit(v)end;ui:option(2)")
        h.execute("ui:option(3);ui:option(5);for _,v in ipairs({1,0,4,5,9,4,0,0})do ui:digit(v)end;ui:option(3);ui:update(.01)")
        self.assertEqual(h.get('F22_NAV_EDIT_STATUS'), 'STPT STORED')
        nav_command(10841, 1)
        c.mark_update()
        h.env.SetCommand, h.env.update = c.weapon_command, c.weapon_update
        h.tick()
        p = read_target(h, delivery=True)
        self.assertAlmostEqual(p.n, 30000)
        self.assertAlmostEqual(p.e, 600)
        self.assertEqual(p.source, 3)

    def test_eight_bomb_program_advances_on_native_events_across_both_racks(self):
        c = SdbCockpit(); h = c.h; c.waypoint()
        h.seed({'F22_SMS_PROGRAM_PAGE': 1})
        h.command(10975, 1); h.command(10977, 8); h.command(10979, 1)
        self.assertEqual(h.get('F22_SMS_QUANTITY'), 8)
        h.command(10803, 1)
        stations = []
        for sequence in range(1, 9):
            for _ in range(80):
                c.tick()
                if h.env.launches == sequence: break
            self.assertEqual(h.env.launches, sequence)
            station = h.env.launched_station; stations.append(station)
            h.shot(sequence=sequence, station=station, kind=902, identity=70+sequence)
            h.env.payload[station].count -= 1
            c.tick()
        for _ in range(30): c.tick()
        self.assertEqual(h.env.launches, 8)
        self.assertEqual(sorted(stations), [4]*4+[6]*4)
        self.assertEqual(h.get('F22_AG_RELEASE_SEQUENCE'), 8)
        self.assertEqual(h.get('F22_SMS_AVAILABLE'), 0)

    def test_missing_guidance_cache_never_launches_even_with_release_cue(self):
        c = SdbCockpit(); h = c.h; c.waypoint(); h.command(10803, 1)
        for _ in range(50): c.tick(cache=False)
        self.assertEqual(h.env.launches, 0)

    def test_main_bay_clearance_survives_button_up_and_acknowledgement(self):
        c = SdbCockpit(); h = c.h; c.waypoint(); h.command(10803, 1)
        for _ in range(80):
            c.tick()
            if h.env.launches: break
        self.assertEqual(h.env.launches, 1)
        station = h.env.launched_station
        h.command(10803, 0)
        # Protect separation before the native acknowledgement arrives.
        for _ in range(5):
            c.tick()
            self.assertEqual(h.get('BAY_C_ARG'), 1)
        h.shot(station=station, kind=902)
        h.env.payload[station].count -= 1
        c.tick()
        # Late shot reconciles history without reactivating cancelled consent.
        self.assertEqual(h.get('F22_AG_RELEASE_SEQUENCE'), 0)
        # Master-safe must not slam doors onto an already ejected bomb.
        h.command(10007, 0)
        for _ in range(70):
            c.tick()
            self.assertEqual(h.get('BAY_C_ARG'), 1)
        for _ in range(40): c.tick()
        self.assertEqual(h.get('BAY_C_ARG'), 0)
        self.assertEqual(h.env.launches, 1)

    def test_uncertain_launch_keeps_bay_open_but_never_retries(self):
        c = SdbCockpit(); h = c.h; c.waypoint()
        h.env.launch_state = 'throw'
        h.command(10803, 1)
        for _ in range(80):
            c.tick()
            if h.env.launches: break
        self.assertEqual(h.env.launches, 1)
        h.command(10803, 0)
        for _ in range(60):
            c.tick()
            self.assertEqual(h.get('BAY_C_ARG'), 1)
        for _ in range(60): c.tick()
        self.assertEqual(h.get('BAY_C_ARG'), 0)
        self.assertEqual(h.get('F22_AG_RELEASE_SEQUENCE'), 0)
        self.assertEqual(h.env.launches, 1)

    def test_completed_single_bomb_program_holds_then_closes_main_bay(self):
        c = SdbCockpit(); h = c.h; c.waypoint(); h.command(10803, 1)
        for _ in range(80):
            c.tick()
            if h.env.launches: break
        self.assertEqual(h.env.launches, 1)
        station = h.env.launched_station
        h.shot(station=station, kind=902)
        h.env.payload[station].count -= 1
        c.tick()
        self.assertEqual(h.get('F22_AG_RELEASE_SEQUENCE'), 1)
        for _ in range(70):
            c.tick()
            self.assertEqual(h.get('BAY_C_ARG'), 1)
        for _ in range(40): c.tick()
        self.assertEqual(h.get('BAY_C_ARG'), 0)
        self.assertEqual(h.env.launches, 1)

    def test_ballistic_owner_routes_sdb_to_glide_envelope_after_matching_native_response(self):
        c = SdbCockpit(); h = c.h; c.waypoint()
        h.seed(dict(EFM_HUD_VALID=1, EFM_HUD_VN=250, EFM_HUD_VU=0,
                    EFM_HUD_VE=0, F22_AG_BOMB_ASYNC_SUPPORTED=2))
        h.load('Systems/AG_Ballistic_Computer.lua'); h.env.post_initialize(); h.update()
        request = h.get('F22_AG_BOMB_REQUEST_SEQUENCE')
        stamp = h.get('F22_AG_BOMB_REQUEST_TIME')
        self.assertEqual(h.get('F22_AG_BOMB_REQUEST_VALID'), 1)
        self.assertEqual(h.get('F22_AG_BOMB_REQUEST_TYPE4'), 902)
        h.state.time += .05
        c.mark_update()
        c.weapon_update()
        h.seed(dict(F22_AG_BOMB_RESPONSE_SEQUENCE=request, F22_AG_BOMB_RESULT_TIME=h.state.time,
                    F22_AG_BOMB_NATIVE_VALID=1, F22_AG_BOMB_RESPONSE_SCHEMA=2,
                    F22_AG_BOMB_RESPONSE_STATION=4, F22_AG_BOMB_RESPONSE_TYPE3=36,
                    F22_AG_BOMB_RESPONSE_TYPE4=902, F22_AG_BOMB_RESPONSE_REQUEST_TIME=stamp,
                    F22_AG_BOMB_IMPACT_N=5000, F22_AG_BOMB_IMPACT_U=100,
                    F22_AG_BOMB_IMPACT_E=0, F22_AG_BOMB_FALL_TIME=35))
        h.update()
        self.assertEqual(h.get('F22_AG_SOLUTION_VALID'), 1)
        self.assertEqual(h.get('F22_AG_LAR_READY'), 1)
        self.assertGreater(h.get('F22_AG_LAR_MAX_M'), 24140)
        self.assertEqual(h.get('F22_AG_AUTO_RELEASE'), 1)
        h.seed({'F22_AG_GUIDANCE_PROFILE': 1})  # Same geometry is outside the JDAM envelope.
        h.state.time += .05
        c.mark_update(); c.weapon_update()
        h.seed({'F22_AG_GUIDANCE_PROFILE': 1,
                'F22_AG_BOMB_RESPONSE_SEQUENCE':h.get('F22_AG_BOMB_REQUEST_SEQUENCE'),
                'F22_AG_BOMB_RESPONSE_REQUEST_TIME':h.get('F22_AG_BOMB_REQUEST_TIME'),
                'F22_AG_BOMB_RESULT_TIME':h.state.time})
        h.update()
        self.assertEqual(h.get('F22_AG_LAR_READY'), 0)

    def test_rearm_cancels_held_rack_release_and_requires_new_consent(self):
        c = SdbCockpit(); h = c.h; c.waypoint()
        h.command(10987, 1); h.command(10803, 1)
        h.env.CockpitEvent('WeaponRearmFirstStep', None)
        h.env.CockpitEvent('WeaponRearmComplete', None)
        for _ in range(40): c.tick()
        self.assertEqual(h.env.launches, 0)
        self.assertEqual(h.get('F22_AG_RELEASE_CONSENT'), 0)
        self.assertEqual(h.get('F22_SMS_STATION_04_TARGET_VALID'), 0)

    def test_sdb_envelope_is_distinct_from_jdam_and_rejects_invalid_geometry(self):
        h = Host(); d = h.load('Systems/SDB_Delivery.lua')
        own = h.lua.table_from(dict(n=0,u=6100,e=0))
        target = h.lua.table_from(dict(n=30000,u=100,e=0))
        s = d.guided(own, target, 250, 0, 0)
        self.assertTrue(s.ready); self.assertTrue(s.estimated)
        for n, u, e in [(-30000,100,0), (30000,100,40000), (90000,100,0), (30000,6000,0)]:
            s = d.guided(own, h.lua.table_from(dict(n=n,u=u,e=e)), 250, 0, 0)
            self.assertFalse(s.ready)
        for speed in [float('nan'), float('inf'), 0]:
            self.assertIsNone(d.guided(own, target, speed, 0, 0))

    def test_target_page_routes_coordinate_entry_and_waypoint_designation(self):
        h = Host(); h.seed({'HUD_MODE':7, 'HUD_AG_SUBMODE':3})
        module = h.load('Systems/MFD_Controls.lua')
        controls = module.for_page(6, 3, h.get)
        self.assertEqual((controls[6].device, controls[6].command), ('ICP_SYSTEM', 11124))
        self.assertEqual((controls[7].device, controls[7].command), ('NAV_SYSTEM', 10841))

    def test_rack_requires_actual_bomb_type_and_bounded_native_quantity(self):
        h = Host(); caps = h.load('Systems/Store_Capabilities.lua')
        for count, level2, level3, type4 in [(5,5,36,902), (4,4,32,902), (4,5,9,902), (4,5,36,0)]:
            descriptor = h.lua.table_from(dict(count=count, CLSID=SDB,
                weapon=h.lua.table_from(dict(level1=4,level2=level2,level3=level3,level4=type4))))
            self.assertFalse(caps.describe(descriptor).supported)


if __name__ == '__main__':
    unittest.main()
