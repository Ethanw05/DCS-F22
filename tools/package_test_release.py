"""Create and verify a shareable test ZIP from committed runtime code and current assets."""
import argparse
from datetime import datetime, timezone
import hashlib
import io
import json
from pathlib import Path, PurePosixPath
import subprocess
from zipfile import ZipFile, ZIP_DEFLATED, ZIP_STORED

from lupa.lua51 import LuaRuntime
from install_mod import RUNTIME_DIRECTORIES, RUNTIME_FILES
from native_identity import exported_identity
from package_identity import native_source_digest
from build_multiplayer_duel import verify as verify_duel

ROOT = Path(__file__).resolve().parents[1]
SKIP_SUFFIXES = {'.psd', '.pdb', '.pyc', '.obj', '.ilk', '.log'}
STORED_SUFFIXES = {'.zip', '.miz', '.ogg', '.png', '.jpg'}
RETAINED_LIVERIES = ('Liveries/F-22A/Default/', 'Liveries/Cockpit_F-22A/default/')


def git(*args):
    return subprocess.check_output(['git', *args], cwd=ROOT)


def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def tracked_files(*paths):
    names = git('ls-files', '-z', '--', *paths).decode('utf-8').split('\0')
    return sorted(name for name in names if name and (ROOT / name).is_file())


def include_livery(name):
    if not name.startswith('Liveries/'):
        return True
    return name.startswith(RETAINED_LIVERIES) and not Path(name).name.startswith('OPTION_')


def inventory():
    runtime = tracked_files(*RUNTIME_DIRECTORIES, *RUNTIME_FILES, 'LICENSE', 'README.md')
    source = tracked_files('EFM/source', 'EFM/include', 'EFM/shaders', 'EFM/CMakeLists.txt',
                           'EFM/LICENSE', 'CMakeLists.txt', 'CMakePresets.json',
                           'tools/build_identity.cmake', 'tools/build_multiplayer_duel.py',
                           'tools/package_test_release.py')
    dirty = set(git('diff', 'HEAD', '--name-only', '--', *RUNTIME_DIRECTORIES, *RUNTIME_FILES)
                .decode('utf-8').splitlines())
    members = []
    for prefix, names in (('F-22A/', runtime), ('SOURCE/', source)):
        for name in names:
            if Path(name).suffix.lower() in SKIP_SUFFIXES:
                continue
            if not include_livery(name):
                continue
            committed = prefix == 'F-22A/' and name in dirty
            members.append((prefix + name, ROOT / name, name if committed else None))
    for name, original in (
            ('INSTALL-TESTING.md', 'docs/MULTIPLAYER-TESTING.md'),
            ('F-22A/MULTIPLAYER-TESTING.md', 'docs/MULTIPLAYER-TESTING.md'),
            ('F-22A/HOTAS-BINDING-NAMES.md', 'docs/HOTAS-BINDING-NAMES.md'),
            ('F-22A/THIRD-PARTY-GRIPEN-SDB.md', 'docs/third-party/GRIPEN-SDB.md'),
            ('F-22A/THIRD-PARTY-GRIPEN-SDB.json', 'docs/third-party/GRIPEN-SDB.json'),
            ('F-22A/bin/F22.dll', 'bin/f22.dll')):
        members.append((name, ROOT / original, None))
    assert 1 <= len(members) <= 25000
    return members, sorted(name for name in dirty if (ROOT / name).is_file())


def write_member(archive, name, path, committed):
    pure = PurePosixPath(name)
    if pure.is_absolute() or '..' in pure.parts or '\\' in name:
        raise ValueError('Unsafe archive member')
    if committed:
        data = git('show', 'HEAD:' + committed)
        archive.writestr(name, data, compress_type=ZIP_DEFLATED, compresslevel=6)
        return {'path': name, 'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest(),
                'source': 'committed-code'}
    before = digest(path)
    compression = ZIP_STORED if path.suffix.lower() in STORED_SUFFIXES else ZIP_DEFLATED
    archive.write(path, name, compress_type=compression, compresslevel=6)
    if digest(path) != before:
        raise RuntimeError('Source changed during packaging: ' + name)
    return {'path': name, 'bytes': path.stat().st_size, 'sha256': before, 'source': 'file'}


