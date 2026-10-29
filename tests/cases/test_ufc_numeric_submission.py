"""Actual clickable NAV -> option -> digits -> same option submission.

The native-first port models RAPTOR.commitGuidanceEntry's admission boundary;
it does not establish DCS callback ordering or run the simulator.
"""
import re
import unittest
from host import Host,ROOT
from navigation_ports import avionics_sensors,seed_physical


class EntryCockpit:
    def __init__(self, native_first=True):
        h=self.h=Host();h.state.time=10;avionics_sensors(h);seed_physical(h,clock=10)
        self.native_first=native_first;self.trace=[];self.owners={}
        for path,owner in [('Flight_Guidance','FLIGHT_GUIDANCE'),('Altitude_System','ALTITUDE_SYSTEM'),('ICP_System','ICP_SYSTEM')]:
            h.load('Systems/'+path+'.lua');h.env.post_initialize()
            self.owners[h.env.devices[owner]]=h.env.SetCommand
        self.icp=self.owners[h.env.devices.ICP_SYSTEM];self.update=h.env.update
        h.lua.execute("package.preload['i_18n']=function()return{translate=function(s)return s end}end")
        text=(ROOT/'Cockpit/Scripts/clickabledata.lua').read_text(encoding='utf-8-sig')
        kinds=sorted(set(re.findall(r'class_type\.([A-Za-z_]+)',text)))
        h.env.class_type=h.lua.table_from({name:i+1 for i,name in enumerate(kinds)})
        h.load('clickabledata.lua');h.env.dispatch_action=self.dispatch

    def native(self,command,sequence):
        if command!=11800:return
        h=self.h;p='F22_ENTRY_GUIDANCE_'
        if h.get(p+'ACTIVE')!=1 or h.get(p+'REQUEST')!=sequence or h.get(p+'ACK_REQUEST')>=sequence:return
        requested,wanted=h.get(p+'COMMAND'),h.get(p+'VALUE')
        # The actual native entry endpoint accepts only these AFCS targets.
        keys={11010:'F22_AP_HEADING',11011:'F22_AP_ALT',11012:'F22_AP_VS',
            11013:'F22_AP_SPEED',11014:'F22_AP_MACH',11015:'F22_AP_RALT'}
        accepted=requested in keys and h.get('MAIN_POWER')==1
        self.trace.append(('native',requested,accepted))
        if accepted:h.seed({keys[requested]:wanted})
        h.seed({p+'ACK_VALUE':wanted if accepted else 0,p+'RESULT':1 if accepted else 2,p+'ACK_REQUEST':sequence})

    def dispatch(self,owner,command,value):
        self.trace.append(('dispatch',owner,command,value))
        if owner is None:self.native(command,value);return
        if self.native_first:self.native(command,value)
        if owner in self.owners:self.owners[owner](command,value)
        if not self.native_first:self.native(command,value)

    def click(self,point):
        e=self.h.env.elements[point];device=self.h.env.devices.ICP_SYSTEM
        assert e.use_release_message[1] is True
        self.icp(e.action[1],device+.375);self.icp(e.stop_action[1],device+.25);self.update()

    def enter(self,page,option,digits):
        if page:self.click(page)
        self.click('ICP_OP'+str(option)+'_PNT')
        for digit in digits:self.click('ICP_'+digit+'_PNT')
        self.click('ICP_OP'+str(option)+'_PNT')
        self.update()


class UfcNumericSubmission(unittest.TestCase):
    def test_exact_tacan_sequence_accepts_repeated_digits_in_either_delivery_order(self):
        for native_first in [True,False]:
            c=EntryCockpit(native_first);c.enter('ICP_NAV_PNT',1,'55')
            self.assertEqual(c.h.get('F22_TCN_CHANNEL'),55)
            self.assertEqual(c.h.get('F22_UFC_ROW_1'),'TCN 055')
            self.assertEqual(c.h.get('F22_UFC_SCRATCH'),'ENTERED')
            self.assertEqual([v for v in c.trace if v[0]=='native'],[])

    def test_other_guidance_fields_and_altitude_owner_keep_the_same_submit_flow(self):
        c=EntryCockpit();c.enter('ICP_NAV_PNT',2,'11030')
        self.assertEqual(c.h.get('F22_ILS_FREQ_KHZ'),110300)
        self.assertEqual(c.h.get('F22_UFC_SCRATCH'),'ENTERED')
        c.enter(None,3,'270')
        self.assertEqual(c.h.get('F22_NAV_COURSE'),270)
        c.enter('ICP_ALT_PNT',2,'1234')
        self.assertEqual(c.h.get('F22_ALT_BARO_FLOOR'),1234)
        self.assertEqual(c.h.get('F22_UFC_SCRATCH'),'ENTERED')

    def test_afcs_target_still_reaches_native_entry_only_after_lua_owner_admission(self):
        c=EntryCockpit();c.icp(11033,1);c.icp(11033,0)
        c.enter(None,1,'90')
        self.assertEqual(c.h.get('F22_AP_HEADING'),90)
        self.assertEqual(c.h.get('F22_UFC_SCRATCH'),'ENTERED')
        self.assertEqual([v for v in c.trace if v[0]=='native'],[('native',11010,True)])

    def test_invalid_tacan_value_is_rejected_before_any_owner_dispatch(self):
        c=EntryCockpit();c.enter('ICP_NAV_PNT',1,'999')
        self.assertEqual(c.h.get('F22_TCN_CHANNEL'),1)
        self.assertIn('RANGE 1-126',c.h.get('F22_UFC_ROW_1'))
        self.assertEqual(c.trace,[])


if __name__=='__main__':unittest.main()
