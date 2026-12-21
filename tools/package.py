#!/usr/bin/env python3
"""Build an addon package using Hailstone's official packaging tool."""
import argparse
import hashlib
import re
import pathlib
import shutil
import subprocess
import sys
import tempfile

root = pathlib.Path(__file__).resolve().parents[1]
p = argparse.ArgumentParser()
p.add_argument('--client', type=pathlib.Path, required=True, help='Hailstone checkout with tools/make_addon.py')
p.add_argument('--build', type=pathlib.Path, default=root / 'build')
p.add_argument('--platform', required=True)
p.add_argument('--version', help='Optional assertion, must match VERSION and the linked plugin')
p.add_argument('--min-client', default='0.7.5-bastion.5', help='Oldest Hailstone version for the built binary')
p.add_argument('--out', type=pathlib.Path, default=root / 'release')
a = p.parse_args()
version = (root / 'VERSION').read_text(encoding='ascii').strip()
if not re.fullmatch(r'[1-9][0-9]*\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)', version) or len(version) >= 32:
    p.error('Expected a stable MAJOR.MINOR.PATCH version starting at 1.0.0')
if a.version is not None and a.version != version:
    p.error('--version must match VERSION. Update VERSION and rebuild before packaging.')
if a.out.resolve() == root:
    p.error('Stage release files outside the source root to preserve the signed manifest.')
build = a.build.resolve()
tool = a.client.resolve() / 'tools' / 'make_addon.py'
suffix = '.dll' if a.platform.startswith('windows-') else '.dylib' if a.platform.startswith('macos-') else '.so'
library = build / ('bastion' + suffix)
if not tool.is_file() or not library.is_file():
    p.error('Build the plugin and provide a Hailstone checkout with tools/make_addon.py')
receipt = library.with_name(library.name + '.version')
expected = [version, hashlib.sha256(library.read_bytes()).hexdigest()]
if not receipt.is_file() or receipt.read_text(encoding='ascii').split() != expected:
    p.error('Linked plugin or version mismatch. Rebuild the plugin before packaging.')
caps = 'read,commands,target,actions,move,chat,events,ui,packets,extend,login'
with tempfile.TemporaryDirectory(prefix='bastion-package-', dir=build) as temporary:
    stage = pathlib.Path(temporary).resolve()
    if not stage.is_relative_to(build):
        raise RuntimeError('Package stage escaped its build directory')
    shutil.copy2(library, stage / library.name)
    shutil.copytree(root / 'ui', stage / 'ui')
    shutil.copytree(root / 'docs', stage / 'docs')
    for filename in ('README.md', 'LICENSE', 'CHANGELOG.md', 'THIRD_PARTY.md'):
        shutil.copy2(root / filename, stage / filename)
    shutil.copy2(root / 'sdk' / 'LICENSE', stage / 'HAILSTONE-SDK-LICENSE.txt')
    (stage / 'sdk').mkdir()
    shutil.copy2(root / 'sdk' / 'README.md', stage / 'sdk' / 'README.md')
    shutil.copy2(root / 'sdk' / 'LICENSE', stage / 'sdk' / 'LICENSE')
    subprocess.run([sys.executable, str(tool), '--name', 'bastion', '--kind', 'plugin',
        '--version', version, '--min-client', a.min_client, '--author', 'Fryguy',
        '--description', 'Bastion server tools, settings, raid bars and encounter displays.',
        '--caps', caps, '--required-tlos', 'none', '--suggested-tlos', 'Me,Window,Spell,Group',
        '--platform', f'{a.platform}={stage}', '--out', str(a.out.resolve())], check=True)
print(f'Staged Bastion {version}. Sign and verify the manifest before copying it to the repository root.')
