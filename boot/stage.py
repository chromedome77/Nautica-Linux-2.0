#!/usr/bin/python3 -I
"""Integrate the installer payload before the trial assembler hashes System."""
import argparse
from pathlib import Path
import subprocess
import tempfile
import shutil
import os
root=Path(__file__).resolve().parents[1]
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('slot',type=Path)
parser.add_argument('--packages',type=Path)
a=parser.parse_args()
slot=a.slot.resolve()
host=slot/'Library/CoreServices/Native'
if os.getuid()==0 or slot.is_relative_to('/nautica/System') or not (host/'host/apps/terminal_service.napp').is_file():
    parser.error('Stage a disposable Native system tree as an ordinary user')
with tempfile.TemporaryDirectory() as temp:
    cmd=['/usr/bin/python3','-IB',root/'Naut/build.py',temp]
    if a.packages:cmd+=['--packages',a.packages]
    subprocess.run(cmd,check=True)
    system=Path(temp)/'nautica/System'
    for name in ['Applications/Utilities/naut','Applications/Utilities/firefox','Applications/Utilities/nautica-menu','Library/Naut']:
        if os.path.lexists(slot/name):raise SystemExit('Refusing to overwrite '+name)
    subprocess.run(['/usr/bin/python3','-IB',root/'native/integrate.py','--system',slot],check=True)
    shutil.copytree(system,slot,dirs_exist_ok=True)
    shutil.copy2(root/'boot/nautica-menu',slot/'Applications/Utilities/nautica-menu')
    print('Seal this tree after staging. Run nautica-menu plan after the first successful trial boot.')
