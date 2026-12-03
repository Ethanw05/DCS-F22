"""PP entry/import through the actual Stores owner and native target reader."""
import unittest
import tempfile
from pathlib import Path
from host import Host
from weapon_ports import WeaponHost
from test_jdam_handoff import native_target
from test_radar_target_handoff import guided_handoff, radar_packet


class MissionCockpit:
    def __init__(self):
        h = self.h = WeaponHost(terrain=True)
        h.execute("payload[2]={count=2,CLSID='{GBU_32_V_2B}',"
                  "weapon={level1=4,level2=5,level3=36,level4=901}}")
        for _ in range(20): h.tick()
        h.command(10809, 1)
        h.seed({'F22_SMS_PROGRAM_PAGE': 1, 'HUD_AG_TARGET_VALID': 0})
        h.tick()
        self.ui = h.load('Systems/UFC_Controller.lua').new(h.get, self.put, self.send, None)
        self.ui.open(self.ui, 'PP', True)

    def put(self, key, value): self.h.seed({key: value})
    def send(self, owner, command, value): self.h.command(command, value)
    def field(self, option, digits):
        self.ui.option(self.ui, option)
        for digit in digits: self.ui.digit(self.ui, int(digit))
        self.ui.option(self.ui, option)

    def save(self): self.ui.option(self.ui, 5)


