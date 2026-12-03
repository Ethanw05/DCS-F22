"""Release artifacts contain runtime dependencies, never development trees."""
from pathlib import Path
import tempfile
import unittest
import zipfile
from package_release import DIRECTORIES, ROOT_FILES, files, package


class ReleasePackage(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.base = Path(self.temp.name)
        self.root = self.base / 'source'
        self.root.mkdir()
        for name in DIRECTORIES:
            (self.root / name).mkdir()
        for name in ROOT_FILES:
            (self.root / name).write_text('-- runtime')
        self.dll = self.base / 'f22.dll'
        self.dll.write_bytes(b'MZ' + bytes(100))

    def test_runtime_archive_excludes_development_content_and_uses_explicit_dll(self):
        for name in ['tests/leak.lua', 'tools/probe.lua', 'research/report.txt',
                     'Cockpit/tests/leak.lua', 'Cockpit/trace.json', 'Textures/source.psd',
                     'Missions/QuickStart/F22_Test.miz', 'Missions/QuickStart/F22_Convoy_Stress_40.miz',
                     'bin/f22.pdb', 'bin/f22.dll']:
            target = self.root / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text('development')
        (self.root / 'Cockpit/main.lua').write_text('-- runtime')
        (self.root / 'Textures/art.dds').write_bytes(b'asset')
        archive = self.base / 'release.zip'
        count = package(self.root, self.dll, archive)
        with zipfile.ZipFile(archive) as z:
            self.assertEqual(set(z.namelist()), {'F-22A/' + x for x in ROOT_FILES}
                             | {'F-22A/bin/f22.dll', 'F-22A/Cockpit/main.lua', 'F-22A/Textures/art.dds'})
            self.assertEqual(count, len(z.namelist()))
            self.assertEqual(z.read('F-22A/bin/f22.dll'), self.dll.read_bytes())

    def test_missing_dependency_and_lfs_pointer_fail_before_archive_creation(self):
        (self.root / 'Shapes/model.edm').write_text('version https://git-lfs.github.com/spec/v1\n')
        with self.assertRaisesRegex(ValueError, 'LFS'):
            files(self.root, self.dll)
        (self.root / 'entry.lua').unlink()
        with self.assertRaisesRegex(ValueError, 'entry.lua'):
            files(self.root, self.dll)

    def test_output_cannot_overwrite_existing_archive_or_enter_source_tree(self):
        with self.assertRaisesRegex(ValueError, 'outside'):
            package(self.root, self.dll, self.root / 'release.zip')
        output = self.base / 'release.zip'
        output.write_bytes(b'preserve')
        with self.assertRaises(FileExistsError):
            package(self.root, self.dll, output)
        self.assertEqual(output.read_bytes(), b'preserve')


if __name__ == '__main__':
    unittest.main()
