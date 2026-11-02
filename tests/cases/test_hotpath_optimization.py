"""History boundary accuracy and live controls under cached presentation."""
import unittest
from host import Host


class RadarHistory(unittest.TestCase):
    def fixture(self):
        h = Host()
        h.execute('''
            H=dofile(LockOn_Options.script_path..'Systems/Tactical_Radar_History.lua')
            store=H.new();batch={epoch=1,contacts={[7]={}}}
            function append(t)
                local o=batch.contacts[7]
                o.time=t;o.n=100+20*t;o.u=5000-2*t;o.e=-300+3*t;o.position_sigma_m=10
                store:update(batch,t)
            end
        ''')
        return h

    def test_wrapped_history_preserves_exact_samples_and_interpolation(self):
        h = self.fixture()
        h.execute('''
            for i=1,513 do append(i/8) end
            local history=store.tracks[7]
            assert(history.count==128)
            for i=386,513 do
                local t=i/8
                local p=H.at(history,t)
                assert(p.time==t and p.n==100+20*t and p.u==5000-2*t and p.e==-300+3*t)
                if i<513 then
                    local at=t+.0625;local q=H.at(history,at)
                    assert(q.time==at and q.n==100+20*at and q.u==5000-2*at and q.e==-300+3*at)
                    assert(math.abs(q.position_sigma_m-(10+math.sqrt(100*.125^3/3)))<1e-12)
                end
            end
            assert(H.at(history,386/8-.001)==nil and H.at(history,513/8+.001)==nil)
        ''')

    def test_empty_single_gapped_invalid_and_retired_history(self):
        h = self.fixture()
        h.execute('''
            assert(H.at(nil,1)==nil)
            assert(H.at({count=0},1)==nil)
            append(10)
            assert(H.at(store.tracks[7],10).time==10)
            assert(H.at(store.tracks[7],9.9)==nil)
            assert(H.at(store.tracks[7],10.1)==nil)
            append(10.5)
            assert(H.at(store.tracks[7],10.25))
            append(11.1)
            assert(H.at(store.tracks[7],10.8)==nil)
            for _,v in ipairs({0/0,math.huge,-math.huge}) do assert(H.at(store.tracks[7],v)==nil) end
            batch.epoch=2;append(2)
            assert(H.at(store.tracks[7],10)==nil)
            batch.contacts={};store:update(batch,3)
            assert(store.tracks[7]==nil)
        ''')

    def test_full_history_lookup_has_bounded_sample_reads(self):
        h = self.fixture()
        h.execute('''
            for i=1,128 do append(i/8) end
            local history=store.tracks[7];local samples=history.samples;local reads=0
            history.samples=setmetatable({}, {__index=function(_,k) reads=reads+1;return samples[k] end})
            for i=1,127 do
                reads=0;assert(H.at(history,i/8+.0625));assert(reads<=10)
            end
        ''')

    def test_rf_scratch_does_not_modify_history_or_survive_a_failed_estimate(self):
        h = self.fixture()
        h.execute('''
            local RF=dofile(LockOn_Options.script_path..'Systems/Tactical_RF_Association.lua')
            local radar={time=10,n=20000,u=0,e=0,vn=0,vu=0,ve=0,
                velocity_valid=true,position_sigma_m=10,velocity_sigma_mps=2}
            local history={head=2,count=2,samples={
                {time=9.8,n=20000,u=0,e=0,position_sigma_m=10},
                {time=10,n=20000,u=0,e=0,position_sigma_m=10}}}
            local rf={time=9.9,general=1,bearing_origin={time=9.9,n=0,u=0,e=0},world={1,0,0}}
            local held=H.at(history,9.9)
            assert(RF.match(radar,rf,10,history,false))
            radar.e=20000
            assert(not RF.match(radar,rf,10,nil,true))
            radar.vn=0/0
            assert(not RF.match(radar,rf,10,nil,true))
            assert(RF.match(radar,rf,10,history,false))
            assert(held.n==20000 and held.e==0 and held.time==9.9)
            assert(history.samples[1].time==9.8 and history.samples[2].time==10)
            assert(history.samples[1].e==0 and history.samples[2].e==0)
        ''')


