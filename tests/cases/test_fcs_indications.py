"""Actual FCS reader, Engine device and indicator declarations; explicit ports."""
import math
import unittest
from host import Host
from navigation_ports import seed_physical, avionics_sensors


def indication_host():
    host = Host()
    host.state.time = 10
    seed_physical(host, world=10)
    host.seed({'EFM_FCS_MODE': 0, 'EFM_FCS_LIMITER': 0, 'EFM_FCS_VALID': 1})
    host.execute("fcs=dofile(LockOn_Options.script_path..'Systems/FCS_Indications.lua').new(get_param_handle)")
    return host


def page_host():
    host = Host()
    host.execute("""
        local read=dofile
        function dofile(path)
            if path == 'common/elements_defs.lua' then return end
            return read(path)
        end
        FOV=1; h_clip_relations={COMPARE=1,REWRITE_LEVEL=2,INCREASE_IF_LEVEL=3}
        function SetScale(_) end
        function GetScale() return .1 end
        function GetAspect() return 1 end
        preview_resources={}; preview_colors={}; local serial=0
        function MakeMaterial(file,color)
            serial=serial+1;local key='material-'..serial
            preview_resources[key]=file;preview_colors[key]=color;return key
        end
        function MakeFont(_,color,name) preview_colors[name]=color;return name end
        preview_order={};local add=Add
        function Add(element) add(element);preview_order[#preview_order+1]=element end
    """)
    host.load('MFD_COMMON/fcs_page.lua')('RMFD_FCS_PAGE')
    return host


class FcsIndications(unittest.TestCase):
    def test_valid_zero_modes_and_priority(self):
        host = indication_host()
        for mode in range(4):
            host.seed({'EFM_FCS_MODE': mode})
            for bits, expected in [(0, 0), (1, 1), (2, 2), (3, 3), (4, 4), (8, 5)]:
                host.seed({'EFM_FCS_LIMITER': bits})
                host.execute('assert(fcs:update())')
                self.assertEqual(host.get('F22_FCS_DISPLAY_VALID'), 1)
                self.assertEqual(host.get('F22_FCS_MODE_VALUE'), mode)
                self.assertEqual(host.get('F22_FCS_STATUS_VALUE'), expected)

    def test_stopped_publisher_and_rollback_cannot_renew_themselves(self):
        host = indication_host()
        host.execute('fcs:update()')
        host.state.time = 10.3
        host.execute('fcs:update()')
        self.assertEqual(host.get('F22_FCS_DISPLAY_VALID'), 0)
        seed_physical(host, world=10.3)
        host.execute('fcs:update()')
        self.assertEqual(host.get('F22_FCS_DISPLAY_VALID'), 1)
        host.state.time = 1
        seed_physical(host, world=1)
        host.execute('fcs:update()')
        self.assertEqual(host.get('F22_FCS_DISPLAY_VALID'), 0)
        seed_physical(host, generation=4, world=1)
        host.execute('fcs:update()')
        self.assertEqual(host.get('F22_FCS_DISPLAY_VALID'), 1)

    def test_bad_and_torn_fields_withdraw_indication(self):
        host = indication_host()
        for field, bad in [('EFM_FCS_MODE', math.nan), ('EFM_FCS_MODE', 4),
                           ('EFM_FCS_MODE', '0'), ('EFM_FCS_LIMITER', 16),
                           ('EFM_FCS_LIMITER', .5), ('EFM_FCS_VALID', 0),
                           ('EFM_PHYSICAL_VALID', 0)]:
            before = host.get(field)
            host.seed({field: bad})
            host.execute('fcs:update()')
            self.assertEqual(host.get('F22_FCS_DISPLAY_VALID'), 0, field)
            host.seed({field: before})
        host.execute("""
            local original=get_param_handle
            local changed=false
            fcs=dofile(LockOn_Options.script_path..'Systems/FCS_Indications.lua').new(function(key)
                local resource=original(key)
                if key~='EFM_FCS_MODE' then return resource end
                return {set=resource.set,get=function()
                    if changed then
                        original('EFM_PHYSICAL_STAMP'):set(2.01)
                    end
                    return resource:get()
                end}
            end)
            changed=true;fcs:update()
        """)
        self.assertEqual(host.get('F22_FCS_DISPLAY_VALID'), 0)

    def test_engine_update_routes_actual_indication_owner(self):
        host = indication_host()
        avionics_sensors(host)
        host.env.get_clickable_element_reference = lambda _: None
        host.load('Systems/Engine_System.lua')
        host.seed({'EFM_FCS_MODE': 2, 'EFM_FCS_LIMITER': 1})
        host.update()
        self.assertEqual(host.get('F22_FCS_MODE_VALUE'), 2)
        self.assertEqual(host.get('F22_FCS_STATUS_VALUE'), 1)
        self.assertEqual(host.get('F22_FCS_DISPLAY_VALID'), 1)

    def test_gcas_status_is_native_readback_and_expires(self):
        host = indication_host()
        for state in range(6):
            host.seed({'EFM_GCAS_STATE': state, 'EFM_GCAS_ENABLED': int(state != 0)})
            host.execute('fcs:update()')
            self.assertEqual(host.get('F22_GCAS_DISPLAY_VALID'), 1)
            self.assertEqual(host.get('F22_GCAS_STATE_VALUE'), state)
        host.seed({'EFM_GCAS_STATE': 4, 'EFM_GCAS_ENABLED': 0})
        host.execute('fcs:update()')
        self.assertEqual(host.get('F22_GCAS_DISPLAY_VALID'), 0)
        host.seed({'EFM_GCAS_ENABLED': 1})
        host.state.time = 10.3
        host.execute('fcs:update()')
        self.assertEqual(host.get('F22_GCAS_DISPLAY_VALID'), 0)

    def test_actual_page_uses_gated_static_labels_and_preserves_geometry(self):
        host = page_host()
        declarations = [value for _, value in host.state.elements.items() if value.added]
        labels = {value.name: value for value in declarations if str(value.name).startswith('F22_FCS_MODE_')}
        self.assertEqual(len(labels), 4)
        for index, text in enumerate(['FBW UA', 'FBW TO', 'FBW PA', 'FBW EM'], 1):
            item = labels[f'F22_FCS_MODE_{index}_RMFD_FCS_PAGE']
            self.assertEqual(item.value, text)
            self.assertEqual(item.element_params[3], 'F22_FCS_DISPLAY_VALID')
            self.assertAlmostEqual(item.controllers[4][3], index - 1.1)
            self.assertEqual(item.init_pos[1], .65)
            self.assertEqual(item.init_pos[2], .2)
            self.assertIsNone(item.formats)
        background = [item for item in declarations if item.name == 'F22_FCS_BACKGROUND_RMFD_FCS_PAGE']
        self.assertEqual(len(background), 1)
        self.assertEqual(background[0].vertices[1][1], -1.5)


if __name__ == '__main__':
    unittest.main()
