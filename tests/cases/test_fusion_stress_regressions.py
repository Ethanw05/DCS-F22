"""Stress-flight failures, with explicit synthetic motion where telemetry lacked it."""
import unittest
from test_fusion_association_upgrade import fixture
from test_fusion_presentation import picture_host
from test_fusion_lifecycle import store


class FusionStressRegressions(unittest.TestCase):
    def test_new_report_supplies_position_without_losing_ppli_membership(self):
        h = store()
        h.execute('''
            d.source=800;d.reporter=800;d.ppli=true;d.friendly=true;d.flight=true
            store:update(100,{datalink=batch({d})},true)
            other={};for k,v in pairs(d) do other[k]=v end
            other.reporter=801;other.ppli=false;other.friendly=false;other.flight=false
            other.n=d.n+1200;other.received=106;d.age=6
            store:update(106,{datalink=batch({d,other},2,1,106)},true)
            assert(#store.contacts==1)
            local t=store.contacts[1]
            assert(t.datalink.reporter==801 and t.datalink.time==106)
            assert(t.affiliation==3 and t.friendly_protected and t.flight)
            assert(t.donor_identity_evidence[1].time==100)
        ''')

    def test_distinct_recorded_participants_cannot_merge_in_close_formation(self):
        h = fixture()
        # IDs/positions from t=20 in the 29 October stress flight. Velocity was
        # absent from that log; equal synthetic velocity isolates the identity rule.
        h.execute('''
            a=donor(16808704,16808704,-286051,449883);a.u=8907.2
            b=donor(16808960,16808960,-285657.1,449766.3);b.u=8868.5
            a.ppli=true;b.ppli=true;a.friendly=true;b.friendly=true
            run(100,nil,{a,b})
            assert(a.picture_source~=b.picture_source)
            f=rf(16808960,0);a.az=0;b.az=.001
            run(100,nil,{a,b},{f})
            assert(a.picture_source~=b.picture_source)
            assert(a.picture_source~=f.picture_source)
        ''')

    def test_unchanged_report_keeps_proven_radar_pair_during_turn_before_coast(self):
        h = fixture()
        h.execute('''
            r=radar(1,20000,0);d=donor(91,800,20000,0)
            run(100,{r},{d});old=r.picture_source
            r.time=106;r.n=20500;r.e=900;r.vn=0;r.ve=200
            run(106,{r},{d})
            assert(r.picture_source==old and d.picture_source==old)
            d.time=106;d.received=106;d.n=40000
            run(106,{r},{d});assert(r.picture_source~=d.picture_source)
        ''')

    def test_stale_report_does_not_hitchhike_on_reassociated_rf_identity(self):
        h = fixture()
        h.execute('''
            r=radar(1,20000,0);d=donor(91,800,20000,0);f=rf(999,0)
            run(100,{r},{d},{f})
            assert(r.picture_source==d.picture_source and f.picture_source==d.picture_source)
            -- The old donor survives on an RF bearing, but the bearing now
            -- matches a different distant fresh donor (the flight's t=46 case).
            f.time=114;f.bearing_origin.time=114
            other=donor(92,801,50000,0);other.time=114;other.received=114
            run(114,nil,{d,other},{f})
            assert(d.picture_source~=other.picture_source)
        ''')

    def test_fresh_donor_gets_map_slot_ahead_of_older_stale_tracks(self):
        h = picture_host()
        h.execute('''
            tracks={}
            for j=1,25 do
                local t={source=j,age=20,az=0,el=0,affiliation=-1,signal=0,observations={}}
                t.datalink={time=80,received=80,n=10000+j*100,u=1000,e=0,
                    vn=0,vu=0,ve=0,link=1,reporter=7,observation_known=false}
                if j==25 then t.datalink.time=100;t.datalink.received=100;t.age=0 end
                tracks[j]=t
            end
            situation:update(100,tracks,true)
            overview:update(100,tracks,true,false,nil)
            assert(get('F22_TSD_DL_01_SOURCE')==25)
            assert(get('F22_DEF_OV_01_SOURCE')==25)
        ''')


if __name__ == '__main__':
    unittest.main()
