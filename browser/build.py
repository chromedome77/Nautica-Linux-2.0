#!/usr/bin/env python3
"""Build Pacific Browser: one program with its engine's library, helper and data beside it.

    build.py FOLDER             the app, into FOLDER

It needs what web/build.py needs, and the packages sqlite, libsecret and gtk3.
"""
import importlib.util
from pathlib import Path
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
made = importlib.util.spec_from_file_location("web_build",HERE.parent/"web/build.py")
web = importlib.util.module_from_spec(made)
made.loader.exec_module(web)
PACKAGES = ("gtk+-3.0","libsecret-1","sqlite3")


def build(out):
    out = Path(out).resolve()
    web.build(out)
    parts = web.wanted(["PacificWeb"])
    flags = subprocess.run(["pkg-config","--cflags",*PACKAGES],check=True,capture_output=True,text=True).stdout.split()
    libs = subprocess.run(["pkg-config","--libs",*PACKAGES],check=True,capture_output=True,text=True).stdout.split()
    part = web.WORK/"browser.o"
    subprocess.run(["cc","-O2","-Wall","-fPIC","-c",str(HERE/"C/browser.c"),"-o",str(part),*flags],check=True)
    web.program(out,"PacificBrowser",sorted((HERE/"Sources").glob("*.swift")),parts,"-I",HERE/"C",part,*[l for l in libs if l.startswith("-l")])
    shutil.copytree(HERE/"Data",out/"Data",dirs_exist_ok=True)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    build(sys.argv[1])
