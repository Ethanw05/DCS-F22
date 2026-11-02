"""Per-pass RF estimate reuse must preserve observation time, identity and geometry."""
import unittest
from test_fusion_association_upgrade import fixture


class FusionPerformance(unittest.TestCase):
    def test_position_buffers_do_not_alias_default_snapshots_or_retain_optional_metadata(self):
        h = fixture()
        h.execute('''
            local D=dofile(LockOn_Options.script_path..'Systems/Datalink_Tracks.lua')
            local d=donor(1,800,20000,0)
            local first=D.position(d,100);local second=D.position(d,101)
            assert(first~=second and first.n==20000 and second.n==20200)
            local buffer={}
            assert(D.position(d,101,buffer)==buffer and buffer.received==100)
            d.observation_known=true;d.received=nil
            assert(D.position(d,102,buffer)==buffer)
            assert(buffer.received==nil and buffer.receive_age==nil and buffer.observation_known==true)
            d.vn=0/0;assert(D.position(d,102,buffer)==nil)
            assert(first.n==20000 and second.n==20200)
        ''')

    def test_shared_reception_time_uses_one_history_read_per_radar_entry(self):
        h = fixture()
        h.execute('''
            local original=dofile;history_reads=0
            function dofile(path)
                local m=original(path)
                if path:match('Tactical_Radar_History.lua$')then
                    local at=m.at
                    function m.at(...)history_reads=history_reads+1;return at(...)end
                end
                return m
            end
            A=dofile(LockOn_Options.script_path..'Systems/Tactical_Association.lua').new()
            local r=radar(1,20000,0);r.vn=0
            local emitters={}
            for i=1,16 do emitters[i]=rf(100+i,(i-1)*.1) end
            run(100,{r},nil,emitters)
            assert(history_reads==1)
            run(100,{r},nil,emitters)
            assert(history_reads==2) -- Same clock still starts a fresh pass.
        ''')

    def test_changed_observation_at_same_clock_cannot_reuse_old_geometry(self):
        h = fixture()
        h.execute('''
            d=donor(1,800,20000,0);f=rf(99,0)
            run(100,nil,{d},{f});assert(d.picture_source==f.picture_source)
            d.e=10000
            run(100,nil,{d},{f});assert(d.picture_source~=f.picture_source)
            d.e=0;d.n=0/0
            run(100,nil,{d},{f});assert(d.picture_source~=f.picture_source)
            d.n=20000;d.epoch=2
            run(100,nil,{d},{f});assert(d.picture_source==f.picture_source)
        ''')

    def test_equal_timestamps_do_not_share_different_rf_origins_or_directions(self):
        h = fixture()
        h.execute('''
            d=donor(1,800,20000,0);d.vn=0
            f1=rf(99,0);f2=rf(100,0)
            f2.bearing_origin.e=10000
            run(100,nil,{d},{f1,f2})
            assert(d.picture_source==f1.picture_source and d.picture_source~=f2.picture_source)
            f1.world={0,0,1};f2.bearing_origin.e=0
            f1.time=100.1;f2.time=100.1
            f1.bearing_origin.time=100.1;f2.bearing_origin.time=100.1
            run(100.1,nil,{d},{f1,f2})
            assert(d.picture_source==f2.picture_source and d.picture_source~=f1.picture_source)
        ''')

    def test_distinct_reception_epochs_are_reprojected_independently(self):
        h = fixture()
        h.execute('''
            d=donor(1,800,20000,0);d.vn=0;d.ve=200
            f1=rf(99,0);f2=rf(100,.3)
            f2.bearing_origin.time=106;f2.bearing_origin.e=1200
            run(106,nil,{d},{f1,f2})
            assert(d.picture_source==f1.picture_source and d.picture_source~=f2.picture_source)
            f2.world={1,0,0};f2.az=0
            A:reset();run(106,nil,{d},{f1,f2})
            assert(d.picture_source~=f1.picture_source and d.picture_source~=f2.picture_source)
        ''')

    def test_cooperative_identity_cone_does_not_change_other_rf_cones(self):
        h = fixture()
        h.execute('''
            d=donor(800,800,20000,0);d.ppli=true;d.friendly=true;d.vn=0
            f=rf(800,math.rad(5));other=rf(999,math.rad(5))
            run(100,nil,{d},{f,other})
            assert(d.picture_source==f.picture_source and d.picture_source~=other.picture_source)
            d.ppli=false;d.friendly=false
            A:reset();run(100,nil,{d},{f})
            assert(d.picture_source~=f.picture_source)
        ''')


if __name__ == '__main__':
    unittest.main()
