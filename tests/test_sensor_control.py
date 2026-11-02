"""DMS focus is independent of targeting; replaces retired SCS-execute behavior."""
import unittest
from host import Host


def cockpit():
    h = Host()
    h.seed(dict(MAIN_POWER=1, HUD_MODE=7, F22_MFD_LAYOUT_READY=1,
                F22_PMFD_FORMAT=1, F22_LMFD_FORMAT=7, F22_RMFD_FORMAT=13,
                F22_CMFD_FORMAT=6))
    h.load('Systems/Combat_System.lua')
    h.env.post_initialize()
    h.update()
    return h


def press(h, command):
    h.env.SetCommand(command, 16.375)
    h.env.SetCommand(command, 16.25)


class DisplayFocus(unittest.TestCase):
    def test_every_display_and_hud_are_reachable_without_sensor_execution(self):
        h = cockpit()
        for command, focus in ((10704, 1), (10706, 2), (10706, 5),
                               (10707, 3), (10705, 4), (10741, 5)):
            press(h, command)
            self.assertEqual(h.get('F22_SOI'), focus)
        self.assertEqual(len(h.state.actions), 0)
        self.assertEqual([h.get('F22_'+panel+'_FORMAT') for panel in
                          ('PMFD','LMFD','RMFD','CMFD')], [1,7,13,6])

    def test_repeated_down_and_unpowered_focus_do_not_cycle_or_execute(self):
        h = cockpit()
        h.env.SetCommand(10706, 16.375)
        for _ in range(80):
            h.env.SetCommand(10706, 16.375)
            h.update()
        self.assertEqual(h.get('F22_SOI'), 5)
        h.env.SetCommand(10706, 16.25)
        h.seed({'MAIN_POWER': 0})
        press(h, 10741)
        self.assertEqual(h.get('F22_SOI'), 5)
        self.assertEqual(len(h.state.actions), 0)


if __name__ == '__main__':
    unittest.main()
