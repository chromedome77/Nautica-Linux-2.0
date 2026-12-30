"""Adjust Arch paths in a disposable, version-checked Nautica tree."""
from pathlib import Path
import sys,re
root=Path(sys.argv[1])
for p in (root/'host').glob('*/*'):
    if not p.is_file() or p.is_symlink(): continue
    before=p.read_text()
    after=re.sub(r'"usr/lib",( *)"/lib64"',r'"usr/lib64",\1"/lib64"',before)
    if after!=before: p.write_text(after)
def patch(name,old,new):
    p=root/name
    s=p.read_text()
    assert s.count(old)==1,(name,old)
    p.write_text(s.replace(old,new))
patch('host/apps/app_service.napp','            return (trusted("/usr/bin/chromium"),),"Chromium"','''            # An absent optional browser must not invalidate the entire catalogue.
            try:
                return (trusted("/usr/bin/chromium"),),"Chromium"
            except OSError:
                return None''')
patch('host/apps/app_sandbox.napp','"/usr/bin/swaybg -c \'#e5e8ee\'"','shlex.join([str(HERE/"support/swaybg"),"-c","#e5e8ee"])')
patch('host/files/svg_guard.nfiles','"--ro-bind",str(path),"/drawing.svg"', '''"--ro-bind",str(Path(__file__).resolve().parents[2]/"support/rsvg-convert"),"/opt/rsvg-convert","--ro-bind",str(path),"/drawing.svg"''')
patch('host/files/svg_guard.nfiles','"/usr/bin/rsvg-convert"','"/opt/rsvg-convert"')
