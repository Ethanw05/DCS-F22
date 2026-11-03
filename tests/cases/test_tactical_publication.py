"""Retired Lua publisher reference: sparse writes, commits and retirement."""
import sys
import unittest
from host import Host, ROOT

sys.path.insert(0, str(ROOT / 'tools'))
from benchmark_tactical_publication import workload


def fixture(count=16):
    h = Host()
    h.tactical_reference()
    setup = workload(count).replace("picture=dofile", '''
write_log={}
local publish=put
function put(key,value)
    if key:match('^F22_TACTICAL_')then
        write_log[#write_log+1]={key,value}
        if key==fail_field then error('publication interrupted')end
    end
    publish(key,value)
end
picture=dofile''')
    h.execute(setup)
    h.execute("metadata=dofile(LockOn_Options.script_path..'Systems/Radar_Contact_Metadata.lua')")
    return h


class TacticalPublication(unittest.TestCase):
    def test_unchanged_empty_picture_advances_header_without_rewriting_slots(self):
        h = fixture(0)
        h.execute('''
            step(1);local sequence=values.F22_TACTICAL_SEQUENCE
            packet_writes=0;write_log={};step(2)
            assert(packet_writes==0)
            assert(values.F22_TACTICAL_COUNT==0 and values.F22_TACTICAL_TIME==100.1)
            assert(values.F22_TACTICAL_SEQUENCE==sequence+2)
            assert(write_log[1][1]=='F22_TACTICAL_SEQUENCE' and write_log[1][2]%2==1)
            assert(write_log[#write_log][1]=='F22_TACTICAL_SEQUENCE' and write_log[#write_log][2]%2==0)
        ''')

    def test_changed_direction_and_selection_reach_existing_reader_immediately(self):
        h = fixture(1)
        h.execute('''
            step(1)
            values.F22_RADAR_TACTICAL_01_AZ=.2
            values.F22_RADAR_TACTICAL_01_SELECTED=1
            step(2)
            assert(values.F22_TACTICAL_01_AZ==.2 and values.F22_TACTICAL_01_SELECTED==1)
            local record=metadata.read(get,100.1,1)[1]
            assert(record and record.source==values.F22_TACTICAL_01_SOURCE)
            assert(values.F22_TACTICAL_01_WEAPON_AUTHORITY==0)
        ''')

    def test_power_loss_clears_all_published_tracks_and_recovery_repopulates(self):
        h = fixture(64)
        h.execute('''
            step(1);assert(values.F22_TACTICAL_COUNT==64 and values.F22_TACTICAL_OVERFLOW>0)
            picture:update(100.1,{},false)
            assert(values.F22_TACTICAL_COUNT==0 and values.F22_TACTICAL_OVERFLOW==0)
            for i=1,64 do
                local p=string.format('F22_TACTICAL_%02d_',i)
                assert(values[p..'VALID']==0 and values[p..'SOURCE']==0)
                assert(values[p..'RADAR_SOURCE']==0 and values[p..'RF_POWER_VALID']==0)
                assert(values[p..'OPTICAL']==0 and values[p..'AGE']==999)
            end
            step(3);assert(values.F22_TACTICAL_COUNT==64)
        ''')

    def test_reset_republishes_every_field_even_if_host_storage_was_cleared(self):
        h = fixture(0)
        h.execute('''
            step(1)
            values.F22_TACTICAL_64_AGE=0
            packet_writes=0;picture:reset()
            assert(packet_writes==64*54 and values.F22_TACTICAL_64_AGE==999)
        ''')

    def test_interrupted_write_does_not_commit_or_poison_next_attempt(self):
        h = fixture(1)
        h.execute('''
            step(1)
            values.F22_RADAR_TACTICAL_01_AZ=.2
            fail_field='F22_TACTICAL_01_AZ'
            assert(not pcall(step,2))
            assert(values.F22_TACTICAL_SEQUENCE%2==1)
            assert(next(metadata.read(get,100.1,1))==nil)
            fail_field=nil;step(3)
            assert(values.F22_TACTICAL_SEQUENCE%2==0 and values.F22_TACTICAL_01_AZ==.2)
            assert(metadata.read(get,100.15,1)[1]~=nil)
        ''')

    def test_stale_snapshot_and_mid_read_commit_change_still_reject_metadata(self):
        h = fixture(1)
        h.execute('''
            step(1);step(2)
            assert(metadata.read(get,100.1,1)[1]~=nil)
            assert(next(metadata.read(get,100.5,1))==nil)
            local function torn(key)
                local value=get(key)
                if key=='F22_TACTICAL_01_SOURCE'then
                    values.F22_TACTICAL_SEQUENCE=values.F22_TACTICAL_SEQUENCE+2
                end
                return value
            end
            assert(next(metadata.read(torn,100.1,1))==nil)
        ''')


if __name__ == '__main__':
    unittest.main()
