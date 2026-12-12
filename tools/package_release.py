"""Create a DCS runtime archive from explicit assets and a supplied Release DLL."""
import argparse
import os
from pathlib import Path
import re
import tempfile
import zipfile

from native_identity import exported_identity

DIRECTORIES = ('Cockpit', 'Effects', 'Encyclopedia', 'FM', 'ImagesGUI', 'Input',
               'Liveries', 'Missions', 'Scripts', 'Shapes', 'Sounds', 'Textures',
               'Theme', 'UnitPayloads', 'Weapons')
ROOT_FILES = ('entry.lua', 'comm.lua', 'F-22A.lua', 'IRST Pod.lua', 'IRST Sensor.lua',
              'Views.lua', 'VLO Fuel Tank.lua', 'Weapons.lua', 'LICENSE')
ASSET_EXTENSIONS = {'.lua', '.dds', '.wav', '.sdef', '.png', '.edm', '.miz', '.ogg',
                    '.zip', '.lods', '.tga', '.owv', '.jpg', '.jpeg', '.bmp', '.ttf', '.otf'}
EXCLUDED_DIRECTORIES = {'tests', 'test', 'tools', 'docs', 'research', 'diagnostics',
                        '__pycache__', '.git', '.venv', 'audit'}
DEVELOPMENT_MISSION = re.compile(r'(^|[ _-])(test|stress|validation|qualification)([ _.-]|$)', re.I)
RELEASE_IDENTITY = re.compile(
    r'F22_NATIVE_V1\|source=[0-9a-f]{64}\|cache=[0-9a-f]{64}\|'
    r'compiler=[A-Za-z0-9_.+-]+\|config=Release\|cxx=23'
)


def checked_asset(path, relative):
    with path.open('rb') as stream:
        if stream.read(43).startswith(b'version https://git-lfs.github.com/spec/v1'):
            raise ValueError('Unresolved Git LFS asset: ' + relative)
    return path, relative


def files(root, dll):
    root, dll = Path(root).resolve(), Path(dll).resolve()
    if not dll.is_file():
        raise ValueError('The built Release DLL is missing')
    identity = exported_identity(dll)
    if identity is None or not RELEASE_IDENTITY.fullmatch(identity['token']):
        raise ValueError('The supplied DLL lacks an F-22 Release build identity')
    result = [(dll, 'bin/f22.dll')]
    for name in ROOT_FILES:
        path = root / name
        if path.is_symlink() or not path.resolve().is_relative_to(root):
            raise ValueError('Runtime asset escapes source tree: ' + name)
        if not path.is_file():
            raise ValueError('Missing runtime file: ' + name)
        result.append(checked_asset(path, name))
    for directory in DIRECTORIES:
        parent = root / directory
        if parent.is_symlink() or not parent.resolve().is_relative_to(root):
            raise ValueError('Runtime asset escapes source tree: ' + directory)
        if directory == 'Encyclopedia' and not parent.exists():
            continue
        if not parent.is_dir():
            raise ValueError('Missing runtime directory: ' + directory)
        for path in sorted(parent.rglob('*')):
            relative = path.relative_to(root)
            if any(part.lower() in EXCLUDED_DIRECTORIES for part in relative.parts):
                continue
            if path.is_symlink() or not path.resolve().is_relative_to(root):
                raise ValueError('Runtime asset escapes source tree: ' + str(relative))
            if not path.is_file():
                continue
            extension = path.suffix.lower()
            if directory == 'Missions' and extension == '.miz' and DEVELOPMENT_MISSION.search(path.name):
                continue
            if extension not in ASSET_EXTENSIONS:
                # DCS encyclopedia descriptions are runtime text assets.
                if directory != 'Encyclopedia' or extension != '.txt':
                    continue
            result.append(checked_asset(path, relative.as_posix()))
    return result


def package(root, dll, output):
    root, output = Path(root).resolve(), Path(output)
    output = output.parent.resolve() / output.name
    if output.is_relative_to(root):
        raise ValueError('Release output must be outside the source checkout')
    selected = files(root, dll)
    output.parent.mkdir(parents=True, exist_ok=True)
    if os.path.lexists(output):
        raise FileExistsError(str(output))
    with tempfile.NamedTemporaryFile(dir=output.parent, prefix='.f22-release-', suffix='.tmp',
                                     delete=False) as temporary:
        staged = Path(temporary.name)
    try:
        with zipfile.ZipFile(staged, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
            for source, relative in selected:
                archive.write(source, 'F-22A/' + relative)
        # Publish after close with no replacement, including when two producers race.
        if os.name == 'nt':
            staged.rename(output)
        else:
            os.link(staged, output)
    finally:
        staged.unlink(missing_ok=True)
    return len(selected)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument('--dll', required=True, type=Path)
    parser.add_argument('--output', required=True, type=Path)
    args = parser.parse_args()
    print(f'Packaged {package(args.source, args.dll, args.output)} runtime files into {args.output}')


if __name__ == '__main__':
    main()