def verify_registration(archive, lua):
    lua.execute('''
current_mod_path='F-22A'
wsType_Air=1;wsType_Airplane=1;wsType_Fighter=1;WSTYPE_PLACEHOLDER=1000000
CAP=1;Escort=2;FighterSweep=3;Intercept=4;Reconnaissance=5;GroundAttack=6
function _(text)return text end
function pylon(number,...)return {Number=number}end
function gun_mount(name,options)return options end
function aircraft_task(id)return {id=id}end
function add_aircraft(value)captured=value end
''')
    def load_data(name):
        if name != 'F-22A/FM/AI_SFM.lua':
            raise ValueError('Unexpected registration dependency: ' + name)
        return lua.execute(archive.read(name).decode('utf-8-sig'))
    lua.globals().dofile = load_data
    lua.execute(archive.read('F-22A/F-22A.lua').decode('utf-8-sig'))
    countries = list(lua.globals().captured.Countries.values())
    assert set(countries) == {'USA', 'USAF Aggressors', 'Russia', 'CJTF Blue', 'CJTF Red'}
    assert lua.globals().captured.Name == 'F-22A'
    return countries


def verify_archive(output, manifest):
    lua = LuaRuntime(unpack_returned_tuples=True)
    with ZipFile(output) as archive:
        assert len(archive.namelist()) == len({name.casefold() for name in archive.namelist()})
        assert json.loads(archive.read('BUILD-MANIFEST.json')) == manifest
        assert b'cmake --build' in archive.read('SOURCE/BUILD.md')
        verify_liveries(archive, lua)
        for index, row in enumerate(manifest['files'], 1):
            with archive.open(row['path']) as stream:
                assert hashlib.file_digest(stream, 'sha256').hexdigest() == row['sha256']
            assert archive.getinfo(row['path']).file_size == row['bytes']
            if row['path'].endswith('.lua'):
                lua.compile(archive.read(row['path']).decode('utf-8-sig'), name=row['path'])
            if index % 200 == 0:
                print('Verified ' + str(index) + ' archive members', flush=True)
        countries = verify_registration(archive, lua)
        with ZipFile(io.BytesIO(archive.read('F-22A/Missions/Multiplayer/F-22A_1v1_Test.miz'))) as mission:
            assert mission.testzip() is None
            lua.execute(mission.read('mission').decode('utf-8-sig'))
            verify_duel(lua, lua.globals().mission)
    return countries


def verify_liveries(archive, lua):
    names = {name.casefold() for name in archive.namelist()}
    for name in archive.namelist():
        if name.startswith('F-22A/Liveries/'):
            assert include_livery(name.removeprefix('F-22A/'))
    lua.execute('ROUGHNESS_METALLIC=13')
    lua.execute(archive.read('F-22A/Liveries/F-22A/Default/description.lua').decode('utf-8-sig'))
    for row in lua.globals().livery.values():
        if row[4] is False:
            texture = 'F-22A/Liveries/F-22A/Default/' + row[3] + '.dds'
            assert texture.casefold() in names, 'Missing retained livery texture: ' + texture
    assert 'f-22a/liveries/cockpit_f-22a/default/description.lua' in names


def verify_source_identity(manifest, expected):
    hashes = {row['path']: row['sha256'] for row in manifest['files']}
    names = []
    for name in hashes:
        native_code = name.startswith(('SOURCE/EFM/source/', 'SOURCE/EFM/include/'))
        shader = name.startswith('SOURCE/EFM/shaders/') and name.endswith('.hlsl')
        if native_code and name.endswith(('.cpp', '.h')) or shader:
            names.append(name.removeprefix('SOURCE/EFM/'))
    material = ''.join(name + '=' + hashes['SOURCE/EFM/' + name] + '\n' for name in sorted(names))
    material += 'cmake=' + hashes['SOURCE/EFM/CMakeLists.txt'] + '\n'
    material += 'generator=' + hashes['SOURCE/tools/build_identity.cmake'] + '\n'
    assert hashlib.sha256(material.encode('utf-8')).hexdigest() == expected


