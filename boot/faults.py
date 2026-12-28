"""Offline fault injection. Every write, including debugfs, targets a new temporary directory."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess as sp
import sys
import tempfile

HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE))
from check import Guest, file, require
from run import command


def test(g,source):
    root=g.root
    disk=root/"system.raw"
    clean=file(disk,"rc.xml")
    require(clean.startswith(b"<?xml"),"Expected an intact guest")
    for mode in ("normal","backup","repair","console"):
        cmd=command(g.runtime,root,mode)
        require(cmd[cmd.index("-nic")+1]=="none" and "-netdev" not in cmd,"Unexpected networking")
    for name,mode in (("linux","normal"),("initrd","normal"),("linux-lts","backup"),
                      ("recovery-initrd","repair"),("rescue.raw","console")):
        with (root/name).open("r+b") as f:
            byte=f.read(1)
            f.seek(0)
            f.write(bytes([byte[0]^1]))
            f.flush()
            try:
                command(g.runtime,root,mode)
            except ValueError as e:
                require("integrity check failed for "+name in str(e),"Incorrect rejection")
            else:
                raise RuntimeError("Damaged image accepted: "+name)
            f.seek(0)
            f.write(byte)
        print("Rejected damaged",name,flush=True)

    sentinel=b"keep this document\n"
    damaged=b"bad config\n"
    (root/"note").write_bytes(sentinel)
    (root/"bad").write_bytes(damaged)
    def prepare(edits):
        shutil.copyfile(source/"system.raw",disk)
        sp.run(["debugfs","-w","-f","-",disk],cwd=root,check=True,stdout=sp.DEVNULL,
               text=True,input="write note /Work/keep.txt\n"+edits+"\n")
        require(file(disk,"Work/keep.txt")==sentinel,"Sentinel missing")
    def finish():
        require(file(disk,"Work/keep.txt")==sentinel,"User file changed")
        sp.run(["e2fsck","-fn",disk],check=True,stdout=sp.DEVNULL)

    bad="rm /rc.xml\nwrite bad /rc.xml\nset_inode_field /rc.xml uid 0"
    prepare(bad)
    require(file(disk,"rc.xml")==damaged,"Fault not applied")
    # A distinct test PID 1 stops after sync and before rename. No stall switch
    # exists in the distributed init. Replace only the test copy of the archive.
    sp.run(["c++","-std=c++20","-Os","-DNAUTICA_TEST_CUT","-I/usr/include/libdrm",HERE/"init.cpp","-o",root/"init",
            "-ldrm","-lseccomp","-lpam","-lpam_misc"],check=True)
    archive=root/"recovery-initrd"
    manifest=root/"inventory.json"
    with archive.open("ab") as out:
        sp.run(["cpio","--quiet","--owner=0:0","-o","-H","newc"],cwd=root,
               stdout=out,input=b"init\n",check=True)
    record=json.loads(manifest.read_text())
    with archive.open("rb") as f:
        record["digests"][archive.name]=hashlib.file_digest(f,"sha256").hexdigest()
    manifest.write_text(json.dumps(record))
    g.boot("repair","cut",plain=True)
    g.wait("STAGED BEFORE RENAME")
    g.proc.kill()
    g.proc.wait(timeout=10)
    require(file(disk,"rc.xml")==damaged and file(disk,"rc.xml.previous")==damaged and
            file(disk,"rc.xml.new")==clean,"Power loss at wrong boundary")
    for target in (archive,manifest):
        shutil.copyfile(source/target.name,target)
    g.start("repair","resume",plain=True)
    require("RESTORED rc.xml" in g.log(),"Interrupted repair did not resume")
    g.shutdown()
    require(file(disk,"rc.xml")==clean and file(disk,"rc.xml.previous")==damaged,"Recovery mismatch")
    finish()
    g.start("repair","repeat",plain=True)
    require("RESTORED" not in g.log() and "SYSTEM verified" in g.log(),"Unnecessary rewrite")
    g.shutdown()
    require(file(disk,"rc.xml.previous")==damaged,"Lost prior version")
    finish()

    for tag,edits in [
        ("collision",bad+"\nwrite note /rc.xml.previous\nset_inode_field /rc.xml.previous uid 0"),
        ("redirect","rm /rc.xml\nsymlink /rc.xml /system/Work/keep.txt"),
        ("wrong-volume","rm /.format"),
        ("missing","rm /labwc\nrm /rc.xml\nrm /PacificNative")]:
        prepare(edits)
        if tag=="redirect":
            info=sp.check_output(["debugfs","-R","stat /rc.xml",disk])
            require(b"symlink" in info and b"keep.txt" in info,"Redirect fault missing")
        g.start("repair",tag,plain=True)
        if tag=="missing":
            require("SYSTEM verified" in g.log() and g.log().count("RESTORED ")==3,"Incomplete replacement")
        else:
            require("SYSTEM unavailable" in g.log() and "RESTORED" not in g.log(),"Unexpected repair")
        g.shutdown(volume=tag!="wrong-volume")
        if tag=="collision":
            require(file(disk,"rc.xml")==damaged and file(disk,"rc.xml.previous")==sentinel,"Backup overwritten")
        if tag=="missing":
            for name in ("labwc","rc.xml","PacificNative"):
                require(file(disk,name)==file(source/"system.raw",name),"Wrong restored file "+name)
        finish()
    g.start("normal","cycles",plain=True)
    for _ in range(2):
        for n in range(1,10):
            g.vt(n)
            g.vt(0)
    require("SESSION EXIT" not in g.log(),"Session exited during VT cycling")
    g.shutdown()
    finish()


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("directory",type=Path)
    p.add_argument("proof",type=Path)
    p.add_argument("--runtime",type=Path,default=Path.home()/"Downloads/Pacific Arch Desktop VM/runtime")
    args=p.parse_args()
    args.proof.mkdir(mode=0o700)
    with tempfile.TemporaryDirectory() as tmp:
        root=Path(tmp)
        source=args.directory.resolve(strict=True)
        for name in ("inventory.json","system.raw","guest-code","linux","linux-lts","initrd","recovery-initrd","rescue.raw","rescue.sha256"):
            require((source/name).is_file() and not (source/name).is_symlink(),"Missing "+name)
            shutil.copyfile(source/name,root/name)
        guest=Guest(root,args.runtime.resolve(),args.proof.resolve())
        try:
            test(guest,source)
        finally:
            guest.stop()
    print("Offline fault suite passed.")
