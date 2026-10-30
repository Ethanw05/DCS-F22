"""Actual prediction cache, publisher, warning device and native declaration ports."""
import unittest
from host import Host
from navigation_ports import seed_physical, avionics_sensors


def warning_host():
    h = Host()
    h.state.time = 10
    avionics_sensors(h)
    h.sensor('getSelfCoordinates', (0, 500, 0))
    seed_physical(h)
    h.seed({'EFM_HUD_VN': 200, 'EFM_HUD_VU': -70, 'EFM_HUD_VE': 0,
            'EFM_HUD_WN': 0, 'EFM_HUD_WU': 0, 'EFM_HUD_WE': 0,
            'EFM_AIRDATA_CAS_MPS': 200, 'EFM_FCS_INTEGRITY_VALID': 1,
            'EFM_FCS_DAMAGED': 0})
    h.execute("""
        local real_require=require
        function require(name)
            if name=='terrain' then
                return {GetHeight=function() return 0 end,
                    isVisible=function() return true end}
            end
            return real_require(name)
        end
    """)
    h.load('Systems/Pilot_Warning_System.lua')
    h.env.post_initialize()
    return h


class GcasTerrain(unittest.TestCase):
    def test_actual_warning_producer_and_original_prediction_age(self):
        h = warning_host()
        h.update()
        self.assertEqual(h.get('F22_GCAS_TERRAIN_VALID'), 1)
        self.assertEqual(h.get('F22_GCAS_TERRAIN_GENERATION'), 3)
        self.assertEqual(h.get('F22_GCAS_TERRAIN_STAMP'), 10)
        self.assertEqual(h.get('F22_GCAS_TERRAIN_IMPACT'), 1)
        self.assertGreater(h.get('F22_GCAS_TERRAIN_IMPACT_SECONDS'), 0)
        self.assertLess(h.get('F22_GCAS_TERRAIN_IMPACT_SECONDS'), 10)
        h.state.time = 10.05
        seed_physical(h, world=10.05)
        h.seed({'EFM_HUD_VN': 200, 'EFM_HUD_VU': -70, 'EFM_AIRDATA_CAS_MPS': 200})
        h.sensor('getSelfCoordinates', (10, 496.5, 0))
        h.update()
        self.assertEqual(h.get('F22_GCAS_TERRAIN_STAMP'), 10)
        self.assertEqual(h.get('F22_GCAS_TERRAIN_N'), 0)
        self.assertEqual(h.get('F22_GCAS_TERRAIN_U'), 500)
        h.state.time = 10.1
        seed_physical(h, generation=4, world=10.1)
        h.seed({'EFM_HUD_VN': 200, 'EFM_HUD_VU': -70, 'EFM_AIRDATA_CAS_MPS': 200})
        h.update()
        self.assertEqual(h.get('F22_GCAS_TERRAIN_GENERATION'), 4)
        self.assertEqual(h.get('F22_GCAS_TERRAIN_STAMP'), 10.1)

    def test_ground_landing_bad_fcs_and_power_have_no_authority(self):
        for bad in ({'EFM_WEIGHT_ON_WHEELS': 1}, {'EFM_GEAR_UP_LOCKED': 0, 'EFM_GEAR_DOWN_LOCKED': 1},
                    {'EFM_FCS_DAMAGED': 1}, {'MAIN_POWER': 0}, {'EFM_PHYSICAL_VALID': 0},
                    {'EFM_HUD_VU': float('nan')}):
            h = warning_host(); h.update()
            h.seed(bad); h.state.time = 10.05; h.update()
            self.assertEqual(h.get('F22_GCAS_TERRAIN_VALID'), 0, bad)

    def test_stopped_physical_publisher_expires_despite_lua_running(self):
        h = warning_host(); h.update()
        h.state.time = 10.3; h.update()
        self.assertEqual(h.get('F22_GCAS_TERRAIN_VALID'), 0)

    def test_button_edges_route_to_native_owner_even_without_power(self):
        h = warning_host()
        self.assertTrue(h.state.commands[11760])
        h.seed({'MAIN_POWER': 0})
        h.env.SetCommand(11760, 1)
        h.env.SetCommand(11760, 1)
        h.env.SetCommand(11760, 0)
        self.assertEqual(len(h.state.actions), 1)
        self.assertEqual(h.state.actions[1].command, 11761)
        self.assertEqual(h.state.actions[1].value, 1)

    def test_actual_mfd_bezel_routes_one_press_through_warning_owner(self):
        h = warning_host()
        h.execute("""
            local warning=SetCommand
            local host_dispatch=dispatch_action
            function dispatch_action(device,command,value)
                if device==devices.PILOT_WARNING_SYSTEM then warning(command,value)
                else host_dispatch(device,command,value) end
            end
        """)
        h.load('Systems/MFD_System.lua')
        # Primary menu -> seventh listed format (FCS) -> bezel six (GCAS).
        for command, value in [(11221, 1), (11221, 0), (11207, 1), (11207, 0),
                               (11206, 1), (11206, 1), (11206, 0)]:
            h.env.SetCommand(command, value)
        toggles = [row for _, row in h.state.actions.items() if row.command == 11761]
        self.assertEqual(len(toggles), 1)
        self.assertEqual(toggles[0].value, 1)
        self.assertEqual(h.get('PMFD_FCS_PAGE'), 1)
        self.assertEqual(h.get('F22_MFD_PMFD_KEY_6'), 'GCAS')

    def test_delayed_host_bus_delivery_cannot_reenter_released_pilot_button(self):
        h = warning_host()
        h.env.SetCommand(11760, 1)
        h.env.SetCommand(11760, 0)
        queued = [row for _, row in h.state.actions.items()]
        # Native dispatch can be delivered after release to registered listeners.
        # Only subscriptions are invoked; the native command must be distinct.
        for row in queued:
            if h.state.commands[row.command]:
                h.env.SetCommand(row.command, row.value)
        self.assertEqual(len(h.state.actions), 1)
        self.assertEqual(queued[0].command, 11761)
        self.assertFalse(h.state.commands[11761])


if __name__ == '__main__':
    unittest.main()
