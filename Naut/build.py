#!/usr/bin/python3 -I
"""Stage Nautica system files without writing to the live desktop."""
import argparse
import hashlib
import json
import re
import shutil
from pathlib import Path

source = Path(__file__).resolve().parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('stage', type=Path)
parser.add_argument('--packages', type=Path, help='directory of verified offline archive candidates')
args = parser.parse_args()
root = args.stage / 'nautica/System'
if root.exists():
    raise SystemExit('Choose a new stage. Existing system files will not be replaced.')
library = root / 'Library/Naut'
utilities = root / 'Applications/Utilities'
catalog = (source / 'catalog.json').read_bytes()
checksum = hashlib.sha256(catalog).hexdigest()
if "LOCAL='"+checksum+"'" not in (source / 'repository.py').read_text():
    raise SystemExit('Source catalog has changed. Review its checksum before building.')
library.mkdir(parents=True)
utilities.mkdir(parents=True)
for name in ['repository.py', 'compatibility.py', 'catalog.json', 'repo.conf']:
    shutil.copyfile(source / name, library / name)
    (library / name).chmod(0o644)
if args.packages:
    out = library / 'Packages'
    out.mkdir()
    for key, item in json.loads(catalog)['packages'].items():
        if not re.fullmatch('[a-z0-9-]+',key):
            raise SystemExit('Invalid package name')
        path = out / (key+'.tar.zst')
        shutil.copyfile(args.packages / path.name, path)
        with path.open('rb') as archive:
            if hashlib.file_digest(archive,'sha256').hexdigest()!=item['sha256']:
                raise SystemExit('Archive mismatch: '+key)
shutil.copyfile(source / 'naut', utilities / 'naut')
(utilities / 'naut').chmod(0o755)
print(root)