class StoredCoordinates(unittest.TestCase):
    def test_keypad_entry_is_atomic_and_reaches_native_without_designation(self):
        c = MissionCockpit(); h = c.h
        c.field(2, '4200000'); c.field(3, '04300000')
        c.save()
        self.assertEqual(h.get('F22_SMS_TARGET_VALID'), 0)
        self.assertEqual(c.ui.status, 'ENTER LAT LON ELEV')
        c.field(4, '0')  # Explicit zero is a valid MSL elevation.
        c.save()
        self.assertEqual(h.get('F22_ENTRY_STORES_RESULT'), 1)
        self.assertEqual(h.get('HUD_AG_TARGET_VALID'), 0)
        self.assertEqual(h.get('F22_SMS_MISSION_MODE'), 2)
        self.assertEqual((h.get('F22_SMS_TARGET_N'), h.get('F22_SMS_TARGET_U'), h.get('F22_SMS_TARGET_E')),
                         (42000, 0, 43000))
        self.assertEqual(c.ui.status, 'ENTERED')
        self.assertEqual(native_target(h), (1, 42000, 0, 43000))
        # The new stored source cannot masquerade as a legacy live packet.
        h.seed({'F22_AG_DELIVERY_TARGET_PACKET_SCHEMA': 1})
        self.assertEqual(native_target(h)[0], 0)

    def test_erase_empty_slots_and_mode_switch_have_distinct_effects(self):
        c = MissionCockpit(); h = c.h
        for option, digits in ((2,'4200000'), (3,'04300000'), (4,'100')): c.field(option,digits)
        c.save()
        revision = h.get('F22_SMS_MISSION_REVISION')
        for _ in range(5): h.command(11121,1); h.command(11121,0)
        self.assertEqual(h.get('F22_SMS_MISSION_SLOT'), 6)
        self.assertEqual(h.get('F22_SMS_TARGET_VALID'), 0)
        h.command(11121,1); h.command(11121,0)
        self.assertEqual(h.get('F22_SMS_MISSION_REVISION'), revision)
        h.command(11122,1); h.command(11122,0)
        self.assertEqual(h.get('F22_SMS_MISSION_MODE'), 1)
        h.command(11122,1); h.command(11122,0)
        self.assertEqual(h.get('F22_SMS_TARGET_VALID'), 1)
        h.command(10988,1)
        self.assertEqual(h.get('F22_SMS_MISSION_MODE'), 2)
        self.assertEqual(h.get('F22_SMS_MISSION_REVISION'), 0)
        for _ in range(6): h.command(11121,1); h.command(11121,0)
        self.assertEqual(h.get('F22_SMS_TARGET_VALID'), 0)

    def test_saved_moving_observation_survives_expiry_and_radar_epoch_change(self):
        h, marker = guided_handoff(kind=1)
        before = native_target(h)
        h.tick(seconds=8)
        radar_packet(h, now=h.state.time, epoch=8, valid=0, commit=6)
        marker(); h.tick()
        self.assertEqual(native_target(h), before)
        self.assertEqual(before, (1, 2000, 100, 300))

    def test_import_validates_entire_file_and_preserves_explicit_elevation(self):
        c = MissionCockpit(); h = c.h
        module = h.load('Systems/Stores_Coordinates.lua')
        terrain = h.env.package.loaded.terrain
        header = 'F22_PP,1\nstation,slot,latitude,longitude,elevation_m,datum\n'
        records = module.parse(header+'3,6,-42,43,-10,MSL\n', terrain)
        self.assertEqual((records[1].station, records[1].slot, records[1].point.u), (2,6,-10))
        for row in ('3,7,42,43,0,MSL', '3,1,91,43,0,MSL', '3,1,42,43,0,HAE',
                    '3,1,42,43,nan,MSL', '3,1,42,43,20001,MSL', '0,1,42,43,0,MSL'):
            result = module.parse(header+row, terrain)
            self.assertIsNone(result[0], row)
        result = module.parse(header+'3,1,42,43,0,MSL\n3,1,42,44,0,MSL', terrain)
        self.assertIsNone(result[0])

    def test_explicit_route_preplan_uses_ground_not_aircraft_planned_altitude(self):
        h=Host(); module=h.load('Systems/Stores_Coordinates.lua')
        route=h.lua.table_from([h.lua.table_from({'x':1000,'y':2000,'alt':7000})])
        h.execute("terrain={GetHeight=function(n,e)return 125 end,"
                  "convertMetersToLatLon=function(n,e)return n/1000,e/1000 end}")
        point=module.route_point(1,route,h.env.terrain)
        self.assertEqual((point.n,point.e,point.u),(1000,2000,125))
        route[1].x=9000
        self.assertEqual(point.n,1000)
        self.assertIsNone(module.route_point(0,route,h.env.terrain)[0])
        self.assertIsNone(module.route_point(2,route,h.env.terrain)[0])
        h.execute("terrain.GetHeight=function()return 0/0 end")
        self.assertIsNone(module.route_point(1,route,h.env.terrain)[0])

    def test_changed_station_revision_or_power_rejects_delayed_commit(self):
        for key, value in (('STATION',4), ('GENERATION',999), ('REVISION',999), ('SLOT',6)):
            c = MissionCockpit(); h = c.h
            for option, digits in ((2,'4200000'), (3,'04300000'), (4,'100')): c.field(option,digits)
            # Interpose at the transport boundary, after the draft was published.
            c.ui = h.load('Systems/UFC_Controller.lua').new(h.get, c.put,
                lambda owner, command, sequence: (h.seed({'F22_PP_ENTRY_'+key:value}), h.command(command,sequence)), None)
            c.ui.open(c.ui,'PP',True)
            for option, digits in ((2,'4200000'), (3,'04300000'), (4,'100')): c.field(option,digits)
            c.save()
            self.assertEqual(h.get('F22_ENTRY_STORES_RESULT'), 2, key)
            self.assertEqual(h.get('F22_SMS_MISSION_REVISION'), 0, key)

    def test_power_loss_discards_uncommitted_editor(self):
        c = MissionCockpit(); c.field(2,'4200000')
        c.h.seed({'MAIN_POWER':0}); c.ui.update(c.ui, .01)
        self.assertEqual(c.ui.page, '')
        self.assertEqual(c.h.get('F22_SMS_MISSION_REVISION'), 0)

    def test_actual_icp_routes_pp_editor_to_stores_owner(self):
        c = MissionCockpit(); h = c.h
        weapon_command, dispatch = h.env.SetCommand, h.env.dispatch_action
        h.env.dispatch_action = lambda owner, command, value: (
            weapon_command(command, value) if owner == h.env.devices.WEAPON_SYSTEM
            else dispatch(owner, command, value))
        h.load('Systems/ICP_System.lua'); h.env.post_initialize()
        def click(command):
            h.env.SetCommand(command,1); h.env.SetCommand(command,0); h.update()
        click(11124)
        self.assertEqual(h.get('F22_UFC_PAGE'),'PP')
        for option,digits in ((2,'4200000'),(3,'04300000'),(4,'100')):
            click(3007+option)
            for digit in digits: click(3027 if digit == '0' else 3016+int(digit))
            click(3007+option)
        click(3012)
        self.assertEqual(h.get('F22_ENTRY_STORES_RESULT'),1)
        self.assertEqual(native_target(h),(1,42000,30.48,43000))

    def test_rearm_retains_pp_memory_without_implicit_reassignment(self):
        c = MissionCockpit(); h = c.h
        stores = h.load('Systems/AG_Stores.lua').new()
        h.env.stores = stores
        h.execute("stores:refresh({[2]={count=1,CLSID='{GBU_32_V_2B}',"
                  "weapon={level1=4,level2=5,level3=36,level4=901}}});"
                  "assert(stores:capture_target(2,{n=100,u=0,e=200}));stores:service(false);stores:service(true)")
        self.assertEqual(stores.mission_mode(stores,2),2)
        self.assertIsNotNone(stores.mission(stores,2,1))
        self.assertIsNone(stores.target(stores,2))
        self.assertTrue(stores.select_mission(stores,2,1))
        self.assertIsNotNone(stores.target(stores,2))

    def test_file_cartridge_load_reaches_native_and_failed_reload_preserves_bank(self):
        c = MissionCockpit(); h = c.h
        header = 'F22_PP,1\nstation,slot,latitude,longitude,elevation_m,datum\n'
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)/'Config/F22/mission-001.csv'
            path.parent.mkdir(parents=True)
            path.write_text(header+'3,6,42,43,125,MSL\n', encoding='ascii')
            h.env.cartridge_dir = Path(directory).as_posix()+'/'
            h.execute('package.loaded.lfs={writedir=function()return cartridge_dir end}')
            h.command(11123,1); h.command(11123,0); h.tick()
            self.assertEqual(h.get('F22_SMS_CARTRIDGE_STATUS'), 'LOADED 1')
            self.assertEqual(h.get('F22_SMS_MISSION_SLOT'), 6)
            self.assertEqual(native_target(h), (1,42000,125,43000))
            revision = h.get('F22_SMS_MISSION_REVISION')
            path.write_text(header+'3,6,42,43,125,MSL\n3,7,42,43,125,MSL\n', encoding='ascii')
            h.command(11123,1); h.command(11123,0); h.tick()
            self.assertEqual(h.get('F22_SMS_MISSION_REVISION'), revision)
            self.assertEqual(native_target(h), (1,42000,125,43000))
            self.assertEqual(h.get('F22_SMS_CARTRIDGE_STATUS'), 'ROW 4')

    def test_mission_route_preload_assigns_pp_without_live_designation(self):
        c=MissionCockpit(); h=c.h
        h.execute("function get_aircraft_property(name) return name=='F22_PP_ROUTE_POINT' and 2 or 0 end;"
                  "function get_mission_route()return {{x=0,y=0,alt=570},{x=42000,y=43000,alt=7000}}end")
        h.command(11123,1); h.command(11123,0); h.tick()
        self.assertEqual(h.get('F22_SMS_CARTRIDGE_STATUS'),'LOADED 1')
        self.assertEqual(h.get('F22_SMS_MISSION_MODE'),2)
        self.assertEqual(h.get('HUD_AG_TARGET_VALID'),0)
        self.assertEqual(native_target(h),(1,42000,100,43000))
        h.execute("function get_mission_route()return {{x=0,y=0,alt=0},{x=9000,y=1000,alt=8000}}end")
        h.tick()
        self.assertEqual(native_target(h),(1,42000,100,43000))


if __name__ == '__main__': unittest.main()
