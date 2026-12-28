"""Capture one disposable Shoal boot, stopping for each sign-in before entering its code."""
import argparse
from pathlib import Path
import shutil
import socket
import sys
import tempfile
import time

sys.path.insert(0,str(Path(__file__).resolve().parent))
from check import Guest

def tour(g):
    g.boot("normal","boot")
    g.wait("STAGE 3")
    g.sock=socket.socket(socket.AF_UNIX)
    g.sock.settimeout(5)
    g.sock.connect(str(g.root/"monitor"))
    g.prompt()
    g.wait("STAGE 4")
    g.shot("01-startup")
    g.wait("LOGIN 10")
    time.sleep(.5)
    g.shot("02-sign-in")
    g.login(10)
    g.wait("first frame")
    time.sleep(4)
    g.shot("03-desktop")
    g.key("meta_l-spc",.45)
    g.text("calculator")
    time.sleep(.4)
    g.shot("04-search")
    g.key("ret",1)
    g.shot("05-calculator")
    g.vt(1)
    g.wait("LOGIN 1")
    g.login(1)
    g.wait(r"Name:\s+nautica-console")
    g.shot("06-console")
    g.key("7",.5)
    g.wait(r"Name:\s+shoal")
    for line in ("uname -r","take project notes","pwd","let sea = atlantic","echo $sea","up","ls"):
        g.text(line)
        g.key("ret",.38)
    g.shot("07-shoal")
    g.key("ctrl-d")
    g.vt(0)
    g.shutdown()

if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("directory",type=Path)
    p.add_argument("proof",type=Path)
    p.add_argument("--runtime",type=Path,default=Path.home()/"Downloads/Pacific Arch Desktop VM/runtime")
    args=p.parse_args()
    args.proof.mkdir(mode=0o700)
    with tempfile.TemporaryDirectory() as tmp:
        for name in ("inventory.json","system.raw","guest-code","linux","initrd"):
            shutil.copyfile(args.directory/name,Path(tmp)/name)
        g=Guest(Path(tmp),args.runtime.resolve(),args.proof.resolve())
        try:tour(g)
        finally:g.stop()
