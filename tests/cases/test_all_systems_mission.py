"""Generated mission briefing and real player slots for cockpit observation."""
import importlib.util
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock
from zipfile import ZipFile


ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location('cockpit_mission', ROOT / 'tools/all_systems_mission.py')
MISSION = importlib.util.module_from_spec(SPEC)
with mock.patch.object(sys, 'path', [str(ROOT / 'tools'), *sys.path]):
    SPEC.loader.exec_module(MISSION)


class CockpitMission(unittest.TestCase):
    def test_actual_generated_archive_describes_pilot_clicks_and_keeps_three_slots(self):
        with tempfile.TemporaryDirectory() as directory:
            target = Path(directory) / 'cockpit-test.miz'
            MISSION.build_all(target)
            with ZipFile(target) as archive:
                mission = MISSION.read_mission(archive.read('mission'))
        briefing = mission['descriptionText']
        self.assertIn('actual cockpit mouse controls', briefing)
        self.assertIn('without operating the aircraft', briefing)
        self.assertIn('Begin and end each observed case', briefing)
        self.assertNotIn('Do not operate cockpit', briefing)
        self.assertNotIn('automatic same-mission switch', briefing)
        self.assertEqual(mission['descriptionBlueTask'], briefing)
        self.assertEqual(mission['sortie'], 'F-22 All Systems Cockpit Test')
        country, ground = MISSION.player_group(mission)
        groups = country['plane']['group']
        self.assertEqual(ground['route']['points'][1]['type'], 'TakeOffParkingHot')
        self.assertEqual([groups[index]['units'][1]['unitId'] for index in (2, 3)], [500, 501])
        self.assertEqual([groups[index]['units'][1]['skill'] for index in (2, 3)], ['Client', 'Client'])
        self.assertIn('F22SuiteFixture', mission['trigrules'][1]['actions'][1]['text'])


if __name__ == '__main__':
    unittest.main()
