"""Read-only cockpit observer and actual host contracts; no DCS result is inferred."""
from pathlib import Path
import unittest

from lupa.lua51 import LuaRuntime


ROOT = Path(__file__).resolve().parents[2]
DIAG = ROOT / 'tools/diagnostics'


class CockpitObserver(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.globals().HostSource = (DIAG / 'AllSystemsHost.lua').read_text()
        self.lua.globals().ObserverSource = (DIAG / 'AllCockpitObserver.lua').read_text()
        self.lua.globals().HookSource = (DIAG / 'F22ConvoyAutoTest.lua').read_text()
        self.lua.execute('''
            files, records, scenes, slots = {}, {}, {}, {}
            clock, write_mode, paused, spawn_count = 10, 'void', false, 0
            lfs={writedir=function()return '/test/'end}
            log={INFO=1,ERROR=2,write=function()end}
            DCS={getModelTime=function()return clock end,
                setPause=function(value)paused=value end,
                setPlayerUnit=function(value)slots[#slots+1]=value end,
                spawnPlayer=function()spawn_count=spawn_count+1 end}
            io={open=function(path,mode)
                if mode=='w' then files[path]='' end
                local file={}
                function file:write(value)
                    if write_mode=='false' then return false end
                    if write_mode=='error' then return nil,'disk_full' end
                    files[path]=(files[path] or '')..value
                    if write_mode=='void' then return end
                    return self
                end
                function file:read(limit)
                    local value=files[path]
                    if value and type(limit)=='number' then return value:sub(1,limit) end
                    return value
                end
                function file:flush()end
                function file:close()end
                return file
            end}
            net={dostring_in=function(context,code)
                assert(context=='export' and code=='snapshot','hidden control or scene injection')
                return 'n'..clock..'|s6f62736572766564',true
            end}
            function GetDevice()error('observer must not obtain control devices')end
            function get_param_handle()error('observer must not mutate cockpit parameters')end
            Host=assert(loadstring(HostSource))()
            Observer=assert(loadstring(ObserverSource))()
            function make()
                local h=setmetatable({queue={},base='/report',done=false,last=-1,ready_at=0,
                    errors=0,require_fixture=false,expression='snapshot',names={'time','text'},
                    samples=io.open('/samples','w'),journal=io.open('/journal','w')},{__index=Host})
                function h:mission(code)
                    scenes[#scenes+1]=code
                    if code:find('f.count',1,true)then return '1|2|3'end
                    return 'OK'
                end
                h.observer=Observer.new(h)
                return h
            end
            function tick(h,t,request)
                clock=t
                if request then files['/test/Scripts/F22ConvoyTest/cockpit-request.txt']=request end
                h.observer:tick({time=t,text='observed'})
            end
            function complete(h,id,base)
                local seq=h.observer.sequence
                tick(h,base,(seq+1)..'|BEGIN|'..id)
                tick(h,base+.1)
                tick(h,base+1,(seq+2)..'|END|PASS|visible_mouse_and_readback')
            end
        ''')

    def run_lua(self, source):
        self.lua.execute(source)

    def test_void_write_success_and_real_case_journal_sample_chronology(self):
        self.run_lua('''
            local h=make();complete(h,'cockpit.lmfd.menu',10)
            assert(h.driver.results[1].status=='PASS')
            assert(h.driver.results[1].started==10 and h.driver.results[1].ended==11)
            assert(files['/journal']:find('RUNNING') and files['/journal']:find('PASS'))
            assert(files['/samples']:find('cockpit.lmfd.menu',1,true))
            tick(h,12,'3|FINISH|')
            assert(h.done and paused and files['/report.json']:find('"status":"PASS"',1,true))
        ''')

    def test_pass_without_observed_frames_is_rejected(self):
        self.run_lua('''
            local h=make();h.observer:request('1|BEGIN|cockpit.empty',10)
            assert(not pcall(h.observer.request,h.observer,'2|END|PASS|no_frames',11))
            assert(#h.driver.results==0)
        ''')

    def test_first_airborne_slot_is_observed_before_begin_and_frozen_for_case(self):
        self.run_lua('''
            local h=make()
            files['/test/Scripts/F22ConvoyTest/cockpit-request.txt']='1|BEGIN|cockpit.ap.hold'
            h.observer:tick({time=10,EFM_PHYSICAL_VALID=1,EFM_PHYSICAL_GENERATION=2,
                EFM_WEIGHT_ON_WHEELS=0})
            assert(h.observer.phase=='air' and files['/journal']:find('"phase":"air"',1,true))
            h.observer:tick({time=11,EFM_PHYSICAL_VALID=0,EFM_WEIGHT_ON_WHEELS=1})
            files['/test/Scripts/F22ConvoyTest/cockpit-request.txt']='2|END|PASS|observed'
            h.observer:tick({time=12})
            assert(h.driver.results[1].phase=='air')
        ''')

    def test_unqualified_initial_phase_is_unknown_and_valid_ground_is_observed(self):
        self.run_lua('''
            local h=make();assert(h.observer.phase=='unknown')
            for _, sample in ipairs({{}, {EFM_PHYSICAL_VALID=0,EFM_PHYSICAL_GENERATION=1},
                {EFM_PHYSICAL_VALID=1,EFM_PHYSICAL_GENERATION=0},
                {EFM_PHYSICAL_VALID=1,EFM_PHYSICAL_GENERATION=0/0},
                {EFM_PHYSICAL_VALID=1,EFM_PHYSICAL_GENERATION=math.huge},
                {EFM_PHYSICAL_VALID=1,EFM_PHYSICAL_GENERATION=1.5},
                {EFM_PHYSICAL_VALID=1,EFM_PHYSICAL_GENERATION=1,EFM_WEIGHT_ON_WHEELS='0'}}) do
                h.observer:observe_phase(sample);assert(h.observer.phase=='unknown')
            end
            h.observer:observe_phase({EFM_PHYSICAL_VALID=1,EFM_PHYSICAL_GENERATION=1,
                EFM_WEIGHT_ON_WHEELS=1})
            assert(h.observer.phase=='ground')
            h.observer:observe_phase({});assert(h.observer.phase=='unknown')
        ''')

    def test_explicit_approach_slot_label_is_not_overwritten_by_airborne_wow(self):
        self.run_lua('''
            local h=make();tick(h,10,'1|SLOT|approach')
            h.observer:observe_phase({EFM_PHYSICAL_VALID=1,EFM_PHYSICAL_GENERATION=2,
                EFM_WEIGHT_ON_WHEELS=0})
            assert(h.observer.phase=='approach')
        ''')

    def test_sequence_replay_is_idempotent_and_forward_gap_is_rejected(self):
        self.run_lua('''
            local h=make();tick(h,10,'1|BEGIN|cockpit.once')
            tick(h,10.1,'1|BEGIN|cockpit.once')
            assert(h.observer.count==1)
            assert(not pcall(tick,h,11,'3|END|PASS|skipped_ack'))
            assert(h.observer.active=='cockpit.once')
        ''')

    def test_duplicate_case_and_begin_while_active_are_rejected(self):
        self.run_lua('''
            local h=make();tick(h,10,'1|BEGIN|cockpit.one')
            assert(not pcall(tick,h,10.1,'2|BEGIN|cockpit.other'))
            tick(h,10.2,'1|BEGIN|cockpit.one');tick(h,11,'2|END|PASS|observed')
            assert(not pcall(tick,h,12,'3|BEGIN|cockpit.one'))
        ''')

    def test_multiline_or_trailing_protocol_is_not_silently_accepted(self):
        self.run_lua(r'''
            for _,request in ipairs({'1|BEGIN|cockpit.one\n2|SLOT|air',
                '1|BEGIN|cockpit.one|unexpected', '1|SLOT|air|unexpected'})do
                local h=make()
                assert(not pcall(tick,h,10,request),request)
            end
        ''')

    def test_identifiers_sequence_and_request_capacity_are_bounded(self):
        self.run_lua('''
            for _,request in ipairs({'10001|BEGIN|cockpit.one','1|BEGIN|bad',
                '1|BEGIN|cockpit.'..string.rep('a',100),string.rep('x',1025)})do
                local h=make();assert(not pcall(tick,h,10,request))
            end
            local h=make();h.observer.count=256
            assert(not pcall(tick,h,10,'1|BEGIN|cockpit.over_capacity'))
        ''')

    def test_clock_reversal_cannot_start_later_case_before_previous_end(self):
        self.run_lua('''
            local h=make();complete(h,'cockpit.first',10)
            assert(not pcall(tick,h,9,'3|BEGIN|cockpit.reversed'))
        ''')

    def test_empty_finish_and_active_finish_are_rejected(self):
        self.run_lua('''
            local h=make();assert(not pcall(tick,h,10,'1|FINISH|'))
            tick(h,10,'1|BEGIN|cockpit.pending')
            assert(not pcall(tick,h,11,'2|FINISH|'))
            assert(not h.done)
        ''')

    def test_unknown_verdict_and_scene_injection_are_rejected(self):
        self.run_lua('''
            local h=make();tick(h,10,'1|BEGIN|cockpit.verdict');tick(h,10.1)
            assert(not pcall(tick,h,11,'2|END|MAYBE|unknown'))
            assert(not pcall(tick,h,12,'2|FIXTURE|emitters'))
            local other=make()
            assert(not pcall(tick,other,10,"1|FIXTURE|air');evil()"))
            assert(#scenes==0)
        ''')

    def test_scene_whitelist_and_slot_have_no_autopilot_control(self):
        self.run_lua('''
            local h=make();tick(h,10,'1|FIXTURE|emitters')
            assert(#scenes==1 and scenes[1]:find("activate('emitters'",1,true))
            tick(h,11,'2|SLOT|air');assert(slots[1]==500 and h.observer.phase=='air')
            assert(h.resume_slot and h.ready_at==26 and not h.capture_hold and #h.queue==0)
            h:resume();h:resume();assert(spawn_count==1)
        ''')

    def test_explicit_io_failure_is_not_void_success(self):
        self.run_lua('''
            for _,mode in ipairs({'false','error'})do
                write_mode=mode;assert(not pcall(make))
            end
        ''')

    def test_failure_between_cases_must_not_report_prior_pass_as_overall_pass(self):
        self.run_lua('''
            local h=make();complete(h,'cockpit.before_fault',10)
            clock=12;h:stop('observer_fault')
            assert(h.done and files['/report.json']:find('"status":"FAIL"',1,true))
        ''')

    def test_failure_before_any_case_produces_nonempty_error_report(self):
        self.run_lua('''
            local h=make();h:stop('startup_fault')
            assert(h.done and #h.driver.results>=1)
            assert(files['/report.json']:find('"status":"FAIL"',1,true))
        ''')

    def test_stop_active_case_preserves_error_and_is_terminal_without_controls(self):
        self.run_lua('''
            local h=make();tick(h,10,'1|BEGIN|cockpit.active')
            clock=11;h:stop('export_failure');h:stop('again');h:frame()
            assert(h.done and #h.driver.results==1 and h.driver.results[1].status=='ERROR')
            assert(#h.queue==0 and #slots==0)
        ''')

    def test_report_io_failure_does_not_recur_each_frame(self):
        self.run_lua('''
            local h=make();local opens,original=0,io.open
            io.open=function(path,mode)
                if path=='/report.json' then opens=opens+1;return nil,'disk_full'end
                return original(path,mode)
            end
            pcall(h.stop,h,'failure');pcall(h.stop,h,'again');pcall(h.frame,h)
            assert(h.done and opens==1)
        ''')

    def test_actual_host_cockpit_branch_never_dispatches_capture_or_cleanup_controls(self):
        self.run_lua('''
            local h=make();h.capture_hold=true
            files['/test/Scripts/F22ConvoyTest/cockpit-request.txt']='1|BEGIN|cockpit.actual_host'
            h:frame();clock=10.2;h:frame()
            assert(h.observer.active=='cockpit.actual_host' and #h.queue==0)
            assert(files['/samples']:find('cockpit.actual_host',1,true))
            clock=11;h:stop('done');assert(h.done and #h.queue==0)
        ''')

    def test_host_cockpit_weapon_samples_include_actual_mission_receipts(self):
        self.run_lua('''
            local h=make()
            files['/test/Scripts/F22ConvoyTest/cockpit-request.txt']='1|BEGIN|cockpit.weapons.release'
            h:frame();clock=10.2;h:frame()
            assert(files['/samples']:find('"mission_sdb_shots":1',1,true))
            assert(files['/samples']:find('"mission_aam_shots":2',1,true))
            assert(files['/samples']:find('"mission_gun_bursts":3',1,true))
        ''')

    def test_skip_or_failure_cannot_become_passing_session(self):
        self.run_lua('''
            for verdict,overall in pairs({SKIP='INCOMPLETE',FAIL='FAIL',ERROR='FAIL'})do
                local h=make();tick(h,10,'1|BEGIN|cockpit.result');tick(h,10.1)
                tick(h,11,'2|END|'..verdict..'|explicit_reason');tick(h,12,'3|FINISH|')
                assert(files['/report.json']:find('"status":"'..overall..'"',1,true))
            end
        ''')

    def test_begin_records_no_preceding_case_sample_and_end_records_last_frame(self):
        self.run_lua('''
            local h=make();complete(h,'cockpit.first',10)
            local before=#files['/samples']
            tick(h,12,'3|BEGIN|cockpit.second')
            assert(#files['/samples']==before)
            tick(h,12.1);tick(h,13,'4|END|PASS|observed')
            local tail=files['/samples']:sub(before+1)
            assert(not tail:find('cockpit.first',1,true))
            assert(tail:find('"time":13',1,true) and tail:find('cockpit.second',1,true))
        ''')

    def test_slot_during_active_case_and_unknown_slot_are_rejected(self):
        self.run_lua('''
            local h=make();assert(not pcall(tick,h,10,'1|SLOT|other'))
            tick(h,10,'1|BEGIN|cockpit.keep_slot')
            assert(not pcall(tick,h,11,'2|SLOT|approach'))
            assert(#slots==0 and h.observer.phase=='unknown')
        ''')

    def test_registered_hook_routes_observer_fault_to_one_terminal_failure_without_controls(self):
        self.run_lua('''
            local h=make();local frames,stops,registrations=0,0,0;local broken=false
            function h:frame()
                if self.done then return end
                frames=frames+1
                if broken then error('observed_host_failure')end
                Host.frame(self)
            end
            function h:stop(reason)stops=stops+1;Host.stop(self,reason)end
            files['/test/Scripts/F22ConvoyTest/ConvoyTestRead.lua']='return "unused"'
            function dofile(path)
                if path:find('AllSystemsHost.lua',1,true)then
                    return {new=function(kind)assert(kind=='cockpit');return h end}
                end
                assert(path:find('ConvoyTestDriver.lua',1,true))
                return {new=function()error('legacy driver must remain inactive')end}
            end
            DCS.getMissionFilename=function()return '/missions/F22-All-Systems-AutoTest.miz'end
            DCS.setUserCallbacks=function(value)callbacks=value;registrations=registrations+1 end
            assert(loadstring(HookSource))();callbacks.onSimulationStart();callbacks.onSimulationFrame()
            broken=true;callbacks.onSimulationFrame();callbacks.onSimulationFrame()
            assert(registrations==1 and frames==2 and stops==1 and h.done and paused)
            assert(h.driver.results[1].status=='ERROR' and #h.queue==0)
            assert(h.driver.results[1].reason:find('observed_host_failure',1,true))
        ''')


if __name__ == '__main__':
    unittest.main()