def build(output, receipt, replace=False):
    if output.is_relative_to(ROOT) or receipt.is_relative_to(ROOT):
        raise ValueError('Release archive and receipt must be outside the checkout')
    working = output.with_suffix(output.suffix + '.building')
    if working.exists() or (not replace and (output.exists() or receipt.exists())):
        raise FileExistsError('Choose a new release path; existing artifacts are preserved')
    native = exported_identity(ROOT / 'bin/f22.dll')
    source_digest = native_source_digest()
    assert native and ('source=' + source_digest + '|') in native['token']
    commit = git('rev-parse', 'HEAD').decode().strip()
    members, excluded = inventory()
    output.parent.mkdir(parents=True, exist_ok=True)
    receipt.parent.mkdir(parents=True, exist_ok=True)
    manifest = {'build_id': 'F-22A-Test-2026-11-08-' + commit[:7], 'source_commit': commit,
                'created_utc': datetime.now(timezone.utc).isoformat(),
                'dcs_host': '2.9.31.29434', 'native_identity': native['token'],
                'pending_working_changes_excluded': excluded, 'files': [],
                'included_liveries': list(RETAINED_LIVERIES),
                'multiplayer_flight_verified': False}
    with ZipFile(working, 'x', compression=ZIP_DEFLATED, compresslevel=6, allowZip64=True) as archive:
        for index, (name, path, committed) in enumerate(members, 1):
            manifest['files'].append(write_member(archive, name, path, committed))
            if index % 100 == 0:
                print('Packaged ' + str(index) + '/' + str(len(members)) + ' files', flush=True)
        archive.writestr('BUILD-MANIFEST.json', json.dumps(manifest, indent=2) + '\n')
        archive.writestr('SOURCE/BUILD.md',
                        '# Native source\n\nUse Windows x64, MSVC with C++23 and CMake 3.30+.\n'
                        'From this SOURCE folder in an x64 Visual Studio developer prompt:\n\n'
                        '    cmake -S . -B ../native-build -DBUILD_TESTING=OFF\n'
                        '    cmake --build ../native-build --config Release\n\n'
                        'Output: ../native-build/artifacts/Release/f22.dll. Building does not install.\n'
                        'Lua source is supplied directly in the F-22A folder.\n'
                        'Optional mission/packaging tools also need Python and lupa (Lua 5.1).\n')
    print('Archive written; verifying every member hash and Lua source', flush=True)
    verify_source_identity(manifest, source_digest)
    countries = verify_archive(working, manifest)
    assert git('rev-parse', 'HEAD').decode().strip() == commit
    assert native_source_digest() == source_digest
    result = {'status': 'ARCHIVE_HASH_AND_STRUCTURE_VERIFIED_FLIGHT_PENDING',
              'archive': str(output), 'bytes': working.stat().st_size, 'sha256': digest(working),
              'build_id': manifest['build_id'], 'source_commit': commit,
              'countries': countries, 'members_verified': len(manifest['files']),
              'pending_working_changes_excluded': excluded, 'multiplayer_flight_verified': False}
    working.replace(output)
    receipt.write_text(json.dumps(result, indent=2) + '\n', encoding='utf-8')
    output.with_suffix('.zip.sha256').write_text(result['sha256'] + '  ' + output.name + '\n', encoding='ascii')
    print(json.dumps(result), flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--receipt', type=Path, required=True)
    parser.add_argument('--replace', action='store_true', help='Replace the existing ZIP only after the new ZIP verifies')
    args = parser.parse_args()
    build(args.output.resolve(), args.receipt.resolve(), args.replace)
