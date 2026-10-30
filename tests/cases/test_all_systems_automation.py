"""Actual Lua runner/transport contracts, without claiming a DCS flight occurred."""
from pathlib import Path
import importlib.util
import json
import tempfile
import unittest

from lupa.lua51 import LuaRuntime


ROOT = Path(__file__).resolve().parents[2]
DIAG = ROOT / 'tools/diagnostics'


class AllSystemsAutomation(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.globals().Driver = self.lua.execute((DIAG / 'AllSystemsDriver.lua').read_text())
        self.lua.execute('''
            records, transitions, cleanups = {}, {}, {}
            ctx={data={},transition=function(p) transitions[#transitions+1]=p end}
            function make(cases)
                return Driver.new({{cases=cases}},ctx,function(r) records[#records+1]=r end)
            end
            function tick(r,t) r:tick({time=t}) end
        ''')

    def run_lua(self, code):
        return self.lua.execute(code)

    def test_optional_start_is_not_an_error(self):
        self.run_lua('''
            local r=make({{id='ground.predicate',ground=true,timeout=2,
                step=function()return 'PASS','observed' end}})
            tick(r,0);tick(r,1)
            assert(r.done and r.results[1].status=='PASS')
        ''')

    def test_stable_ground_air_terminal_order_and_single_transition(self):
        self.run_lua('''
            local function c(id,ground,terminal)
                return {id=id,ground=ground,terminal=terminal,timeout=2,
                    start=function()end,step=function()return 'PASS','observed' end}
            end
            local r=make({c('air.a'),c('terminal.a',false,true),c('ground.a',true),
                c('ground.b',true),c('air.b')})
            for i,id in ipairs({'ground.a','ground.b','air.a','air.b','terminal.a'})do
                assert(r.cases[i].id==id)
            end
            for t=0,10 do tick(r,t) end
            assert(r.done and #r.results==5)
            assert(#transitions==1 and transitions[1]=='air')
        ''')

    def test_timeout_cannot_be_overridden_by_late_pass(self):
        self.run_lua('''
            local r=make({{id='late',ground=true,timeout=2,start=function()end,
                step=function(_,_,elapsed)if elapsed>2 then return 'PASS','too_late' end end}})
            tick(r,0);tick(r,3)
            assert(r.results[1].status=='FAIL' and r.results[1].reason=='case_timeout')
        ''')

    def test_exception_cleans_once_then_later_case_runs(self):
        self.run_lua('''
            local function clean()cleanups[#cleanups+1]=1 end
            local r=make({{id='bad',ground=true,timeout=2,start=function()error('broken')end,
                step=function()return 'PASS' end,cleanup=clean},
                {id='good',ground=true,timeout=2,start=function()end,
                step=function()return 'PASS','good' end}})
            tick(r,0);tick(r,1);tick(r,2)
            assert(r.results[1].status=='ERROR' and r.results[2].status=='PASS')
            assert(#cleanups==1)
        ''')

    def test_cleanup_failure_replaces_success_with_error(self):
        self.run_lua('''
            local r=make({{id='cleanup',ground=true,timeout=2,start=function()end,
                step=function()return 'PASS','observed' end,cleanup=function()error('bad_cleanup')end}})
            tick(r,0);tick(r,1)
            assert(r.results[1].status=='ERROR' and r.results[1].reason:find('bad_cleanup'))
        ''')

    def test_stop_marks_current_error_rest_not_run_and_is_idempotent(self):
        self.run_lua('''
            local function c(id)return {id=id,ground=true,timeout=2,start=function()end,
                step=function()end,cleanup=function()cleanups[#cleanups+1]=id end}end
            local r=make({c('one'),c('two'),c('three')})
            tick(r,0);r:stop('lost_host',1);r:stop('again',2)
            assert(#r.results==3 and #cleanups==1)
            assert(r.results[1].status=='ERROR' and r.results[2].status=='NOT_RUN'
                and r.results[3].status=='NOT_RUN')
        ''')

    def test_invalid_verdict_is_never_recorded_as_pass(self):
        self.run_lua('''
            local r=make({{id='bad',ground=true,timeout=2,start=function()end,
                step=function()return true,'not_a_verdict' end}})
            tick(r,0)
            local ok=pcall(tick,r,1)
            if not ok then r:stop('invalid_verdict',1)end
            assert(r.results[1].status=='ERROR')
        ''')

    def test_empty_suite_is_rejected(self):
        self.run_lua("assert(not pcall(make,{}),'empty suite accepted')")

    def prepare_reader(self, mutation=''):
        self.lua.globals().Reader = (DIAG / 'AllSystemsRead.lua').read_text()
        self.run_lua('''
            values={TEXT='001|\\n',NUMBER=42}
            reads={}
            function LoGetSelfData()return {Name='F-22A',Position={x=1,y=2,z=3}}end
            function LoGetSnares()return {chaff=100,flare=50}end
            function LoGetModelTime()return 20 end
            function get_param_handle(name)
                return {get=function()
                    reads[name]=(reads[name] or 0)+1
                    return values[name] or 0
                end}
            end
            function read_fields()
                return assert(loadstring('local fields={"TEXT","NUMBER"}\\n'..Reader))()
            end
        ''')
        if mutation:
            self.run_lua(mutation)

    def test_typed_reader_preserves_numeric_looking_strings_and_delimiters(self):
        self.prepare_reader()
        payload = self.run_lua('return read_fields()')
        self.assertEqual(payload, 'n20|n1|n3|n2|n100|n50|n0|n0|s6578706f72745f6d697373696e67|n-1|n0|n0|n0|s3030317c0a|n42')

    def test_changed_publication_is_rejected(self):
        self.prepare_reader('''
            local old=get_param_handle
            function get_param_handle(name)
                if name=='F22_AESA_SEQUENCE' then
                    return {get=function()reads[name]=(reads[name] or 0)+1;return reads[name]*2 end}
                end
                return old(name)
            end
        ''')
        self.assertFalse(self.run_lua('return pcall(read_fields)')[0])

    def test_odd_committed_publication_is_rejected(self):
        self.prepare_reader("values.F22_AESA_SEQUENCE=3")
        self.assertFalse(self.run_lua('return pcall(read_fields)')[0])

    def test_datalink_commits_use_positive_integer_not_even_seqlock(self):
        self.prepare_reader("values.F22_DL_RX_SEQUENCE=3")
        self.assertTrue(self.run_lua('return pcall(read_fields)')[0])

    def test_physical_change_with_same_generation_is_rejected(self):
        self.prepare_reader('''
            local old=get_param_handle
            function get_param_handle(name)
                if name=='EFM_PHYSICAL_STAMP' then
                    return {get=function()reads[name]=(reads[name] or 0)+1;return reads[name] end}
                end
                return old(name)
            end
        ''')
        self.assertFalse(self.run_lua('return pcall(read_fields)')[0])

    def test_wrong_aircraft_and_nonfinite_value_are_rejected(self):
        self.prepare_reader("values.NUMBER=0/0")
        self.assertFalse(self.run_lua('return pcall(read_fields)')[0])
        self.run_lua("values.NUMBER=42;function LoGetSelfData()return {Name='Other'}end")
        self.assertFalse(self.run_lua('return pcall(read_fields)')[0])

    def prepare_host(self):
        self.lua.globals().HostSource = (DIAG / 'AllSystemsHost.lua').read_text()
        self.run_lua('''
            files, sent, clock, payload = {}, {}, 20, 'n20|s3030317c0a'
            write_mode, remote_flag, write_attempts = 'standard', nil, 0
            lfs={writedir=function()return '/test/'end,attributes=function(path,key)
                if not files[path] then return nil end
                if key=='size' then return #files[path]end
                return {size=#files[path]}
            end}
            log={INFO=1,ERROR=2,write=function()end}
            DCS={getModelTime=function()return clock end,setPause=function()end,
                setPlayerUnit=function()end}
            io={open=function(path)
                local f={}
                function f:write(text)
                    write_attempts=write_attempts+1
                    if write_mode=='false' then return false end
                    if write_mode=='error' then return nil,'disk_write_failed' end
                    files[path]=(files[path] or '')..text
                    if write_mode=='void' then return end
                    return self
                end
                function f:read()return files[path]end
                function f:seek()return #(files[path] or '')end
                function f:flush()end
                function f:close()end
                return f
            end}
            net={dostring_in=function(_,code)
                if code=='snapshot' then return payload,remote_flag end
                sent[#sent+1]=code;return 'OK',remote_flag
            end}
            Host=assert(loadstring(HostSource))()
            function host_for(cases)
                local h=setmetatable({queue={},last=-1,ready_at=0,errors=0,done=false,
                    expression='snapshot',names={'time','text'},base='/report',
                    samples=io.open('/samples'),journal=io.open('/journal')},{__index=Host})
                h.driver=Driver.new({{cases=cases}},h:context(),function(v)h:record(v)end)
                return h
            end
        ''')

    def test_host_decodes_typed_text_and_reports_skip_as_incomplete(self):
        self.prepare_host()
        self.run_lua('''
            local h=host_for({{id='typed',ground=true,timeout=3,step=function(_,s)
                assert(type(s.time)=='number' and s.text=='001|\\n')
                return 'SKIP','observer_unavailable'
            end}})
            h:frame();clock=21;payload='n21|s3030317c0a';h:frame()
            assert(h.done and files['/report.json']:find('INCOMPLETE'))
            assert(not files['/report.json']:find('"status":"PASS"'))
        ''')

    def test_host_rejects_incomplete_transport_without_advancing_cases(self):
        self.prepare_host()
        self.run_lua('''
            local h=host_for({{id='never',ground=true,timeout=3,start=function()error('must_not_start')end,
                step=function()return 'PASS' end}})
            payload='n20'
            for i=1,150 do clock=20+i;h:frame()end
            assert(h.done and h.driver.results[1].status=='NOT_RUN')
            assert(files['/report.json']:find('"status":"FAIL"'))
        ''')

    def test_host_stop_delivers_cleanup_commands_before_neutralization(self):
        self.prepare_host()
        self.run_lua('''
            local h=host_for({{id='restore',ground=true,timeout=3,start=function()end,
                step=function()end,cleanup=function(c)c.press(25,10953)end}})
            h:frame();h:stop('external_loss')
            assert(#sent==1 and sent[1]:find('SetCommand(10953,1)',1,true))
            assert(sent[1]:find('SetCommand(10953,0)',1,true))
            assert(h.driver.results[1].status=='ERROR')
        ''')

    def test_dcs_remote_boolean_success_is_accepted_for_export_and_controls(self):
        self.prepare_host()
        self.run_lua('''
            remote_flag=true
            local h=host_for({{id='remote',ground=true,timeout=3,
                start=function(c)c.press(25,10953)end,
                step=function()return 'PASS','host_observed'end}})
            h:frame();clock=21;payload='n21|s3030317c0a';h:frame()
            assert(h.done and h.driver.results[1].status=='PASS' and #sent==1)
        ''')

    def test_dcs_zero_result_successful_write_is_accepted(self):
        self.prepare_host()
        self.run_lua('''
            write_mode='void';remote_flag=true
            local h=host_for({{id='void_write',ground=true,timeout=3,
                step=function()return 'PASS','observed'end}})
            h:frame();clock=21;payload='n21|s3030317c0a';h:frame()
            assert(h.done and h.driver.results[1].status=='PASS')
            assert(#files['/journal']>0 and #files['/samples']>0 and #files['/report.json']>0)
        ''')

    def test_remote_false_success_flag_rejects_even_well_formed_payload(self):
        self.prepare_host()
        self.run_lua('''
            remote_flag=false
            local h=host_for({{id='remote_failure',ground=true,timeout=3,
                step=function()return 'PASS','must_not_run'end}})
            h:frame()
            assert(h.errors==1 and not h.driver.started and #h.driver.results==0)
        ''')

    def test_explicit_write_failures_are_not_treated_as_void_success(self):
        self.prepare_host()
        self.run_lua('''
            local h=host_for({{id='write_failure',ground=true,timeout=3,step=function()end}})
            for _,mode in ipairs({'false','error'})do
                write_mode=mode
                assert(not pcall(h.record,h,{id='x',status='RUNNING'}))
            end
            assert(files['/journal']==nil)
        ''')

    def test_terminal_report_open_failure_does_not_repeat_on_future_frames(self):
        self.prepare_host()
        self.run_lua('''
            local h=host_for({{id='report_failure',ground=true,timeout=3,step=function()end}})
            h:frame()
            local old_open,attempts=io.open,0
            io.open=function(path,...)
                if path=='/report.json' then attempts=attempts+1;return nil,'report_unwritable'end
                return old_open(path,...)
            end
            pcall(h.stop,h,'external_loss')
            for i=1,3 do clock=clock+1;h:frame();h:stop('repeat')end
            assert(h.done and attempts==1)
        ''')

    def test_stop_journal_failure_is_terminal_and_not_retried_each_frame(self):
        self.prepare_host()
        self.run_lua('''
            local h=host_for({{id='journal_failure',ground=true,timeout=3,step=function()end},
                {id='never',ground=true,timeout=3,step=function()end}})
            h:frame();write_mode='error'
            pcall(h.stop,h,'external_loss')
            local after=write_attempts
            for i=1,3 do clock=clock+1;pcall(h.frame,h);pcall(h.stop,h,'repeat')end
            assert(h.done and write_attempts==after)
            assert(#h.driver.results==2 and h.driver.results[1].status=='ERROR'
                and h.driver.results[2].status=='NOT_RUN')
        ''')

    def prepare_fixture(self):
        self.run_lua('''
            spawned,destroyed,event_receiver={},0,nil
            country={id={USA=2,RUSSIA=0}}
            Group={Category={AIRPLANE=0,GROUND=2,SHIP=3}}
            AI={Option={Air={id={ROE=1},val={ROE={WEAPON_HOLD=4}}},
                Ground={id={ALARM_STATE=2,ROE=3},val={ALARM_STATE={RED=2},
                    ROE={OPEN_FIRE=2,WEAPON_HOLD=4}}}}}
            local unit={getTypeName=function()return 'F-22A'end,
                getPoint=function()return {x=0,y=3000,z=0}end,
                getPosition=function()return {x={x=1,z=0}}end}
            coalition={side={BLUE=2},getPlayers=function()return {unit}end,
                addGroup=function(country_id,category,definition)
                    local g={country=country_id,category=category,definition=definition,options={}}
                    function g:isExist()return true end
                    function g:destroy()destroyed=destroyed+1 end
                    function g:getController()return {setOption=function(_,id,v)g.options[id]=v end}end
                    spawned[#spawned+1]=g;return g
                end}
            land={getSurfaceType=function()return 1 end}
            env={info=function()end,error=function()end}
            world={event={S_EVENT_SHOT=1,S_EVENT_SHOOTING_START=2},
                addEventHandler=function(h)event_receiver=h end}
        ''')
        self.run_lua((DIAG / 'AllSystemsFixture.lua').read_text())

    def test_fixture_switch_retires_prior_actors_and_missile_only_fires_at_end(self):
        self.prepare_fixture()
        self.run_lua('''
            assert(F22SuiteFixture.activate('air')=='OK' and #spawned==3)
            assert(spawned[1].country==0 and spawned[3].country==2)
            assert(F22SuiteFixture.activate('air')=='OK' and #spawned==3)
            assert(F22SuiteFixture.activate('emitters')=='OK' and destroyed==3)
            assert(spawned[4].options[3]==4)
            assert(F22SuiteFixture.activate('missile',true)=='OK' and destroyed==4)
            assert(spawned[5].options[3]==2)
        ''')

    def test_fixture_weapon_receipt_requires_real_shot_event_and_matching_weapon(self):
        self.prepare_fixture()
        self.run_lua('''
            local initiator={getTypeName=function()return 'F-22A'end}
            local weapon={getTypeName=function()return 'F22_GBU39'end}
            event_receiver:onEvent({id=999,initiator=initiator,weapon=weapon})
            assert(F22SuiteFixture.count('sdb')=='0')
            event_receiver:onEvent({id=1,initiator=initiator,weapon=weapon})
            assert(F22SuiteFixture.count('sdb')=='1')
            assert(F22SuiteFixture.count('aam')=='0')
            assert(F22SuiteFixture.activate('sea')=='UNAVAILABLE_NO_WATER')
        ''')


class CoverageInventory(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        spec = importlib.util.spec_from_file_location('all_systems_coverage', ROOT / 'tools/all_systems_coverage.py')
        cls.coverage = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(cls.coverage)

    def test_normalizes_both_method_styles_without_changing_module(self):
        self.assertEqual(self.coverage.normalize('tests/test_x.py::Test.test_x'),
                         'tests/test_x.py::Test::test_x')
        self.assertEqual(self.coverage.normalize('tests/test_x.py::module'), 'tests/test_x.py::module')

    def test_partial_mapping_does_not_hide_unmapped_sibling_or_claim_live_pass(self):
        with tempfile.TemporaryDirectory(prefix='f22_coverage_') as directory:
            root = Path(directory)
            (root / 'tests').mkdir()
            (root / self.coverage.DIRECTORY).mkdir(parents=True)
            (root / 'tests/test_example.py').write_text(
                'class TestExample:\n    def test_mapped(self): pass\n    def test_gap(self): pass\n')
            mapping = {'methods': [{'test': 'tests/test_example.py::TestExample.test_mapped',
                                   'disposition': 'partial-live-coverage', 'case_ids': ['nav.example'],
                                   'reason': 'Only normal live behavior'}]}
            (root / self.coverage.DIRECTORY / 'nav-offline-to-live.json').write_text(json.dumps(mapping))
            report = self.coverage.build_report(root)
            self.assertEqual(report['status'], 'unmapped_pending')
            self.assertEqual(report['totals']['mapped_partial'], 1)
            self.assertEqual(report['totals']['unmapped_pending'], 1)
            self.assertEqual(report['unmapped_tests'], ['tests/test_example.py::TestExample::test_gap'])
            self.assertIn('weapons', report['missing_domain_mappings'])
            self.assertNotIn('PASS', report['totals'])

    def test_parse_failure_is_explicit_and_standalone_module_is_inventoried(self):
        with tempfile.TemporaryDirectory(prefix='f22_coverage_') as directory:
            root = Path(directory)
            (root / 'tests').mkdir()
            (root / 'tests/test_bad.py').write_text('def invalid syntax')
            (root / 'tests/test_script.py').write_text('assert 1 + 1 == 2\n')
            report = self.coverage.build_report(root)
            self.assertEqual(len(report['inventory_errors']), 1)
            self.assertEqual(report['tests'][0]['kind'], 'standalone_test_script')
            self.assertEqual(report['tests'][0]['status'], 'unmapped_pending')


if __name__ == '__main__':
    unittest.main()
