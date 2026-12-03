"""Native IFF radar consumer: actual request/apply/system and pilot presentation."""
import unittest
from host import Host, ROOT
from test_iff_provider import native_frame
from test_radar_source_contract import system_host, current_frame, observation
from test_radar_pilot_presentation import page_host, visible, array


class RadarIFFConsumer(unittest.TestCase):
    def make(self):
        h=Host()
        native_frame(h)
        iff=h.load('Systems/Radar_IFF.lua').new()
        computer=h.load('Systems/Radar_Computer.lua').new()
        computer.power,computer.clock=True,10
        computer.update(computer,0,h.lua.table_from([observation(h,source=42,degrees=0)]),1,True)
        iff.update(iff,10,True)
        return h,iff,computer

    def test_positive_matching_reply_applies_to_owned_track(self):
        h,iff,c=self.make()
        self.assertFalse(iff.enabled(iff))
        native_frame(h,request=iff.accepted_request,active=True,source=42)
        iff.update(iff,10,True)
        iff.apply(iff,c,1,10)
        track=c.source(c,42)
        self.assertTrue(iff.enabled(iff))
        self.assertEqual(track.iff,1)
        self.assertTrue(track.iff_identity_unknown)
        self.assertEqual(track.iff_received,10)
        # A redisplayed packet cannot renew friendly retention from receipt.
        iff.apply(iff,c,1,11)
        self.assertEqual(track.iff_friend_until,40)

    def test_context_radar_epoch_and_clock_revoke_native_identity(self):
        for change in ['context','radar','clock']:
            h,iff,c=self.make()
            native_frame(h,request=iff.accepted_request,active=True,source=42)
            iff.update(iff,10,True);iff.apply(iff,c,1,10)
            if change=='context':
                native_frame(h,epoch=8)
                iff.update(iff,10,True)
            iff.apply(iff,c,2 if change=='radar' else 1,9 if change=='clock' else 10)
            self.assertEqual(c.source(c,42).iff,-1,change)

    def test_unmatched_requests_nonpositive_or_unassociated_tracks_cannot_identify(self):
        for change in ['request','generation','raw','association','measurement']:
            h,iff,c=self.make()
            native_frame(h,request=iff.accepted_request+(change=='request'),active=True,source=42,
                         raw=2 if change=='raw' else 1)
            track=c.source(c,42)
            if change=='association': track.association_valid=False
            if change=='measurement': track.measurement_source=1
            iff.update(iff,10,True);iff.apply(iff,c,2 if change=='generation' else 1,10)
            self.assertEqual(track.iff,-1,change)

    def test_manual_and_los_saved_controls_keep_eight_second_request(self):
        for mode,command in [(2,10619),(3,10625)]:
            h=system_host();current_frame(h,10);native_frame(h)
            h.env.SetCommand(10631,14.375) # Disable AUTO with preserved routing.
            h.update();h.env.SetCommand(command,1)
            self.assertEqual(h.get('F22_IFF_CONTROL_MODE'),mode)
            self.assertEqual(h.get('F22_IFF_CONTROL_STARTED'),10)
            self.assertEqual(h.get('F22_IFF_CONTROL_EXPIRES'),18)
            self.assertEqual(h.get('F22_RADAR_IFF_ON'),0)

    def test_actual_system_publishes_native_identity_without_source_timestamp(self):
        h=system_host();current_frame(h,10);native_frame(h);h.update()
        request=h.get('F22_IFF_CONTROL_REQUEST')
        self.assertGreater(request,0)
        current_frame(h,10.1,4);native_frame(h,now=10.1,request=request,active=True,source=42)
        h.update()
        self.assertEqual(h.get('F22_RADAR_IFF_ON'),1)
        self.assertEqual(h.get('F22_RADAR_TACTICAL_01_FRIENDLY'),1)
        self.assertEqual(h.get('F22_RADAR_TACTICAL_01_IDENTITY_KNOWN'),0)
        self.assertEqual(h.get('F22_RADAR_TACTICAL_01_IDENTITY_TIME'),-100)

    def test_provider_fault_does_not_preserve_enabled_state(self):
        h,iff,c=self.make()
        for source in ["error('fault')","return nil","return {schema=1,available=true}"]:
            iff.provider.sample=h.lua.eval('function() '+source+' end')
            iff.update(iff,10,True)
            self.assertFalse(iff.enabled(iff))
            self.assertFalse(iff.provider_ready)

    def test_ufc_transponder_toggle_and_native_status_are_separate(self):
        h=Host()
        h.seed({'MAIN_POWER':1})
        h.execute("""
            events={}
            ui=dofile(LockOn_Options.script_path..'Systems/UFC_Controller.lua').new(
                function(k)return get_param_handle(k):get()end,
                function(k,v)get_param_handle(k):set(v)end,
                function(owner,command,value)events[#events+1]={owner,command,value}end,{})
            ui:open('IFF')
        """)
        ui=h.env.ui
        for requested,ready,host,label in [(1,0,0,'XPDR UNAV'),(1,0,1,'XPDR WAIT'),
                                           (1,1,1,'XPDR ACTIVE'),(0,0,1,'XPDR OFF')]:
            h.seed(dict(F22_IFF_RESPONDER_REQUESTED=requested,F22_IFF_RESPONDER_READY=ready,
                        F22_IFF_RESPONDER_HOST_READY=host))
            ui.update(ui,0)
            self.assertEqual(h.get('F22_UFC_ROW_5'),label)
            ui.option(ui,5)
            self.assertEqual(len(h.env.events),0)
        ui.option(ui,4)
        self.assertEqual([list(h.env.events[i].values()) for i in [1,2]],
                         [['RWR_SYSTEM',11130,1],['RWR_SYSTEM',11130,0]])

    def test_independent_fusion_friendly_protection_survives_unavailable_iff(self):
        h = Host()
        iff = h.load('Systems/Radar_IFF.lua').new()
        store = h.load('Systems/Tactical_Tracks.lua').new()
        h.env.store = store
        h.execute("""
            store:update(10,{radar={sequence=2,time=10,epoch=1,contacts={{
                source=42,age=0,az=0,el=0,range=20000,n=20000,u=5000,e=0,
                measurement_source=2,friendly=true,identity_known=true,identity_time=9.8,
                vn=0,vu=0,ve=0,velocity_valid=true}}}},true)
        """)
        first = next(iter(store.contacts.values()))
        self.assertTrue(first.friendly_protected)
        self.assertEqual(first.identity_evidence.radar.time, 9.8)
        iff.update(iff, 10, True)
        iff.request(iff, 'interrogate_los', 10, 0, 0)
        store.update(store, 10.1, h.lua.table(), True)
        retained = next(iter(store.contacts.values()))
        self.assertTrue(retained.friendly_protected)
        self.assertFalse(retained.identity_conflict)
        self.assertEqual(retained.identity_evidence.radar.time, 9.8)
        self.assertEqual(iff.identity, -1)
        self.assertFalse(iff.enabled(iff))

    def test_current_pmfd_uses_write_only_port_and_static_unavailable_gate(self):
        source = (ROOT/'Cockpit/Scripts/PMFD_CENTER/radar_format.lua').read_text(encoding='utf-8-sig')
        for aspect in (1, .7):
            h, baseline = page_host(aspect=aspect)
            h.execute(source)('IFF_PAGE', 'IFF_', 'IFF_DETAIL')
            records = {record.name: record for _, record in h.state.elements.items()
                       if record.added and record.name and record.name.startswith('IFF_')}
            labels = [name for name, record in records.items() if record.value == 'IFF UNAV']
            self.assertEqual(len(labels), 1)
            label = records[labels[0]]
            self.assertEqual(array(label.formats), [])
            self.assertAlmostEqual(label.init_pos[1], .79*.95*min(1, aspect))
            self.assertAlmostEqual(label.init_pos[2], .875*.95*min(1, aspect))
            h.seed(dict(MFD_OPACITY=1, IFF_PAGE=1, F22_AG_RADAR_PAGE=0,
                        F22_RADAR_IFF_REQUESTED=1, F22_RADAR_IFF_UNAVAILABLE=1))
            self.assertTrue(visible(h, records, labels[0]))
            for field in ('F22_RADAR_IFF_REQUESTED', 'F22_RADAR_IFF_UNAVAILABLE', 'IFF_PAGE'):
                h.seed({field: 0})
                self.assertFalse(visible(h, records, labels[0]))
                h.seed({field: 1})
            h.seed({'F22_AG_RADAR_PAGE': 1})
            self.assertFalse(visible(h, records, labels[0]))


if __name__ == '__main__':
    unittest.main()
