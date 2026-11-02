"""Real UFC presentation, live actions and transaction timing with Lua 5.1 ports."""
import unittest
from host import Host


def cockpit():
    h = Host()
    h.execute('''
        values={MAIN_POWER=1,HUD_WP_INDEX=1,F22_NAV_FIX_GEO_VALID=1,F22_MISSION_ROUTE_GENERATION=1,
            F22_TCN_CHANNEL=1,F22_ILS_FREQ_KHZ=110300,F22_ALT_PRESSURE_MMHG=760,
            F22_SMS_PROGRAM_PAGE=1,F22_SMS_LABEL=1,F22_SMS_PROFILE=1,F22_SMS_SELECTED_INDEX=1}
        read_keys={};commands={}
        function read(key) read_keys[key]=true;return values[key] or 0 end
        function write(key,value) values[key]=value end
        function send(owner,command,value) commands[#commands+1]={owner,command,value} end
        c=dofile(LockOn_Options.script_path..'Systems/UFC_Controller.lua').new(read,write,send)
        builds=0
        local rows=c.rows
        function c:rows(get) builds=builds+1;return rows(self,get) end
    ''')
    return h


class UfcPresentation(unittest.TestCase):
    def test_stable_rows_reuse_but_live_labels_and_conditional_inputs_refresh(self):
        h = cockpit()
        h.execute('''
            c:open('NAV',true);local before=builds
            for i=1,100 do c:update(.006) end
            assert(builds==before)
            values.F22_NAV_CRS_TEXT='CRS 270';c:update(.006)
            assert(values.F22_UFC_ROW_3=='CRS 270' and builds==before+1)
            c:open('IFF',true)
            values.F22_IFF_RESPONDER_REQUESTED=1;c:update(.006)
            assert(values.F22_UFC_ROW_5=='XPDR UNAV')
            values.F22_IFF_RESPONDER_HOST_READY=1;c:update(.006)
            assert(values.F22_UFC_ROW_5=='XPDR WAIT')
            values.F22_IFF_RESPONDER_READY=1;c:update(.006)
            assert(values.F22_UFC_ROW_5=='XPDR ACTIVE')
        ''')

    def test_every_page_matches_fresh_rows_as_its_read_inputs_change(self):
        h = cockpit()
        h.execute('''
            local pages={'','NAV','NAV SETUP','GINS REFERENCES','GINS ALIGN','NAV QUALITY','MARK/TIME',
                'TIME','HEADING','STPT','ALT','ALT DISPLAY','RECOVERY','AP','STORES','IFF','OTHR',
                'AUDIO','PREFS','COM1','COM2','COM3','COM SETUP','COM MENU','DVR','HUD'}
            comparisons=0
            local function compare()
                c:update(.006)
                local fresh=c:rows()
                for i=1,5 do assert(values['F22_UFC_ROW_'..i]==(fresh[i] and fresh[i].label or '')) end
                comparisons=comparisons+1
            end
            for _,page in ipairs(pages) do
                c:open(page,true);compare();compare()
                read_keys={};c:rows()
                local keys={}
                for key in pairs(read_keys) do keys[#keys+1]=key end
                for _,key in ipairs(keys) do
                    local old=values[key]
                    for _,value in ipairs({0,1,2}) do values[key]=value;compare() end
                    values[key]=old;compare()
                end
            end
            assert(comparisons>200)
        ''')

    def test_actions_read_current_inputs_even_before_next_display_update(self):
        h = cockpit()
        h.execute('''
            values.F22_GINS_NAV_SOURCE=1;c:open('GINS REFERENCES',true)
            values.F22_GINS_NAV_SOURCE=2
            c:option(1)
            assert(values.F22_ENTRY_GUIDANCE_VALUE==1)
            assert(values.F22_ENTRY_GUIDANCE_COMMAND==11850)
        ''')

    def test_pending_acknowledgement_timeout_and_ap_off_run_at_full_cadence(self):
        h = cockpit()
        h.execute('''
            c:open('NAV',true);local before=builds;polls=0;accepted=0
            c.pending={started=c.clock,read=function() polls=polls+1;return polls==10 end,
                accept=function() accepted=accepted+1 end}
            for i=1,10 do c:update(.006) end
            assert(polls==10 and accepted==1 and c.pending==nil and builds==before)
            assert(values.F22_UFC_SCRATCH=='ENTERED')
            c.pending={started=c.clock,read=function() return false end}
            for i=1,4 do c:update(.25) end
            assert(c.pending~=nil)
            c:update(.006);assert(c.pending==nil and values.F22_UFC_SCRATCH=='NO RESPONSE')
            values.F22_AP_OFF_SEQUENCE=1;c:ap_off()
            values.F22_AP_OFF_SEQUENCE=2;c:update(.006)
            assert(values.F22_UFC_SCRATCH=='AP / AT OFF')
        ''')

    def test_draft_modifiers_power_loss_and_status_pages_stay_live(self):
        h = cockpit()
        h.execute('''
            c:open('STPT',true);c:option(2)
            assert(values.F22_UFC_ROW_5=='HEMI N')
            c:option(5);assert(values.F22_UFC_ROW_5=='HEMI S')
            c:open('HUD',true);c.status='';c:update(.006)
            assert(values.F22_UFC_SCRATCH=='USE DISPLAY CONTROLS')
            c:open('DVR',true);c.status='';c:update(.006)
            assert(values.F22_UFC_SCRATCH=='DVR UNAVAILABLE')
            c:open('NAV',true);values.MAIN_POWER=0;c:update(.006)
            assert(values.F22_UFC_VISIBLE==0 and values.F22_UFC_ROW_1=='')
            values.MAIN_POWER=1;c:open('NAV',true)
            assert(values.F22_UFC_ROW_1=='TCN 001')
        ''')

    def test_dependency_capacity_falls_back_without_retaining_stale_rows(self):
        h = Host()
        h.execute('''
            local value=1;local builds=0
            local function read(key) return key==65 and value or 0 end
            local cache=dofile(LockOn_Options.script_path..'Systems/UFC_Presentation.lua').new(read)
            local owner={page='TEST'}
            function owner:rows(get)
                builds=builds+1
                for i=1,64 do get(i) end
                return {{label=tostring(get(65))}}
            end
            assert(cache:rows(owner)[1].label=='1' and #cache.keys==64)
            value=2;assert(cache:rows(owner)[1].label=='2' and #cache.keys==64 and builds==2)
        ''')


if __name__ == '__main__':
    unittest.main()
