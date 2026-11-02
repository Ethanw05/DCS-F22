"""Pilot hat workflow through actual Lua owners and public input profiles."""
import unittest

from host import Host, ROOT
from weapon_ports import WeaponHost
from test_radar_source_contract import system_host, current_frame


def ground_host():
    h = Host()
    h.state.time = 10
    h.execute('''
ground=dofile(LockOn_Options.script_path..'Systems/AG_Radar_System.lua').new(
 function(k)return get_param_handle(k):get()end,
 function(k,v)get_param_handle(k):set(v)end,function()end)
ground.terrain={GetHeight=function()return 0 end}
pose={north=0,altitude=1000,east=0,heading=0,pitch=0,roll=0,time=10}
''')
    h.seed(dict(F22_AG_NATIVE_SCHEMA=1, F22_AG_NATIVE_SEQUENCE=2,
        F22_AG_NATIVE_SOURCE_EPOCH=1, F22_AG_GMT_READY=1, F22_AG_GMT_COUNT=0,
        F22_AG_RADAR_NATIVE_READY=1, F22_AG_VIDEO_SOURCE_PRESENT=0,
        F22_AESA_SEQUENCE=2, F22_AESA_GENERATION=1, F22_AESA_TIME=10,
        F22_AESA_READY=1, F22_AESA_SURFACE_DISCOVERY_SEQUENCE=0,
        F22_AESA_SURFACE_DISCOVERY_WORK=0))
    return h


def command(h, name):
    h.env.ground.command(h.env.ground, name, 1, True, 10)


def tick(h):
    mode = h.env.ground.model.mode
    h.seed(dict(F22_AG_GMT_LAST_TIME=10, F22_AG_NATIVE_MAP=int(mode == 1),
        F22_AG_NATIVE_SEA=int(mode in (4, 5)),
        F22_AG_NATIVE_SEQUENCE=h.get('F22_AG_NATIVE_SEQUENCE')+2))
    return h.env.ground.update(h.env.ground, h.env.pose, 10, 0, True, True)


def hat_host():
    h = system_host()
    current_frame(h, 10)
    h.update()
    h.execute('''
radar_command=SetCommand;radar_update=update
function dispatch_action(device,command,value)
 if device==4 and command==10800 then get_param_handle('HUD_MODE'):set(value)
 elseif device==14 then radar_command(command,value) end
end
''')
    h.load('Systems/Combat_System.lua')
    h.env.post_initialize()
    h.update()
    return h


def press(h, command_id):
    h.env.SetCommand(command_id, 16.375)
    h.env.SetCommand(command_id, 16.25)


