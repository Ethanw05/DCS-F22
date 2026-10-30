"""Independent replay rejects unsupported claims; these are explicit evidence ports."""
import copy
import importlib.util
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location('nav_replay', ROOT/'tools/all_systems_nav_report.py')
NAV = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(NAV)


def alignment(kind=2, duration=30, name='training'):
    ident=f'nav.ins.align_{name}'
    case=dict(id=ident, phase='ground', started=10, ended=10+duration+.5)
    rows=[]
    for index in range(duration*10+6):
        now=10+index/10
        progress=duration if index==0 else min(index/10,duration)
        ready=int(progress==duration)
        rows.append(dict(case=ident,time=now,export_n=1000,export_e=2000,MAIN_POWER=1,EFM_PHYSICAL_VALID=1,
                         EFM_PHYSICAL_GENERATION=1,EFM_WEIGHT_ON_WHEELS=1,
                         F22_GINS_VALID=1,F22_GINS_SCHEMA=2,F22_GINS_GENERATION=1,
                         F22_GINS_WORLD_STAMP=now,F22_GINS_WORLD_CLOCK_KIND=2,
                         F22_GINS_NAV_SOURCE=1,F22_GINS_1_ALIGN_KIND=kind,F22_GINS_1_ALIGN_TOTAL=duration,
                         F22_GINS_1_ALIGN_PROGRESS=progress,F22_GINS_1_POSITION_READY=ready,
                         F22_INS_READY=ready,F22_GINS_COMMAND_RESULT=1))
    return case,rows


def radio_row(ident,now):
    return dict(case=ident,time=now,MAIN_POWER=1,EFM_PHYSICAL_VALID=1,EFM_PHYSICAL_GENERATION=3,
                F22_RADIONAV_GENERATION=3,F22_RADIONAV_SCHEMA=1,F22_RADIONAV_VALID=1,
                F22_RADIONAV_CLOCK_KIND=2,F22_RADIONAV_STAMP=now,F22_RADIONAV_SEQUENCE=2+int(now*10)*2,
                F22_TCN_CHANNEL=47,F22_RADIONAV_TCN_CHANNEL=47,F22_TCN_BAND=0,F22_RADIONAV_TCN_BAND=0,
                F22_TCN_MODE=2,F22_RADIONAV_TCN_MODE=2,F22_TCN_BRG_VALID=1,F22_TCN_RANGE_VALID=1,
                F22_TCN_RANGE_M=10000,F22_ILS_FREQ_KHZ=111500,F22_RADIONAV_ILS_FREQ_KHZ=111500,
                F22_ILS_LOC_VALID=1,F22_ILS_GS_VALID=1,F22_UFC_SCRATCH='ENTERED')


