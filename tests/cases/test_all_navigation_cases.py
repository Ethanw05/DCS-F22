"""Live suite driver logic against real Lua 5.1 module, with explicit observation ports.

These unit cases do not claim a DCS RF, receiver or alignment runtime pass.
"""
import ast
import json
import unittest
from pathlib import Path
from lupa.lua51 import LuaRuntime
from host import ROOT
from test_com_ufc import Cockpit
from test_ufc_numeric_submission import EntryCockpit

MODULE = ROOT / 'tools/diagnostics/AllNavigationCases.lua'
MAPPING = ROOT / 'docs/overhaul/parity-20261029/nav-offline-to-live.json'


class Driver:
    def __init__(self, ident, lua=None, dispatch=None, values=None):
        self.lua = lua or LuaRuntime(unpack_returned_tuples=True)
        self.module = self.lua.execute(MODULE.read_text())
        self.case = next(c for c in self.module.cases.values() if c.id == ident)
        self.trace = []
        self.ctx = self.lua.table_from({'data': self.lua.table()})
        def command(device, code, value):
            self.trace.append((device, code, value))
            if dispatch: dispatch(device, code, value)
        def press(device, code):
            command(device, code, 1); command(device, code, 0)
        self.ctx.command = command
        self.ctx.press = press
        self.s = self.lua.table_from({'time': 10, 'MAIN_POWER': 1})
        for key, value in (values or {}).items(): self.s[key] = value
        self.case.start(self.ctx, self.s)
        self.started = self.s.time
    def tick(self, dt=.1, **values):
        self.s.time += dt
        for key, value in values.items(): self.s[key] = value
        return self.case.step(self.ctx, self.s, self.s.time - self.started)


def radio(now=10):
    return dict(F22_RADIONAV_SEQUENCE=2, F22_RADIONAV_STAMP=now,
                F22_RADIONAV_SCHEMA=1, F22_RADIONAV_VALID=1, F22_RADIONAV_CLOCK_KIND=2,
                F22_RADIONAV_GENERATION=1, EFM_PHYSICAL_VALID=1, EFM_PHYSICAL_GENERATION=1,
                F22_TCN_CHANNEL=1, F22_RADIONAV_TCN_CHANNEL=1)


