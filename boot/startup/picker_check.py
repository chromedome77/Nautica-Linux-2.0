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
        row={"del":1,"mouse":2,"space":0,"hub":0,"late":0,"absent":0,"jitter":0,"back":0,"windows":0,"invalid":0,"drift":0,"malformed":2}.get(test,test)
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            g=Guest(root,runtime,proof,public=True)
            g.tag=str(test)
            g.serial=proof/(g.tag+".log")
            boot=disk
            if test in ("failure","config","windows","invalid","drift","malformed"):
                boot=root/"missing.img"
                shutil.copyfile(disk,boot)
                fat=str(boot)+"@@1M"
                if test in ("failure","config"):
                    path="/vmlinuz-linux" if test=="failure" else "/loader/entries/arch.conf"
                    sp.run(["mdel","-i",fat,"::"+path],check=True)
                    row=2
                elif test in ("drift","malformed"):
                    entry="::/loader/entries/arch.conf"
                    changed=root/"changed.conf"
                    sp.run(["mcopy","-i",fat,entry,changed],check=True)
                    value=b"nautica.drift=1" if test=="drift" else b"initrd=/other.img"
                    changed.write_bytes(changed.read_bytes().replace(b" rw ",b" rw "+value+b" "))
                    sp.run(["mcopy","-o","-i",fat,changed,entry],check=True)
                else:
                    # Stand-in only. Prove an optional EFI child runs and returns to the picker.
                    sp.run(["mmd","-i",fat,"::/EFI/Microsoft","::/EFI/Microsoft/Boot"],check=True)
                    stub=root/"child.efi"
                    if test=="windows":
                        sp.run(["clang","-target","x86_64-w64-mingw32","-ffreestanding","-x","c","-c","-","-o",root/"child.o"],
                               input=b"unsigned long long child(void){return 0x8000000000000015ULL;}",check=True)
                        sp.run(["ld","-mi386pep","--subsystem","10","--entry","child","--image-base","0x12000000",
                                root/"child.o","-o",stub],check=True)
                    else:stub.write_bytes(b"MZ")
                    sp.run(["mcopy","-i",fat,stub,"::/EFI/Microsoft/Boot/bootmgfw.efi"],check=True)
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
                def selected(im,index,count=2):
                    cx=960+(2*index-count+1)*160
                    r,g,b=im.getpixel((round((cx+20)*im.width/1920),round(674*im.height/1080)))
                    return r<80 and 80<g<180 and b>210
                def area(im,x,y,w,h):
                    return im.crop(tuple(round(n*im.height/1080) for n in (x,y,x+w,y+h)))
                def menu():
                    g.key("right")
                    require(selected(g.shot("options"),1),"Missed Options")
                    g.key("ret",.4)
                    require(selected(g.shot("tools"),0,5),"Missed Hardware Tools")
                count=3 if test=="windows" else 2
                while time.monotonic()<end:
                    g.send("screendump frame.ppm")
                    with Image.open(root/"frame.ppm") as im:
                        if im.size==mode and selected(im,0,count):break
                    time.sleep(.09)
                else:
                    g.shot("missing")
                    raise RuntimeError("Drive picker did not load")
                first=g.shot("menu")
                # The keyboard message is wider than the usual two-second label.
                waiting=any(max(p)<170 for p in area(first,735,748,24,52).get_flattened_data())
                require(waiting==(test in ("late","absent")),"Wrong initial keyboard wait")
                if test in ("hub","late"):
                    if test=="late":
                        time.sleep(2.2)
                        g.send("device_add usb-kbd,id=late")
                        time.sleep(.8)
                    key,back=("down","up") if test=="late" else ("up","down")
                    g.key(key,.5)
                    require(selected(g.shot("first"),1),"First arrow missed")
                    time.sleep(2.2)
                    require(selected(g.shot("paused"),1),"First arrow did not pause")
                    g.key(back,.5)
                    require(selected(g.shot("back"),0),"Return arrow missed")
                    g.key("ret")
                elif test in ("failure","config","windows","malformed"):
                    if test=="windows":
                        g.key("right")
                        require(selected(g.shot("windows"),1,3),"Missing secondary loader")
                        g.key("ret")
                    time.sleep(3)
                    frame=g.shot("error")
                    require(selected(frame,int(test=="windows"),count) and
                            any(r>130 and r-b>65 for r,_,b in area(frame,800,808,320,32).get_flattened_data()),"Missing EFI error")
                    if test=="windows":g.key("left");g.key("ret")
                    else:menu();g.key("right");g.key("ret")
                elif test=="del":
                    for i in range(4):g.key("delete",.08)
                elif test=="jitter":
                    for x in (1,-1,3,-2,2,-1):
                        g.send(f"mouse_move {x} 1")
                        time.sleep(.10)
                elif test=="mouse":
                    def move(x,y):
                        g.send(f"mouse_move {x} {y}")
                        time.sleep(.13)
                    def click():
                        for button in [1,0]:
                            g.send("mouse_button "+str(button))
                            time.sleep(.10)
                    move(80,-40);move(80,-40)
                    time.sleep(2.15)
                    require(selected(g.shot("moved"),0),"Motion did not pause or changed the choice")
                    click()
                    require(selected(g.shot("picked"),1),"Could not select Options")
                    move(0,107);move(0,107);click()
                    require(selected(g.shot("opened"),0,5),"Continue did not open Options")
                    for _ in range(4):move(-120,-52)
                    click();click()
                elif test=="back":
                    menu()
                    g.key("left")
                    require(selected(g.shot("wrapped"),4,5),"Wrap missed LTS")
                    g.key("esc")
                    require(selected(g.shot("parent"),1),"Esc lost the parent selection")
                    g.key("left");g.key("ret")
                elif test=="space":
                    g.key("spc")
                    time.sleep(2.2)
                    require(selected(g.shot("paused"),0),"Space missed")
                    g.key("ret")
                elif row in range(1,6):
                    menu()
                    for _ in range(row-1):g.key("right")
                    require(selected(g.shot("selection"),row-1,5),"Highlight missed")
                    g.key("ret")
                if row in (0,4,5):
                    require(g.proc.wait(timeout=40)==0 and "BOOT OK" in g.log(),"Arch probe failed")
                    require(("nautica.drift=1" in g.log())==(test=="drift"),"Picker used stale Arch options")
                    require(("-lts" in g.log())==(row==5),"Unexpected fallback kernel")
                    require(("systemd.unit=multi-user.target" in g.log())==(row==4),"Unexpected Safe Mode options")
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
        [int(x) if x.isdigit() else x for x in sys.argv[5:]] or [*range(6),"del","space","mouse","escape","failure","config","windows","invalid","drift","malformed","back","jitter","hub","late","absent"])
