"""Read-only official attitude export, including unavailable-source boundaries."""
import unittest

import test_all_systems_automation as harness


class AttitudeExport(unittest.TestCase):
    setUp = harness.AllSystemsAutomation.setUp
    run_lua = harness.AllSystemsAutomation.run_lua
    prepare_reader = harness.AllSystemsAutomation.prepare_reader
    prepare_host = harness.AllSystemsAutomation.prepare_host

    def sample(self, definition):
        self.prepare_reader(definition)
        self.prepare_host()
        self.run_lua('''
            files['/test/Scripts/F22ConvoyTest/AllSystemsRead.lua']=Reader
            files['/test/Scripts/F22ConvoyTest/installation.json']='{}'
            function dofile()
                return {fields={'TEXT','NUMBER'},new=function()return {}end}
            end
            function net.dostring_in(context,code)
                assert(context=='export')
                return assert(loadstring(code))(),true
            end
            h=Host.new('cockpit')
            function GetDevice()error('observer cannot control a device')end
        ''')
        return self.run_lua('return h:capture()')

    def test_zero_attitude_is_valid_and_host_names_match_reader_order(self):
        sample = self.sample('function LoGetADIPitchBankYaw()return 0,0,0 end')
        self.assertEqual(sample['export_attitude_available'], 1)
        self.assertEqual(sample['export_attitude_valid'], 1)
        self.assertEqual(sample['export_attitude_reason'], 'OK')
        self.assertEqual(sample['export_attitude_time'], sample['time'])
        self.assertEqual(sample['export_pitch_rad'], 0)
        self.assertEqual(sample['export_bank_rad'], 0)
        self.assertEqual(sample['export_yaw_rad'], 0)
        self.assertEqual(sample['TEXT'], '001|\n')
        self.assertEqual(sample['NUMBER'], 42)
        self.assertEqual(self.run_lua('return #sent'), 0)

    def test_radian_components_preserve_sign_and_order(self):
        sample = self.sample('function LoGetADIPitchBankYaw()return -.25,.75,2.5 end')
        self.assertEqual(sample['export_pitch_rad'], -.25)
        self.assertEqual(sample['export_bank_rad'], .75)
        self.assertEqual(sample['export_yaw_rad'], 2.5)

    def test_missing_export_is_explicitly_unavailable_without_losing_other_fields(self):
        sample = self.sample('LoGetADIPitchBankYaw=nil')
        self.assertEqual(sample['export_attitude_available'], 0)
        self.assertEqual(sample['export_attitude_valid'], 0)
        self.assertEqual(sample['export_attitude_reason'], 'export_missing')
        self.assertEqual(sample['export_attitude_time'], -1)
        self.assertEqual(sample['NUMBER'], 42)

    def test_thrown_export_is_invalid_and_does_not_end_observation(self):
        sample = self.sample("function LoGetADIPitchBankYaw()error('native unavailable')end")
        self.assertEqual(sample['export_attitude_available'], 1)
        self.assertEqual(sample['export_attitude_valid'], 0)
        self.assertEqual(sample['export_attitude_reason'], 'export_failed')
        self.assertEqual(sample['export_attitude_time'], -1)
        self.assertEqual(self.run_lua('return h.errors'), 0)

    def test_partial_nonfinite_or_text_result_withdraws_entire_attitude(self):
        for invalid in ('nil', '0/0', 'math.huge', '-math.huge', "'0'"):
            with self.subTest(invalid=invalid):
                sample = self.sample(f'function LoGetADIPitchBankYaw()return 0,{invalid},1 end')
                self.assertEqual(sample['export_attitude_valid'], 0)
                self.assertEqual(sample['export_attitude_reason'], 'invalid_attitude')
                self.assertEqual(sample['export_attitude_time'], -1)
                self.assertEqual(sample['export_yaw_rad'], 0)


if __name__ == '__main__':
    unittest.main()
