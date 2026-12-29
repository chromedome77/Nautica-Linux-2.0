"""Inspect the workstation EFI choices on a disposable Q35 guest. No workstation disks."""
from pathlib import Path
import os
import shutil
import socket
import subprocess as sp
import sys
import tempfile
import time
from PIL import Image

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from startup.preview import checked,command
from check import Guest,require
from startup.grub_check import check_header

def run(folder,preview,proof,mode,choices):
    runtime=preview.resolve()/"runtime"
    disk=checked(folder.resolve())
    proof=proof.resolve()
    proof.mkdir(mode=0o700)
    for test in choices:
        row={"del":1,"mouse":2,"space":0}.get(test,test)
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            g=Guest(root,runtime,proof,public=True)
            g.tag=str(test)
            g.serial=proof/(g.tag+".log")
            boot=disk
            if test=="failure":
                boot=root/"missing.img"
                shutil.copyfile(disk,boot)
                sp.run(["mdel","-i",str(boot)+"@@1M","::/vmlinuz-linux"],check=True)
                row=2
            cmd=command(runtime,boot,root,True,"VGA,vgamem_mb=64" if mode[0]>1920 else "VGA,vgamem_mb=8")
            cmd+=["-smbios","type=1,product=Nautica Boot Test"]
            with g.serial.open("xb") as f:
                g.proc=sp.Popen(cmd,cwd=root,env={"QEMU_MODULE_DIR":str(runtime/"modules")},stdout=f,stderr=sp.STDOUT)
            try:
                end=time.monotonic()+20
                while not (root/"monitor").exists():
                    require(g.proc.poll() is None and time.monotonic()<end,"Monitor unavailable")
                    time.sleep(.05)
                g.sock=socket.socket(socket.AF_UNIX)
                g.sock.settimeout(5)
                g.sock.connect(str(root/"monitor"))
                g.prompt()
                if test=="escape":
                    while time.monotonic()<end and "Arch Linux (safe)" not in g.log():g.key("spc",.06)
                    require("Arch Linux (safe)" in g.log(),"Original loader unavailable")
                    g.key("home")
                    for _ in range(4):g.key("down")
                    g.shot("original")
                    g.key("ret")
                    require(g.proc.wait(timeout=40)==0 and "BOOT OK" in g.log(),"Direct Arch boot failed")
                    selected=next(l.split()[-1] for l in g.log().splitlines() if l.startswith("EFI LoaderEntrySelected "))
                    require(bytes.fromhex(selected)[4:].decode("utf-16-le").strip(chr(0))=="arch.conf","Wrong direct entry")
                    print("Early Space -> direct Arch passed",flush=True)
                    continue
                def selected(im,index):
                    x,y=im.size
                    r,b,c=im.getpixel((int(x*0.33),round((362+index*78)*y/1080)))
                    return r<50 and 75<b<165 and c>190
                while time.monotonic()<end:
                    g.send("screendump frame.ppm")
                    with Image.open(root/"frame.ppm") as im:
                        if im.size==mode and selected(im,0):break
                    time.sleep(.12)
                else:
                    g.shot("missing")
                    raise RuntimeError("Theme did not load")
                check_header(g.shot("menu"))
                if test=="failure":
                    time.sleep(3)
                    g.shot("error")
                    g.key("down");g.key("down");g.key("ret")
                elif test=="del":
                    for i in range(4):g.key("delete",.08)
                elif test=="mouse":
                    for _ in range(4):
                        g.send("mouse_move -90 -8")
                        time.sleep(.15)
                    g.shot("moved")
                    time.sleep(2.2)
                    require(selected(g.shot("pointer"),2),"Pointer missed Recovery Desk")
                    for button in [1,0]:
                        g.send("mouse_button "+str(button))
                        time.sleep(.2)
                elif test!=0:
                    g.key("spc")
                    time.sleep(2.2)
                    for _ in range(row):g.key("down")
                    require(selected(g.shot("selection"),row),"Highlight missed")
                    g.key("ret")
                if row in (0,4,5):
                    require(g.proc.wait(timeout=40)==0 and "BOOT OK" in g.log(),"Arch probe failed")
                    require(("-lts" in g.log())==(row==5),"Unexpected fallback kernel")
                elif row in (2,3):
                    g.wait("RAM DESK UID 1000",timeout=45)
                    require("-lts" in g.log(),"Recovery kernel")
                    require(("SCANOUT" not in g.log())==(row==3),"Unexpected console")
                    time.sleep(.75)
                    g.shot("desk")
                else:
                    g.wait("STARTUP UID 65534",timeout=45)
                    time.sleep(1)
                    g.shot("startup")
                    require("RAM DESK UID" not in g.log(),"Accidental recovery")
                    g.key("ret")
                    g.wait("RAM DESK UID 1000")
                require("LOGIN " not in g.log(),"Unexpected login prompt")
                print(mode,"test",test,"passed",flush=True)
            finally:g.stop()

if __name__=="__main__":
    os.umask(0o077)
    run(*map(Path,sys.argv[1:4]),tuple(map(int,sys.argv[4].split("x"))),
        [int(x) if x.isdigit() else x for x in sys.argv[5:]] or [*range(6),"del","space","mouse","escape","failure"])