class AllSystemsNavigationReport(unittest.TestCase):
    def test_full_normal_retained_training_requires_observed_reset_and_duration(self):
        for kind,duration,name in [(0,480,'normal'),(1,90,'retained'),(2,30,'training')]:
            case,rows=alignment(kind,duration,name)
            self.assertTrue(NAV.recheck(case,rows)[0])
            for row in rows:
                row['F22_GINS_1_ALIGN_PROGRESS']=duration
                row['F22_GINS_1_POSITION_READY']=row['F22_INS_READY']=1
            self.assertEqual(NAV.recheck(case,rows),(False,'alignment_reset_and_acceptance_not_observed'))

    def test_tampered_ready_and_progress_cannot_shortcut_elapsed_time(self):
        case,rows=alignment()
        for row in rows:
            row['time']=10+(row['time']-10)/10
            row['F22_GINS_WORLD_STAMP']=row['time']
        self.assertFalse(NAV.recheck(case,rows)[0])
        case,rows=alignment()
        rows[-1]['time']=12;rows[-1]['F22_GINS_WORLD_STAMP']=12
        self.assertFalse(NAV.recheck(case,[rows[0],rows[1],rows[-1]])[0])

    def test_alignment_stale_generation_ground_loss_and_discontinuity_fail(self):
        for key,value in [('F22_GINS_GENERATION',2),('F22_GINS_WORLD_STAMP',0),
                          ('EFM_WEIGHT_ON_WHEELS',0),('MAIN_POWER',0),('F22_GINS_NAV_SOURCE',2),
                          ('export_n',1001),('export_e',None),
                          ('F22_GINS_1_ALIGN_PROGRESS',float('nan'))]:
            case,rows=alignment();rows[100][key]=value
            self.assertFalse(NAV.recheck(case,rows)[0],key)
        case,rows=alignment();rows=rows[:100]+rows[107:]
        self.assertEqual(NAV.recheck(case,rows),(False,'alignment_observation_gap_or_clock_reversal'))

    def test_coherent_but_new_generation_is_not_one_completed_alignment(self):
        case,rows=alignment()
        for row in rows[100:]:row['F22_GINS_GENERATION']=row['EFM_PHYSICAL_GENERATION']=2
        self.assertFalse(NAV.recheck(case,rows)[0])
        case,rows=alignment();case['phase']='air'
        self.assertFalse(NAV.recheck(case,rows)[0])

    def test_tune_needs_native_applied_value_then_restore(self):
        for ident,suffix,target in [('nav.tacan.ufc_channel','TCN_CHANNEL',111),
                                    ('nav.ils.ufc_frequency','ILS_FREQ_KHZ',111100)]:
            case=dict(id=ident,phase='air',started=10,ended=10.2)
            rows=[radio_row(ident,10+i/10) for i in range(3)]
            rows[1]['F22_'+suffix]=rows[1]['F22_RADIONAV_'+suffix]=target
            self.assertTrue(NAV.recheck(case,rows)[0])
            broken=copy.deepcopy(rows);broken[1]['F22_RADIONAV_'+suffix]=rows[0]['F22_'+suffix]
            self.assertFalse(NAV.recheck(case,broken)[0])
            broken=copy.deepcopy(rows);broken[-1]['F22_RADIONAV_'+suffix]=target
            self.assertFalse(NAV.recheck(case,broken)[0])
            broken=copy.deepcopy(rows);broken[1]['F22_RADIONAV_GENERATION']=99
            self.assertFalse(NAV.recheck(case,broken)[0])

    def test_all_native_modes_required_and_generation_must_stay_current(self):
        ident='nav.tacan.ufc_modes';case=dict(id=ident,phase='air',started=10,ended=10.5)
        rows=[radio_row(ident,10+i/10) for i in range(6)]
        for row,mode in zip(rows,[2,3,4,0,1,2]):
            row['F22_TCN_MODE']=row['F22_RADIONAV_TCN_MODE']=mode
        self.assertTrue(NAV.recheck(case,rows)[0])
        rows[2]['F22_RADIONAV_STAMP']=0
        self.assertFalse(NAV.recheck(case,rows)[0])

    def test_rf_needs_two_seconds_of_fresh_native_receipt_not_requested_tuning(self):
        for kind,phase in [('tacan','air'),('ils','approach')]:
            ident=f'nav.{kind}.received_signal';case=dict(id=ident,phase=phase,started=10,ended=12.2)
            rows=[radio_row(ident,10+i/10) for i in range(23)]
            self.assertTrue(NAV.recheck(case,rows)[0])
            self.assertFalse(NAV.recheck(case,rows[:10])[0])
            for row in rows:row['F22_RADIONAV_GENERATION']=2
            self.assertFalse(NAV.recheck(case,rows)[0])

    def test_ils_localizer_alone_and_airborne_without_approach_do_not_pass(self):
        ident='nav.ils.received_signal';case=dict(id=ident,phase='approach',started=10,ended=12.2)
        rows=[radio_row(ident,10+i/10) for i in range(23)]
        for row in rows:row['F22_ILS_GS_VALID']=0
        self.assertFalse(NAV.recheck(case,rows)[0])
        for row in rows:row['F22_ILS_GS_VALID']=1
        case['phase']='air';self.assertFalse(NAV.recheck(case,rows)[0])

    def test_prospective_rows_before_start_and_other_case_cannot_supply_evidence(self):
        case,rows=alignment()
        old=copy.deepcopy(rows[0]);old['time']=case['started']-.1;old['EFM_PHYSICAL_GENERATION']=99
        self.assertTrue(NAV.recheck(case,[old]+rows)[0])
        for row in rows:row['case']='other'
        self.assertEqual(NAV.recheck(case,rows),(False,'no_scoped_navigation_samples'))

    def test_parent_report_dispatches_navigation_predicate(self):
        spec=importlib.util.spec_from_file_location('parent_report',ROOT/'tools/all_systems_report.py')
        module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
        case,rows=alignment()
        self.assertTrue(module.recheck(case,rows)[0])


if __name__=='__main__':unittest.main()
