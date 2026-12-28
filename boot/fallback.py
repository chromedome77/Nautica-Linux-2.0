"""Boot through a panic, absent trial, offline second fallback and intact trial in scratch QEMU."""
import hashlib
import json
from pathlib import Path
import shutil
import sys
import tempfile

sys.path.insert(0,str(Path(__file__).resolve().parent))
from check import Guest,require
from run import choose,reaches_login

def digest(path):
    with path.open("rb") as f:return hashlib.file_digest(f,"sha256").hexdigest()

def test(g):
    root=g.root
    release=json.loads((root/"inventory.json").read_text())["kernels"]["current"]
    def probe(cmd,work,env):
        if cmd[cmd.index("-kernel")+1].name=="linux":
            # Exit PID 1 before sign-in on just this disposable trial.
            cmd[cmd.index("-append")+1]+=" rdinit=/usr/bin/ls"
        return reaches_login(cmd,work,env)
    def select(expected,tag,fn=reaches_login):
        before=digest(root/"system.raw")
        mode,net=choose(g.runtime,root,"normal",False,root,{"QEMU_MODULE_DIR":str(g.runtime/"modules")},fn)
        require((mode,net)==(expected,False),f"Wrong fallback {mode}")
        require(digest(root/"system.raw")==before,"Probe wrote to disk")
        g.start(mode,tag)
        g.processes(["init","seatd","labwc","bwrap","PacificNative"])
        if mode=="current":
            require("NAUTICA "+release in g.log(),"Wrong distribution kernel")
        g.shutdown()
    select("normal","healthy")
    select("current","panic",probe)
    for path in ("linux","initrd"):(root/path).unlink()
    select("current","missing")
    (root/"current-initrd").write_bytes(b"unusable")
    select("backup","second")

if __name__=="__main__":
    source,proof=map(Path,sys.argv[1:])
    proof.mkdir(mode=0o700)
    runtime=Path.home()/"Downloads/Pacific Arch Desktop VM/runtime"
    with tempfile.TemporaryDirectory() as tmp:
        for name in ("inventory.json","guest-code","system.raw","linux","initrd","current","current-initrd","linux-lts","recovery-initrd"):
            shutil.copyfile(source/name,Path(tmp)/name)
        g=Guest(Path(tmp),runtime,proof.resolve())
        try:test(g)
        finally:g.stop()
