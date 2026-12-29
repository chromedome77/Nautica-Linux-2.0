#!/usr/bin/python3 -IB
"""Enable or remove the account's compact Graphite header bars for GTK clients."""
import argparse
import os
from pathlib import Path
import stat
import tempfile

ART = Path(__file__).resolve().parent/"share/graphite"


def configure(config, enable, art=ART):
    changes = []
    for version in (3,4):
        source = art/f"gtk-{version}.css"
        if enable and not source.is_file():
            raise FileNotFoundError(source)
        line = f'@import url("{source.as_uri()}"); /* Nautica Graphite */\n'.encode()
        folder = config/f"gtk-{version}.0"
        path = folder/"gtk.css"
        if folder.is_symlink():
            raise PermissionError(folder)
        try:
            info = path.lstat()
            if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_nlink != 1:
                raise PermissionError(path)
            before = path.read_bytes()
            mode = info.st_mode & 0o777
        except FileNotFoundError:
            before,mode = b"",0o600
        after = (line if enable else b"") + before.replace(line,b"")
        if before != after:
            changes.append((path,mode,after))
    for path,mode,data in changes:
        path.parent.mkdir(parents=True,exist_ok=True,mode=0o700)
        with tempfile.NamedTemporaryFile(dir=path.parent,delete=False) as f:
            f.write(data)
            os.fchmod(f.fileno(),mode)
        try:
            os.replace(f.name,path)
        finally:
            Path(f.name).unlink(missing_ok=True)


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--remove",action="store_true")
    options=parser.parse_args()
    if os.geteuid()==0:
        parser.error("Run this command as the desktop user.")
    config=Path(os.getenv("XDG_CONFIG_HOME") or Path.home()/".config")
    configure(config,not options.remove)
    print("Reopen apps to see the updated title bars.")
