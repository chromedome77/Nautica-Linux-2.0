#!/usr/bin/python3 -I
"""Build a new trial System from the matching extracted Native package."""
import argparse, os, plistlib, shutil, subprocess, tempfile
from pathlib import Path

root=Path(__file__).resolve().parents[1]
trial=root/'boot/trial'
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('slot',type=Path,help='new empty System destination')
parser.add_argument('--native',type=Path,required=True,help='verified package directory containing PacificNative')
parser.add_argument('--packages',type=Path)
a=parser.parse_args()
slot,host=a.slot.resolve(),a.native.resolve()
if os.getuid()==0 or slot.exists() or slot.is_relative_to('/nautica/System') or slot.is_relative_to(host):
    parser.error('Use an absent destination outside System and the package, as a regular user.')
info=plistlib.loads((host/'Info.plist').read_bytes())
if info!=plistlib.loads((root/'native/Info.plist').read_bytes()) or not os.access(host/'PacificNative',os.X_OK):
    parser.error('Native package and checkout must match.')
for file in host.rglob('*'):
    if file.is_symlink() and not file.resolve(strict=True).is_relative_to(host):
        parser.error('External link in package.')
with tempfile.TemporaryDirectory(dir=slot.parent) as temp:
    cmd=['/usr/bin/python3','-IB',root/'Naut/build.py',temp]
    if a.packages:cmd+=['--packages',a.packages]
    subprocess.run(cmd,check=True)
    system=Path(temp)/'nautica/System'
    core=system/'Library/CoreServices'
    native=core/'Native'
    shutil.copytree(host,native,symlinks=True,ignore=shutil.ignore_patterns('__pycache__'))
    for f in ['apps/terminal_service.napp','apps/app_service.napp','core/isolation.ncore','desktop/session.ndesk']:
        if (native/'host'/f).read_bytes()!=(root/'native/host'/f).read_bytes():
            parser.error('Unexpected package source: '+f)
    subprocess.run(['patch','--batch','--forward','--fuzz=0','-p1','-i',trial/'paths.patch'],cwd=native,check=True)
    shutil.copy2(trial/'terminal_firefox.napp',native/'host/apps')
    for f in (native/'host').glob('*/*.n*'):
        compile(f.read_bytes(),str(f),'exec')
    for name in ['seat','session.desktop']:
        shutil.copy2(trial/name,core)
    for file in [trial/'develop',trial/'firefox',root/'boot/nautica-menu']:
        shutil.copy2(file,system/'Applications/Utilities')
    for name in 'Library/Frameworks Library/PrivateFrameworks Library/Extensions Library/Fonts Library/Resources Library/Services Library/PreferencePanes Drivers Recovery'.split():
        (system/name).mkdir(parents=True,exist_ok=True)
    (system/'Version').write_text('Nautica Root 1.1.0 trial 1 · Native '+info['CFBundleVersion']+' · Naut and Firefox\n')
    system.rename(slot)
print('Staged',slot)