class DisplayCaching(unittest.TestCase):
    def fixture(self):
        h = Host()
        h.seed({'HUD_MODE': 2, 'F22_RADAR_SEARCH_WIDTH_DEG': 120, 'F22_RADAR_SEARCH_HEIGHT_DEG': 40})
        h.execute('''
            acquisitions,writes=0,0
            local native=get_param_handle
            function counted(name)
                acquisitions=acquisitions+1
                local p=native(name)
                return {get=function()return p:get()end,set=function(_,v)writes=writes+1;p:set(v)end}
            end
            c=dofile(LockOn_Options.script_path..'Systems/MFD_Controller.lua').new(counted,
                function(_,command,value)dispatch_action(nil,command,value)end,function()end)
            c:update(true,false)
        ''')
        return h

    def test_stable_updates_do_not_reacquire_handles_or_republish_labels(self):
        h = self.fixture()
        h.execute('''
            acquisitions=0;writes=0
            for i=1,100 do c:update(true,false) end
            assert(acquisitions==0)
            assert(writes<20000)
        ''')
        self.assertEqual(h.get('F22_MFD_PMFD_KEY_19'), 'HT 40')
        h.seed({'F22_RADAR_SEARCH_HEIGHT_DEG': 20})
        h.execute('c:update(true,false)')
        self.assertEqual(h.get('F22_MFD_PMFD_KEY_19'), 'HT 20')

    def test_conditional_dependencies_change_without_waiting_for_a_page_change(self):
        h = self.fixture()
        h.seed({'HUD_MODE': 7, 'HUD_AG_SUBMODE': 3, 'F22_AG_GAIN_INDEX': 1,
                'F22_AG_RANGE_AVAILABLE': 1, 'F22_AG_MODE': 1, 'F22_AG_EXPANSION': 0})
        h.execute('c:update(true,false)')
        self.assertEqual(h.get('F22_MFD_PMFD_KEY_14'), 'RNG+')
        h.seed({'F22_AG_RANGE_AVAILABLE': 0, 'F22_AG_OPTIONS_AVAILABLE': 1, 'F22_AG_EXPANSION': 3})
        h.execute('c:update(true,false)')
        self.assertEqual(h.get('F22_MFD_PMFD_KEY_14'), '')
        self.assertEqual(h.get('F22_MFD_PMFD_SEL_5'), 1)
        h.seed({'HUD_MODE': 2})
        h.execute('c:update(true,false)')
        self.assertEqual(h.get('F22_MFD_PMFD_KEY_14'), 'RNG+')
        self.assertEqual(h.get('F22_MFD_PMFD_KEY_7'), 'RWS/TWS')

    def test_live_selection_changes_publish_without_repeating_unchanged_values(self):
        h = self.fixture()
        h.seed({'F22_NAV_SOURCE': 0, 'F22_NAV_SEQUENCE_VISIBLE': 0})
        h.execute('c:update(true,false);writes=0;c:update(true,false);stable_writes=writes')
        self.assertEqual(h.get('F22_MFD_LMFD_SEL_6'), 1)
        h.seed({'F22_NAV_SOURCE': 1, 'F22_NAV_SEQUENCE_VISIBLE': 1})
        h.execute('writes=0;c:update(true,false);changed_writes=writes')
        self.assertEqual(h.get('F22_MFD_LMFD_SEL_6'), 0)
        self.assertEqual(h.get('F22_MFD_LMFD_SEL_7'), 1)
        self.assertEqual(h.get('F22_MFD_LMFD_SEL_1'), 1)
        self.assertEqual(h.env.changed_writes - h.env.stable_writes, 3)
        h.execute('c:select(1,0)')
        self.assertEqual(h.get('F22_MFD_LMFD_SEL_7'), 0)

    def test_power_changes_and_panel_selection_update_labels_immediately(self):
        h = self.fixture()
        h.execute('c:update(false,true)')
        self.assertEqual(h.get('F22_MFD_PMFD_KEY_13'), '')
        h.execute('c:update(true,false);c:select(4,0)')
        self.assertEqual(h.get('F22_MFD_PMFD_KEY_1'), 'TSD')
        h.execute('c:select(4,1)')
        self.assertEqual(h.get('F22_MFD_PMFD_KEY_1'), '')
        self.assertEqual(h.get('F22_MFD_PMFD_KEY_7'), 'RWS/TWS')

    def test_rebuilt_descriptors_preserve_the_held_buttons_release_owner(self):
        h = self.fixture()
        h.execute('c:button(4,18,true)')
        h.seed({'F22_RADAR_SEARCH_HEIGHT_DEG': 10})
        h.execute('c:update(true,false);c:button(4,18,false)')
        actions = [(r['command'], r['value']) for r in h.state.actions.values()]
        self.assertIn((10614, 1), actions)
        self.assertIn((10614, 0), actions)

    def test_cached_descriptors_match_fresh_builds_across_formats_and_inputs(self):
        h = Host()
        h.execute('''
            local C=dofile(LockOn_Options.script_path..'Systems/MFD_Controls.lua')
            local values={};local function get(k)return values[k] or 0 end
            local cached=C.cached(get)
            local fields={'label','action','value','device','command','home','selected',
                'view','condition','parameter','selected_parameter','selected_value','track_step'}
            for _,mode in ipairs({1,2,5,7}) do
                values.HUD_MODE=mode
                for _,page in ipairs({0,1,6,7,8,9,10,11,12,13,14}) do
                    for view=0,6 do
                        for state=0,3 do
                            values.F22_AG_GAIN_INDEX=state;values.F22_AG_MODE=state
                            values.F22_AG_RANGE_AVAILABLE=state%2
                            values.F22_AG_FAST_AVAILABLE=state%2;values.F22_AG_INTL_AVAILABLE=(state+1)%2
                            values.F22_CM_MODE=state;values.F22_CM_READY=state%2
                            values.F22_CM_AWAITING_CONSENT=(state+1)%2
                            values.F22_RADAR_SEARCH_HEIGHT_DEG=10*(state+1)
                            local a,b=cached:read(page,view),C.for_page(page,view,get)
                            for button=1,20 do
                                assert((a[button]~=nil)==(b[button]~=nil))
                                if a[button] then
                                    for _,key in ipairs(fields) do assert(a[button][key]==b[button][key],key) end
                                end
                            end
                        end
                    end
                end
            end
        ''')


if __name__ == '__main__':
    unittest.main()
