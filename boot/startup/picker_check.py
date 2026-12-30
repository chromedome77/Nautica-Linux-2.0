"""Inspect the workstation EFI choices on a disposable Q35 guest. No workstation disks."""
from pathlib import Path
import os
import shutil
import select
import subprocess as sp
import sys
import tempfile
import time
from PIL import Image

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from startup.preview import checked,command
from check import Guest,require
from startup.grub_check import check_header

class Monitor:
    def __init__(self,proc):
        self.proc=proc
    def recv(self,n):
        require(select.select([self.proc.stdout],[],[],15)[0],"Unresponsive QEMU monitor")
        return os.read(self.proc.stdout.fileno(),n)
    def sendall(self,data):
        self.proc.stdin.write(data)
        self.proc.stdin.flush()
    def close(self):
        self.proc.stdin.close()
        self.proc.stdout.close()

def run(folder,preview,proof,mode,choices):
    runtime=preview.resolve()/"runtime"
    disk=checked(folder.resolve())
    proof=proof.resolve()
    proof.mkdir(mode=0o700)
    for test in choices:
        row={"del":1,"mouse":2,"space":0,"hub":0,"late":0,"absent":0}.get(test,test)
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
            if test in ("hub","late","absent"):
                cmd[cmd.index("-machine")+1]+=",i8042=off"
                i=cmd.index("usb-kbd")
                if test=="hub":
                    cmd[i:i+1]=["usb-hub,port=1","-device","usb-kbd,port=1.3"]
                else:del cmd[i-1:i+1]
            cmd[cmd.index("-monitor")+1]="stdio"
            cmd[cmd.index("-serial")+1]="file:"+str(g.serial)
            with (proof/(g.tag+".stderr")).open("xb") as err:
                g.proc=sp.Popen(cmd,cwd=root,env={"QEMU_MODULE_DIR":str(runtime/"modules")},
                                stdin=sp.PIPE,stdout=sp.PIPE,stderr=err)
            g.sock=Monitor(g.proc)
            try:
                end=time.monotonic()+30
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
                first=g.shot("menu")
                check_header(first)
                # The longer keyboard message starts left of the normal countdown.
                area=first.crop(tuple(round(n*first.height/1080) for n in (570,215,600,261)))
                waiting=any(green>170 and green-red>35 and blue>160 for red,green,blue in area.get_flattened_data())
                require(waiting==(test in ("late","absent")),"Wrong initial keyboard wait")
                if test in ("hub","late"):
                    if test=="late":
                        time.sleep(2.2)
                        g.send("device_add usb-kbd,id=late")
                        time.sleep(.8)
                    key,index,back=("down",1,"up") if test=="late" else ("up",5,"down")
                    g.key(key,.5)
                    require(selected(g.shot("first"),index),"First arrow missed")
                    time.sleep(2.2)
                    require(selected(g.shot("paused"),index),"First arrow did not pause")
                    g.key(back,.5)
                    require(selected(g.shot("back"),0),"Return arrow missed")
                    g.key("ret")
                elif test=="failure":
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
                elif test not in (0,"absent"):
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
        [int(x) if x.isdigit() else x for x in sys.argv[5:]] or [*range(6),"del","space","mouse","escape","failure","hub","late","absent"])