class AllNavigationCases(unittest.TestCase):
    def test_ids_fields_and_bounded_timeouts_are_unique(self):
        lua = LuaRuntime(); module = lua.execute(MODULE.read_text())
        ids = [c.id for c in module.cases.values()]
        fields = list(module.fields.values())
        self.assertEqual(len(ids), len(set(ids)))
        self.assertEqual(len(fields), len(set(fields)))
        self.assertGreaterEqual(len(ids), 30)
        self.assertTrue(all(0 < c.timeout <= 510 for c in module.cases.values()))
        self.assertNotIn('get_param_handle', MODULE.read_text())
        self.assertNotIn(':set(', MODULE.read_text())

    def test_requested_tacan_alone_cannot_pass_or_extend_deadline(self):
        d = Driver('nav.tacan.ufc_channel', values=radio())
        for _ in range(39):
            self.assertIsNone(d.tick(F22_TCN_CHANNEL=111, F22_UFC_SCRATCH='ENTERED'))
        self.assertEqual(d.tick(dt=.2)[0], 'FAIL')
        self.assertEqual(sum(code == 3017 and value == 1 for _, code, value in d.trace), 3)

    def test_native_tune_requires_fresh_matching_generation_and_restore(self):
        d = Driver('nav.tacan.ufc_channel', values=radio())
        d.s.F22_TCN_CHANNEL = 111; d.s.F22_RADIONAV_TCN_CHANNEL = 111
        d.s.F22_UFC_SCRATCH = 'ENTERED'; d.s.F22_RADIONAV_SEQUENCE = 4
        d.tick(dt=.4)
        self.assertEqual(d.ctx.data.index, 1)  # Frozen receiver is not renewed by live test polling.
        for _ in range(4): d.tick(F22_RADIONAV_STAMP=d.s.time+.1, F22_RADIONAV_GENERATION=2)
        self.assertEqual(d.ctx.data.index, 1)
        for _ in range(5): d.tick(F22_RADIONAV_STAMP=d.s.time+.1, F22_RADIONAV_GENERATION=1)
        self.assertEqual(d.ctx.data.index, 2)
        self.assertIn((25, 10946, 1), d.trace)
        for _ in range(5):
            outcome = d.tick(F22_RADIONAV_STAMP=d.s.time+.1, F22_TCN_CHANNEL=1, F22_RADIONAV_TCN_CHANNEL=1)
        self.assertEqual(outcome[0], 'PASS')

    def test_invalid_channel_needs_visible_error_and_stable_original(self):
        d = Driver('nav.tacan.invalid_channel', values={'F22_TCN_CHANNEL': 1})
        for _ in range(8): self.assertIsNone(d.tick())
        d.s.F22_UFC_ROW_1 = 'TCN 001 ! RANGE 1-126'
        for _ in range(3): self.assertIsNone(d.tick())
        d.s.F22_TCN_CHANNEL = 127
        for _ in range(4): self.assertIsNone(d.tick())
        self.assertEqual(d.ctx.data.index, 1)
        d.s.F22_TCN_CHANNEL = 1
        for _ in range(8): outcome = d.tick()
        self.assertEqual(outcome[0], 'PASS')

    def test_clock_reversal_nan_and_power_loss_fail_closed(self):
        for key, value in [('time', 9), ('time', float('nan')), ('MAIN_POWER', 0)]:
            d = Driver('nav.tacan.ufc_channel', values=radio())
            d.s[key] = value
            self.assertEqual(d.tick()[0], 'FAIL')
        d = Driver('nav.tacan.ufc_channel', values={'MAIN_POWER': 0})
        self.assertEqual(d.trace, [])
        self.assertEqual(d.tick()[0], 'FAIL')

    def test_missing_ground_or_rf_fixture_is_explicit_skip_not_pass(self):
        for ident in ['nav.ins.align_normal', 'nav.ins.align_retained', 'nav.ins.align_training',
                      'nav.tacan.received_signal', 'nav.ils.received_signal']:
            d = Driver(ident, values={'EFM_WEIGHT_ON_WHEELS': 0})
            self.assertEqual(d.tick()[0], 'SKIP', ident)
            self.assertEqual(d.trace, [])

    def test_configured_rf_fixture_activation_failure_cannot_send_tuning_or_pass(self):
        lua=LuaRuntime(unpack_returned_tuples=True);module=lua.execute(MODULE.read_text())
        case=next(c for c in module.cases.values() if c.id=='nav.tacan.received_signal')
        trace=[];ctx=lua.table_from({'data':lua.table(),'fixture':lua.table_from({'tacan_channel':47})})
        ctx.press=lambda *args:trace.append(args)
        ctx.mission=lua.eval('function(_)return "ERROR fixture" end')
        s=lua.table_from({'time':10,'MAIN_POWER':1})
        case.start(ctx,s)
        self.assertEqual(case.step(ctx,s,0),('FAIL','RF fixture activation failed'))
        self.assertEqual(trace,[])

    def test_alignment_acceptance_does_not_pass_before_real_progress_completion(self):
        d = Driver('nav.ins.align_training', values={'EFM_WEIGHT_ON_WHEELS': 1, 'F22_GINS_NAV_SOURCE': 1})
        d.s.F22_GINS_VALID=1; d.s.F22_GINS_SCHEMA=2; d.s.EFM_PHYSICAL_VALID=1
        d.s.F22_GINS_GENERATION=1; d.s.EFM_PHYSICAL_GENERATION=1
        d.s.F22_GINS_WORLD_CLOCK_KIND=2; d.s.F22_GINS_COMMAND_RESULT=1
        d.s.F22_GINS_1_ALIGN_KIND=2; d.s.F22_GINS_1_ALIGN_TOTAL=30; d.s.F22_GINS_1_POSITION_READY=0
        for _ in range(6): d.tick(F22_GINS_WORLD_STAMP=d.s.time+.1)
        self.assertEqual(d.ctx.data.index, 2)
        for _ in range(20):
            self.assertIsNone(d.tick(F22_GINS_WORLD_STAMP=d.s.time+.1, F22_GINS_1_ALIGN_PROGRESS=29))
        for _ in range(14):
            outcome = d.tick(F22_GINS_WORLD_STAMP=d.s.time+.1, F22_GINS_1_ALIGN_PROGRESS=30,
                             F22_GINS_1_POSITION_READY=1, F22_INS_READY=1)
        self.assertEqual(outcome[0], 'PASS')

    def test_actual_icp_guidance_numeric_and_negative_flows(self):
        for ident in ['nav.tacan.ufc_channel','nav.ils.ufc_frequency','nav.course.ufc_entry',
                      'nav.tacan.invalid_channel','nav.ils.invalid_frequency']:
            c = EntryCockpit(); h=c.h
            def dispatch(device, code, value):
                c.owners[device](code, value)
            initial = {k:h.get(k) for k in radio()}; initial.update(radio())
            initial['F22_ILS_FREQ_KHZ']=h.get('F22_ILS_FREQ_KHZ')
            initial['F22_NAV_COURSE']=h.get('F22_NAV_COURSE')
            d = Driver(ident, h.lua, dispatch, initial)
            for index in range(200):
                h.state.time=d.s.time+.05; c.update()
                for key in d.module.fields.values(): d.s[key]=h.get(key)
                # Explicit receiver port. Actual native RF is only covered by in-DCS cases.
                for key, value in radio(h.state.time).items():
                    if key not in ('F22_TCN_CHANNEL','F22_RADIONAV_TCN_CHANNEL'): d.s[key]=value
                d.s.F22_RADIONAV_SEQUENCE=4+2*index
                d.s.F22_RADIONAV_TCN_CHANNEL=h.get('F22_TCN_CHANNEL')
                d.s.F22_RADIONAV_ILS_FREQ_KHZ=h.get('F22_ILS_FREQ_KHZ')
                outcome=d.tick(dt=.05)
                if outcome: break
            self.assertEqual(outcome[0], 'PASS', (ident,outcome))

    def test_all_actual_icp_com_flows_require_independent_native_port(self):
        for channel in range(1,4):
            for suffix in ['ufc_tune_volume_power','invalid_frequency','ufc_preset_recall']:
                ident=f'nav.com{channel}.{suffix}'; c=Cockpit(); h=c.h
                def dispatch(device, code, value):
                    (c.icp if device==7 else c.com_command)(code,value)
                module=h.lua.execute(MODULE.read_text())
                initial={key:h.get(key) for key in module.fields.values()}
                d=Driver(ident,h.lua,dispatch,initial)
                for index in range(300):
                    h.state.time=d.s.time+.05; c.com_update()
                    h.seed({'F22_COM_RESULT_TIME':h.state.time, 'F22_COM_RESULT_SEQUENCE':4+index*2,
                            'F22_COM_RESULT_GENERATION':h.get('F22_COM_REQUEST_GENERATION')})
                    for i in range(1,4):
                        # Explicit native effect port, not the test module writing parameters.
                        for actual,requested in [('TUNED_HZ','REQUEST_HZ'),('NOMINAL_HZ','REQUEST_HZ'),('ACTUAL_ON','REQUEST_ON'),
                                                 ('ACTUAL_VOLUME','REQUEST_VOLUME')]:
                            h.seed({f'F22_COM{i}_{actual}':h.get(f'F22_COM{i}_{requested}')
                                    + ((461,831,690)[i-1] if actual=='TUNED_HZ' else 0)})
                    c.com_update(); c.icp_update()
                    for key in d.module.fields.values(): d.s[key]=h.get(key)
                    outcome=d.tick(dt=.05)
                    if outcome: break
                self.assertEqual(outcome[0], 'PASS', (ident,outcome))
                self.assertFalse(any(code==11467 for _,code,_ in d.trace))

    def test_actual_navigation_mark_time_and_edit_transactions(self):
        from test_navigation_parity import navigation_device
        from navigation_ports import seed_physical
        for ident in ['nav.route.geometry','nav.route.next_previous','nav.route.auto_manual',
                      'nav.route.ufc_edit_undo','nav.route.ufc_new_coordinates_undo','nav.route.invalid_coordinate',
                      'nav.route.designate_clear',
                      'nav.marks.capture_select_direct','nav.time.ufc_clock_arrival_day','nav.time.invalid_hhmmss']:
            h=navigation_device(); nav_command=h.env.SetCommand; nav_update=h.env.update
            h.load('Systems/AG_Mark_System.lua');h.env.post_initialize()
            mark_command=h.env.SetCommand;mark_update=h.env.update
            h.env.LockOn_Options.init_conditions.birth_place='AIR_HOT'
            h.load('Systems/Flight_Guidance.lua');h.env.post_initialize()
            guidance_command=h.env.SetCommand;guidance_update=h.env.update
            for _ in range(5):
                h.state.time+=.05;seed_physical(h,clock=h.state.time);guidance_update();nav_update()
            h.load('Systems/ICP_System.lua'); h.env.post_initialize()
            icp_command=h.env.SetCommand; icp_update=h.env.update
            def dispatch(device,code,value):
                ({7:icp_command,8:nav_command,9:mark_command,25:guidance_command}[device])(code,value)
            h.env.dispatch_action=dispatch
            module=h.lua.execute(MODULE.read_text())
            initial={key:h.get(key) for key in module.fields.values()}
            initial.update(export_n=0,export_e=0,time=h.state.time)
            d=Driver(ident,h.lua,dispatch,initial)
            for _ in range(500):
                h.state.time=d.s.time+.05; seed_physical(h,clock=h.state.time)
                guidance_update();mark_update();nav_update();icp_update()
                for key in d.module.fields.values():d.s[key]=h.get(key)
                outcome=d.tick(dt=.05)
                if outcome:break
            self.assertEqual(outcome[0],'PASS',(ident,outcome))

    def test_actual_altitude_ufc_and_hud_with_independent_native_pressure_port(self):
        from navigation_ports import altitude_host, seed_physical
        for ident in ['nav.alt.ufc_pressure_std_units','nav.alt.ufc_baro_floor','nav.alt.ufc_radar_floor',
                      'nav.alt.ufc_minima','nav.alt.invalid_pressure','nav.alt.ufc_display_sources']:
            h,produce=altitude_host();alt_command=h.env.SetCommand
            h.load('Systems/HUD_Flight_Data.lua');hud_update=h.env.update
            h.load('Systems/ICP_System.lua');h.env.post_initialize()
            icp_command=h.env.SetCommand;icp_update=h.env.update
            def dispatch(device,code,value):
                {7:icp_command,27:alt_command}[device](code,value)
            h.env.dispatch_action=dispatch
            module=h.lua.execute(MODULE.read_text())
            d=Driver(ident,h.lua,dispatch,{key:h.get(key) for key in module.fields.values()})
            for _ in range(500):
                h.state.time=d.s.time+.05;seed_physical(h,clock=h.state.time)
                h.seed({'F22_ALT_ACTUAL_PRESSURE_MMHG':h.get('F22_ALT_PRESSURE_MMHG'),
                        'F22_ALTIMETER_RESULT_TIME':h.state.time,'F22_ALT_STANDBY_NATIVE_STAMP':h.state.time})
                produce();hud_update();icp_update()
                for key in d.module.fields.values():d.s[key]=h.get(key)
                outcome=d.tick(dt=.05)
                if outcome:break
            self.assertEqual(outcome[0],'PASS',(ident,outcome))

    def test_recorded_unqualified_com_readback_cannot_be_mislabeled_a_live_pass(self):
        # 021701 run: at647.180 native raw tuned306000011Hz, READY1,
        # READBACK_VALID0, COM1 FREQ---; UFC later reports NO RESPONSE.
        c=Cockpit();h=c.h
        h.seed({'F22_COM1_TUNED_HZ':305000461,'F22_COM2_TUNED_HZ':127500831,
                'F22_COM3_TUNED_HZ':251000690})
        for i in range(1,4):h.seed({f'F22_COM{i}_READBACK_VALID':0})
        c.com_update();c.icp_update()
        def dispatch(device,code,value):
            (c.icp if device==7 else c.com_command)(code,value)
        module=h.lua.execute(MODULE.read_text())
        d=Driver('nav.com1.ufc_tune_volume_power',h.lua,dispatch,
                 {key:h.get(key) for key in module.fields.values()})
        for index in range(100):
            h.state.time=d.s.time+.05
            h.seed({'F22_COM_RESULT_TIME':h.state.time,'F22_COM_RESULT_SEQUENCE':4+index*2,
                    'F22_COM1_TUNED_HZ':306000011})
            c.com_update();c.icp_update()
            for key in d.module.fields.values():d.s[key]=h.get(key)
            outcome=d.tick(dt=.05)
            if outcome:break
        self.assertEqual(outcome,('FAIL','native COM frequency not achieved'))
        self.assertIn('FREQ ---',h.get('F22_UFC_ROW_1'))
        self.assertNotEqual(h.get('F22_UFC_SCRATCH'),'ENTERED')

    def test_mapping_covers_every_method_and_references_real_live_cases(self):
        data=json.loads(MAPPING.read_text())
        lua=LuaRuntime(); ids={c.id for c in lua.execute(MODULE.read_text()).cases.values()}
        actual=set()
        for filename in data['offline_files']:
            tree=ast.parse((ROOT/filename).read_text(encoding='utf-8-sig'))
            found=False
            for node in tree.body:
                if isinstance(node,ast.ClassDef):
                    entries=[f'{filename}::{node.name}.{method.name}' for method in node.body
                             if isinstance(method,ast.FunctionDef) and method.name.startswith('test_')]
                    actual.update(entries);found=found or bool(entries)
                elif isinstance(node,ast.FunctionDef) and node.name.startswith('test_'):
                    actual.add(f'{filename}::{node.name}');found=True
            if not found:actual.add(f'{filename}::module')
        mapped={item['test'] for item in data['methods']}
        self.assertEqual(actual,mapped)
        self.assertEqual(len(mapped),len(data['methods']))
        for item in data['methods']:
            self.assertTrue(set(item['case_ids'])<=ids)
            self.assertTrue(item['limitation'])
            self.assertFalse(item['exact_live_equivalence'])


if __name__=='__main__': unittest.main()
