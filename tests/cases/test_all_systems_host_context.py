"""Regression contracts discovered from actual DCS host and SSE separation."""
import unittest
import test_all_systems_automation as harness
import test_all_systems_report as report_harness


class HostContext(unittest.TestCase):
    setUp = harness.AllSystemsAutomation.setUp
    run_lua = harness.AllSystemsAutomation.run_lua
    prepare_host = harness.AllSystemsAutomation.prepare_host
    prepare_reader = harness.AllSystemsAutomation.prepare_reader

    def test_same_mission_phase_journals_are_recognized_but_unknown_cases_are_not(self):
        errors = []
        journal = [{'id': 'suite.approach_slot', 'status': 'RUNNING'},
                   {'id': 'suite.air_slot', 'status': 'RUNNING'}]
        report_harness.REPORT.validate_journal([], journal, errors)
        self.assertEqual(errors, [])
        journal.append({'id': 'suite.invented', 'status': 'RUNNING'})
        report_harness.REPORT.validate_journal([], journal, errors)
        self.assertEqual(errors, ['unknown_journal_case:suite.invented'])

    def test_disabled_ir_odd_sequence_does_not_block_other_systems(self):
        self.prepare_reader()
        self.run_lua('''
            values.F22_IR_SAMPLE_SEQUENCE=3
            values.F22_IR_SAMPLE_VALID=0
            assert(pcall(read_fields))
            values.F22_IR_SAMPLE_VALID=1
            assert(not pcall(read_fields))
            values.F22_IR_SAMPLE_SEQUENCE=4
            assert(pcall(read_fields))
        ''')

    def prepare_sse(self):
        self.prepare_host()
        self.run_lua('''
            calls,executions,shifted={},0,false
            sse=setmetatable({F22SuiteFixture={schema=1,ready=true,activate=function()
                executions=executions+1;return 'OK' end}},{__index=_G})
            local trigger={tostring=tostring}
            trigger.a_do_script=function(code)
                local f=assert(loadstring(code));setfenv(f,sse)
                local result={f()}
                if shifted then return nil,unpack(result,1,#result-1) end
                return unpack(result)
            end
            net.dostring_in=function(context,code)
                calls[#calls+1]={context,code}
                assert(context=='mission')
                local f=assert(loadstring(code));setfenv(f,trigger)
                return f(),true
            end
        ''')

    def test_sse_fixture_is_qualified_once_through_trigger_script_api(self):
        self.prepare_sse()
        self.run_lua('''
            local h=host_for({{id='one',ground=true,timeout=2,step=function()end}})
            assert(h:mission('return F22SuiteFixture.activate()')=='OK')
            assert(h:mission('return "quoted value"')=='quoted value')
            assert(#calls==4 and executions==1 and h.mission_context=='mission')
            assert(not h.mission_shifted)
        ''')

    def test_shifted_scalar_returns_never_retry_a_mutating_operation(self):
        self.prepare_sse()
        self.run_lua('''
            shifted=true
            local h=host_for({{id='one',ground=true,timeout=2,step=function()end}})
            assert(h:mission('return F22SuiteFixture.activate()')=='OK')
            assert(h.mission_shifted and executions==1 and #calls==3)
        ''')

    def test_absent_fixture_does_not_execute_mutating_request(self):
        self.prepare_sse()
        self.run_lua('''
            sse.F22SuiteFixture=false
            local h=host_for({{id='one',ground=true,timeout=2,step=function()end}})
            assert(not pcall(h.mission,h,'return F22SuiteFixture.activate()'))
            assert(#calls==2 and executions==0 and not h.mission_context)
        ''')

    def test_reslot_spawns_and_unpauses_once_before_warmup(self):
        self.prepare_host()
        self.run_lua('''
            local selected,spawns,unpaused=nil,0,0
            DCS.setPlayerUnit=function(id)selected=id end
            DCS.spawnPlayer=function()spawns=spawns+1 end
            DCS.setPause=function(value)if not value then unpaused=unpaused+1 end end
            local h=host_for({{id='one',approach=true,timeout=2,step=function()end}})
            h.driver.ctx.transition('approach')
            assert(selected==501 and spawns==0)
            h:frame();h:frame()
            assert(spawns==1 and unpaused==1 and not h.driver.started)
        ''')

    def test_receipts_keep_independent_categories_and_reject_negative_counts(self):
        self.prepare_host()
        self.run_lua('''
            local h=host_for({{id='one',ground=true,timeout=2,step=function()end}})
            h.mission_context='server'
            net.dostring_in=function()return '2|1|3',true end
            local s={};h:mission_sample(s)
            assert(s.mission_sdb_shots==2 and s.mission_aam_shots==1
                and s.mission_gun_bursts==3)
            net.dostring_in=function()return '-1|0|0',true end
            assert(not pcall(h.mission_sample,h,{}))
        ''')