class RadarHat(unittest.TestCase):
    def test_air_controls_cycle_once_per_press_on_every_display_focus(self):
        for focus in range(1, 6):
            h = hat_host()
            h.env.SetCommand(10742, focus)
            h.seed({f'F22_{panel}_FORMAT': 7 for panel in ('PMFD', 'LMFD', 'RMFD', 'CMFD')})
            for command_id, parameter, expected in (
                    (10743, 'F22_RADAR_RANGE_NM', [160, 210, 260, 5, 10, 20, 40, 80]),
                    (10744, 'F22_RADAR_SEARCH_HEIGHT_DEG', [40, 10, 20]),
                    (10745, 'F22_RADAR_SEARCH_WIDTH_DEG', [60, 30, 120]),
                    (10746, 'F22_RADAR_MODE_CODE', [3, 2, 3, 2])):
                for value in expected:
                    h.env.SetCommand(command_id, 16.375)
                    for _ in range(60):
                        h.env.SetCommand(command_id, 16.375)
                        h.update()
                    h.env.radar_update()
                    self.assertEqual(h.get(parameter), value, (focus, command_id))
                    h.env.SetCommand(command_id, 16.25)
                    h.env.radar_update()
                    self.assertEqual(h.get(parameter), value)

    def test_ground_search_is_only_map_gmt_and_height_has_no_effect(self):
        h = hat_host()
        press(h, 10747)
        self.assertEqual(h.get('HUD_MODE'), 7)
        h.env.radar_update()
        for mode in (2, 1, 2, 1):
            press(h, 10746)
            h.env.radar_update()
            self.assertEqual(h.get('F22_AG_MODE'), mode)
        for expected in (40, 80, 160, 5, 10, 20):
            press(h, 10743)
            h.env.radar_update()
            self.assertEqual(h.get('F22_AG_RADAR_RANGE_NM'), expected)
        for expected in (45, 20, 120, 90):
            press(h, 10745)
            h.env.radar_update()
            self.assertEqual(h.get('F22_AG_RADAR_WIDTH_DEG'), expected)
        press(h, 10744)
        h.env.radar_command(10623, 14.375)  # Existing direct HT binding also does nothing.
        h.env.radar_update()
        self.assertEqual(h.get('F22_AG_VIDEO_FROZEN'), 0)
        self.assertEqual(h.get('F22_RADAR_SEARCH_HEIGHT_DEG'), 20)

    def test_master_mode_toggle_and_direct_nav_use_weapon_owner(self):
        h = WeaponHost()
        h.execute('''
weapon_command=SetCommand;weapon_update=update
function dispatch_action(device,command,value)
 if device==4 then weapon_command(command,value) end
end
''')
        h.load('Systems/Combat_System.lua')
        h.env.post_initialize()
        press(h, 10721)  # The weapon fixture starts in A/G; begin in NAV.
        for command_id, mode in ((10728, 5), (10729, 3), (10730, 2)):
            press(h, 10747)
            self.assertEqual(h.get('HUD_MODE'), 7)
            press(h, command_id)
            self.assertEqual(h.get('HUD_MODE'), mode)
            h.env.SetCommand(10747, 16.375)
            for _ in range(60):
                h.env.SetCommand(10747, 16.375)
                h.update()
            self.assertEqual(h.get('HUD_MODE'), 7)
            h.env.SetCommand(10747, 16.25)
            press(h, 10747)
            self.assertEqual(h.get('HUD_MODE'), mode)
            for _ in range(2):
                press(h, 10721)
                self.assertEqual(h.get('HUD_MODE'), 1)
        self.assertEqual(h.env.launches, 0)

    def test_power_restoration_cannot_replay_held_hat(self):
        for command_id in range(10743, 10748):
            h = hat_host()
            h.seed({'MAIN_POWER': 0})
            h.env.SetCommand(command_id, 16.375)
            h.update()
            h.seed({'MAIN_POWER': 1})
            h.env.SetCommand(command_id, 16.375)
            h.update()
            h.env.radar_update()
            self.assertEqual(h.get('HUD_MODE'), 2)
            self.assertEqual(h.get('F22_RADAR_RANGE_NM'), 80)
            self.assertEqual(h.get('F22_RADAR_SEARCH_HEIGHT_DEG'), 20)
            self.assertEqual(h.get('F22_RADAR_SEARCH_WIDTH_DEG'), 120)
            self.assertEqual(h.get('F22_RADAR_MODE_CODE'), 2)
            h.env.SetCommand(command_id, 16.25)
            press(h, command_id)
            h.env.radar_update()
            expected = {10743: ('F22_RADAR_RANGE_NM', 160),
                        10744: ('F22_RADAR_SEARCH_HEIGHT_DEG', 40),
                        10745: ('F22_RADAR_SEARCH_WIDTH_DEG', 60),
                        10746: ('F22_RADAR_MODE_CODE', 3), 10747: ('HUD_MODE', 7)}
            parameter, value = expected[command_id]
            self.assertEqual(h.get(parameter), value)

    def test_ground_range_limits_and_acquisition_holds_remain_owned(self):
        h = ground_host()
        tick(h)
        for name, values in (('rws', [40, 80, 160, 5, 10, 20]),
                             ('tws', [40, 5, 10, 20])):
            command(h, name)
            for value in values:
                command(h, 'range_cycle')
                tick(h)
                self.assertEqual(h.get('F22_AG_RADAR_RANGE_NM'), value)
        command(h, 'designate_begin')
        tick(h)
        self.assertEqual(h.get('F22_AG_CURSOR_PREVIEW'), 1)
        for name in ('range_cycle', 'search_toggle', 'vertical_span'):
            command(h, name)
        tick(h)
        self.assertEqual(h.get('F22_AG_CURSOR_PREVIEW'), 1)
        self.assertEqual(h.get('F22_AG_RADAR_RANGE_NM'), 20)
        self.assertEqual(h.get('F22_AG_MODE'), 2)
        command(h, 'designate_end')
        tick(h)
        self.assertEqual(h.get('F22_AG_TRACK_REQUEST_ACTIVE'), 1)
        command(h, 'undesignate')
        command(h, 'silent')
        tick(h)
        self.assertEqual(h.get('F22_AG_VIDEO_FROZEN'), 1)
        command(h, 'vertical_span')
        tick(h)
        self.assertEqual(h.get('F22_AG_VIDEO_FROZEN'), 1)

    def test_vsr_range_cycle_wraps_velocity_scale_without_changing_range(self):
        h = Host()
        c = h.load('Systems/Radar_Computer.lua').new()
        c.velocity_view = h.load('Systems/Radar_Velocity_View.lua').new()
        c.command(c, 'vsr')
        for expected in (4, 1, 2, 3):
            c.command(c, 'range_cycle')
            self.assertEqual(c.velocity_view.index, expected)
            self.assertEqual(c.range_index, 5)

    def test_profiles_expose_unique_released_actions_and_no_ground_freeze_bezel(self):
        h = Host()
        h.execute('''
function profile(path)
 local next_id=20000
 local env={folder=path, _=function(s)return s end,
  external_profile=function()return {keyCommands={},axisCommands={}}end,
  ignore_features=function()end,
  join=function(a,b)for _,v in ipairs(b)do a[#a+1]=v end end}
 setmetatable(env,{__index=function(t,k)
  if k:match('^iCommand') then next_id=next_id+1;rawset(t,k,next_id);return next_id end
  return _G[k]
 end})
 local f=assert(loadfile(path..'default.lua'));setfenv(f,env);return f()
end
''')
        for kind in ('keyboard', 'joystick'):
            profile = h.env.profile((ROOT / 'Input/F-22A' / kind).as_posix() + '/')
            rows = list(profile.keyCommands.values())
            for command_id in (10721, 10743, 10744, 10745, 10746, 10747):
                matches = [r for r in rows if r.down == command_id]
                self.assertEqual(len(matches), 1, (kind, command_id))
                row = matches[0]
                self.assertEqual((row.up, row.cockpit_device_id, row.value_down, row.value_up),
                                 (command_id, 16, 1, 0))
                if command_id != 10721:
                    self.assertIsNone(row.combos)
        controls = h.load('Systems/MFD_Controls.lua')
        for gain in (0, 5):
            h.seed({'HUD_MODE': 7, 'F22_AG_GAIN_INDEX': gain})
            rows = controls.for_page(1, 0, lambda name: h.get(name) or 0)
            self.assertFalse(any(row.command == 10623 for row in rows.values()))


if __name__ == '__main__':
    unittest.main()
