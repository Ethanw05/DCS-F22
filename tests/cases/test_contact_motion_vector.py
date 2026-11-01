"""Live aircraft nose vector: actual owners, heading-up projection and declarations."""
import math
import unittest

from host import Host
from test_radar_source_contract import system_host, current_frame, selected_host
from test_fusion_presentation import picture_host
from test_radar_pilot_presentation import page_host, array


class ContactMotionVector(unittest.TestCase):
    def test_distance_speed_heading_and_zoom(self):
        h=Host();motion=h.load('Systems/Contact_Motion.lua')
        # 360 kt travels 1 NM in 10 seconds: 1/40 of a .84-radius map.
        speed=360*1852/3600
        length,rotation,valid=motion.project(speed,0,0,40*1852,.84)
        self.assertTrue(valid);self.assertAlmostEqual(length,.84/40)
        self.assertAlmostEqual(rotation,0)
        self.assertAlmostEqual(motion.project(speed*2,0,0,40*1852,.84)[0],length*2)
        self.assertAlmostEqual(motion.project(speed,0,0,80*1852,.84)[0],length/2)
        self.assertAlmostEqual(motion.project(speed,0,math.pi/2,40*1852,.84)[1],math.pi/2)
        self.assertAlmostEqual(motion.project(0,speed,0,40*1852,.84)[1],-math.pi/2)
        for vn,ve,rng in [(0,0,40),(float('nan'),10,40),(10,float('inf'),40),(10,20,0)]:
            self.assertEqual(motion.project(vn,ve,0,rng,.84),(0,0,False))

    def test_actual_radar_publishes_motion_and_withdraws_bad_velocity(self):
        h=system_host();current_frame(h,10)
        h.seed({'F22A_01_VN':0,'F22A_01_VE':200});h.update()
        p='F22_SCOPE_01_'
        self.assertEqual(h.get(p+'VECTOR_VALID'),1)
        self.assertAlmostEqual(h.get(p+'VECTOR_ROT'),-math.pi/2)
        self.assertAlmostEqual(h.get(p+'VECTOR_LEN'),1.25*2000/(h.get('F22_RADAR_RANGE_NM')*1852))
        current_frame(h,10.1,4);h.seed({'F22A_01_VELOCITY_VALID':0});h.update()
        self.assertEqual(h.get(p+'VECTOR_VALID'),0)
        self.assertEqual(h.get(p+'VECTOR_LEN'),0)
        h.seed({'EFM_PHYSICAL_VALID':0});h.update()
        self.assertEqual(h.get(p+'VALID'),0)

    def test_locked_aircraft_keeps_measured_course_through_target_and_own_turns(self):
        h=selected_host()
        h.env.SetCommand(10632,1)
        h.update()
        p='F22_SCOPE_01_'
        cases=[(0,200,0,-math.pi/2), (200,0,0,0),
               (0,-200,0,math.pi/2), (0,200,math.pi/6,-math.pi/3)]
        for i,(vn,ve,heading,expected) in enumerate(cases):
            with self.subTest(vn=vn,ve=ve,heading=heading):
                current_frame(h,10.2+i*.1,6+i*2)
                h.sensor('getHeading',-heading)
                h.seed({'F22A_01_VN':vn,'F22A_01_VE':ve})
                h.update()
                self.assertEqual(h.get('F22N_RADAR_MODE'),3)
                self.assertEqual(h.get(p+'VALID'),1)
                self.assertEqual(h.get(p+'VECTOR_VALID'),1)
                self.assertAlmostEqual(h.get(p+'VECTOR_ROT'),expected)
                self.assertAlmostEqual(h.get(p+'VECTOR_LEN'),
                    200*10*1.25/(h.get('F22_RADAR_RANGE_NM')*1852))
        # The display must not keep a valid motion bar after source velocity fails.
        current_frame(h,10.6,14)
        h.seed({'F22A_01_VELOCITY_VALID':0})
        h.update()
        self.assertEqual(h.get(p+'VECTOR_VALID'),0)
        self.assertEqual(h.get(p+'VECTOR_LEN'),0)

    def test_search_aircraft_each_keep_their_own_course(self):
        h=system_host()
        current_frame(h,10)
        fields=['VALID','ID','TIME','N','U','E','VN','VU','VE',
                'ASSOCIATION_VALID','FILTER_VALID','VELOCITY_VALID',
                'VELOCITY_SIGMA_MPS','RANGE_SIGMA_M','HITS']
        courses=[(101,200,0,0),(102,0,200,-math.pi/2),
                 (103,-200,0,math.pi),(104,0,-200,math.pi/2)]
        for i,(source,vn,ve,_) in enumerate(courses,1):
            values={field:h.get('F22A_01_'+field) for field in fields}
            values.update(ID=source,VN=vn,VE=ve,N=18000+i*1000,E=i*200)
            h.seed({f'F22A_{i:02}_'+field:value for field,value in values.items()})
        h.update()
        for i,(_,_,_,expected) in enumerate(courses,1):
            p=f'F22_SCOPE_{i:02}_'
            self.assertEqual(h.get(p+'VALID'),1)
            self.assertEqual(h.get(p+'VECTOR_VALID'),1)
            # +/- pi both point aft.
            delta=h.get(p+'VECTOR_ROT')-expected
            self.assertAlmostEqual(math.sin(delta),0)
            self.assertAlmostEqual(math.cos(delta),1)

    def test_overview_rotates_whole_aircraft_from_current_radar_motion(self):
        h=picture_host()
        h.execute('''
            track.range=10000
            track.observations.radar={time=100,vn=0,ve=200,velocity_valid=true}
            publish(100)
        ''')
        p='F22_DEF_OV_01_'
        self.assertEqual(h.get(p+'VECTOR_VALID'),1)
        self.assertAlmostEqual(h.get(p+'VECTOR_LEN'),.84*2000/(40*1852))
        self.assertAlmostEqual(h.get(p+'VECTOR_ROT'),-math.pi/2)
        h.execute('publish(107)')
        self.assertEqual(h.get(p+'VECTOR_VALID'),0)
        self.assertEqual(h.get(p+'VECTOR_LEN'),0)
        # A fresh RF bearing cannot renew old radar velocity.
        h.execute('track.observations.rf.time=107;publish(107)')
        self.assertEqual(h.get(p+'VECTOR_VALID'),0)

    def test_donor_motion_requires_known_source_age_and_plotted_range(self):
        h=picture_host();p='F22_DEF_OV_01_'
        h.execute('publish(100)')
        self.assertEqual(h.get(p+'VECTOR_VALID'),0)
        h.execute('track.datalink.observation_known=true;publish(100)')
        self.assertEqual(h.get(p+'VECTOR_VALID'),1)
        h.execute('publish(114)')
        self.assertEqual(h.get(p+'VECTOR_VALID'),0)
        h.execute('track.datalink.time=101;publish(100)')
        self.assertEqual(h.get(p+'VECTOR_VALID'),0)
        h.execute('track.datalink.time=100;track.datalink.vn=0/0;publish(100)')
        self.assertEqual(h.get(p+'VECTOR_VALID'),0)
        h.execute('track.datalink=nil;publish(100)')
        self.assertEqual(h.get(p+'VECTOR_VALID'),0)
        h.execute('overview:update(100,{},false,false,nil)')
        self.assertEqual(h.get(p+'VECTOR_LEN'),0)

    def test_nose_vector_and_entire_icon_share_one_rotation_parent(self):
        h,records=page_host()
        base='TEST_F22_RDR_TRACK_1_IFF_0'
        body=records[base+'_BODY'];icon=records[base+'_ICON']
        nose=records[base+'_NOSE'];bar=records[base+'_VECTOR']
        self.assertEqual(icon.parent_element,base+'_BODY')
        self.assertEqual(nose.parent_element,base+'_BODY')
        self.assertEqual(bar.parent_element,base+'_NOSE')
        self.assertEqual(array(body.element_params),['F22_SCOPE_01_VECTOR_ROT'])
        self.assertEqual(array(nose.element_params),['F22_SCOPE_01_VECTOR_VALID'])
        self.assertEqual(array(bar.element_params),['F22_SCOPE_01_VECTOR_LEN'])
        controller=array(bar.controllers)[0]
        self.assertEqual(controller[1],'line_object_set_point_using_parameters')
        self.assertAlmostEqual(controller[6],.0932*.95)
        self.assertGreater(bar.width,0)
        self.assertFalse(any(name.startswith('TEST_F22_RDR_TRACK_1_VECTOR_') for name in records))

    def test_offboard_icons_inherit_namespaced_position_and_identity(self):
        _,records=page_host()
        for i in range(1,25):
            for side in [-1,0,1,3]:
                owner=f'TEST_F22_TSD_DL_{i}_ID_{side}'
                body=records[owner+'_AIRCRAFT_BODY']
                self.assertEqual(body.parent_element,owner)
                self.assertIn(body.parent_element,records)
                self.assertEqual(records[owner].parent_element,f'TEST_F22_TSD_DL_{i}')


if __name__=='__main__':unittest.main()
