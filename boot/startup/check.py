"""Boot the removable image in QEMU, including each fallback. All target disks are temporary."""
from pathlib import Path
import argparse
import os
import shutil
import socket
import subprocess as sp
import sys
import tempfile
import time

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from check import Guest,require
from hardware.image import MAIN,LTS
from startup.preview import checked,command,RUNTIME

def pixel(frame,x,y,color,tolerance=0):
    w,h=frame.size
    scale=min(w/1280,h/800)
    actual=frame.getpixel((round(w/2+(x-640)*scale),round(h/2+(y-400)*scale)))
    require(max(abs(a-b) for a,b in zip(actual,color))<=tolerance,f"Wrong pixel {x},{y} at {w}x{h} ({actual})")

def motion(g):
    start=time.monotonic()
    for i in range(1500):
        g.send("mouse_move "+("2" if (i//30)%2==0 else "-2")+" 0")
        delay=start+(i+1)/500-time.monotonic()
        if delay>0:time.sleep(delay)
    time.sleep(.6)
    require("SESSION EXIT" not in g.log().split("RAM DESK UID")[-1],"Lost control under pointer load")

def test(g,disk,choice,video):
    g.serial=g.proof/(g.tag+".log")
    print("Boot",g.tag,flush=True)
    cmd=command(g.runtime,disk,g.root,True,video)
    cmd[cmd.index("usb-mouse")]="usb-mouse,id=pointer"
    cmd+=["-S","-drive","file=nvme.raw,if=none,format=raw,id=ssd","-device","nvme,serial=NAUTICATEST,drive=ssd",
          "-drive","file=sata.raw,if=none,format=raw,id=hdd","-device","ide-hd,drive=hdd,bus=ide.0"]
    with g.serial.open("xb") as out:
        g.proc=sp.Popen(cmd,cwd=g.root,env={"QEMU_MODULE_DIR":str(g.runtime/"modules")},stdout=out,stderr=sp.STDOUT)
    # Start the firmware countdown only after the monitor is ready.
    deadline=time.monotonic()+8
    while not (g.root/"monitor").exists():
        require(g.proc.poll() is None and time.monotonic()<deadline,"QEMU monitor failed to start")
        time.sleep(.05)
    g.sock=socket.socket(socket.AF_UNIX)
    g.sock.settimeout(5)
    g.sock.connect(str(g.root/"monitor"))
    g.prompt()
    g.send("cont")
    g.wait(r"Boot in 2s\.",timeout=65)
    g.shot("entries")
    if choice==1:
        for _ in range(3):g.key("spc")
        time.sleep(2.2)
        require("Boot in 1s." not in g.log(),"Countdown kept running")
        g.shot("rescue")
    for _ in range(choice):g.key("down")
    if choice:g.key("ret")
    g.wait("STARTUP UID 65534" if not choice else "RAM DESK UID 1000",timeout=40)
    time.sleep(1.25)
    for msg in ("NAUTICA "+(LTS if choice else MAIN),"KEYBOARD USB","DEVICE block   sda","DEVICE block   nvme0n1","DEVICE block   vda",
                "RAM session. No system disk mounted."):
        require(msg in g.log(),msg)
    if not choice:
        require("RAM DESK" not in g.log(),"Startup bypassed")
        accent=(243,47,73)
        pixel(g.shot("overview"),36,200,accent)
        motion(g)
        pixel(g.shot("after-motion"),36,200,accent)
        g.key("b");g.key("esc")
        g.key("p");g.key("esc")
        g.key("2");g.key("r")
        pixel(g.shot("storage"),36,262,accent)
        if g.tag=="main":
            g.send("device_del pointer")
            time.sleep(.7)
            n=len(g.log())
            g.send("device_add usb-mouse,id=pointer2")
            g.wait("INPUT 3 mouse",n)
            for event in ("mouse_move -830 -202","mouse_button 1","mouse_button 0"):
                g.send(event)
                time.sleep(.22)
        else:g.key("right")
        pixel(g.shot("devices"),36,324,accent)
        g.key("pgdn");g.key("4");g.key("m");g.key("v",.65)
        shot=g.shot("checks")
        for y in (325,519):pixel(shot,672,y,(86,219,178))
        if g.tag=="main":
            for event in ("mouse_move 895 420","mouse_button 1","mouse_button 0"):
                g.send(event)
                time.sleep(.2)
        else:g.key("ret")
        g.wait("RAM DESK UID 1000")
        time.sleep(.3)
    else:
        require("STARTUP UID" not in g.log(),"LTS did not bypass startup")
    require("LOGIN " not in g.log() and "SIGNED IN" not in g.log(),"Unexpected authentication")
    time.sleep(.7)
    frame=g.shot("recovery")
    if choice==2:
        require("KMS " not in g.log() and "SCANOUT" not in g.log(),"Text fallback used graphics")
        g.key("1")
        g.shot("system")
        g.key("q")
        for key in ("5","6"):
            g.key(key,.6)
            g.shot("tool"+key)
            g.key("spc")
    else:
        pixel(frame,411,185,(255,250,233))
        motion(g)
        g.key("m",.55)
        g.key("v",.7)
        frame=g.shot("system")
        # A 660×400 System Check window opens second at 254,129.
        for y in (416,442):pixel(frame,287,y,(148,212,189))
        g.key("esc")
        g.key("d")
        pixel(g.shot("log"),362,148,(255,250,233))
        g.key("esc")
        g.key("2")
        pixel(g.shot("files"),362,148,(255,250,233))
        g.key("esc")
    if not choice:
        n=len(g.log())
        g.key("q")
        g.wait("STARTUP UID 65534",n)
        time.sleep(.45)
        pixel(g.shot("return"),36,200,accent)
        k="b" if g.tag=="efi" else "p"
        g.key(k);g.key(k)
        require(g.proc.wait(timeout=12)==0 and ("RESTART" if k=="b" else "POWER OFF") in g.log(),"Failed exit")
    else:g.shutdown(menu=True,volume=False)
    require("LOGIN " not in g.log(),"Unexpected code prompt")

if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("directory",type=Path)
    p.add_argument("proof",type=Path)
    p.add_argument("--runtime",type=Path)
    args=p.parse_args()
    args.proof.mkdir(mode=0o700)
    disk=checked(args.directory.resolve())
    local=disk.parent/"runtime"
    runtime=args.runtime or (local if local.is_dir() else RUNTIME)
    for tag,choice,video in (("desk",1,"VGA"),("text",2,"VGA"),("main",0,"VGA"),("efi",0,"ramfb")):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)

            # Keep the partition table areas empty so firmware never parses random headers.
            targets={root/name:bytes(1<<20)+os.urandom(6<<20)+bytes(1<<20) for name in ("sata.raw","nvme.raw")}
            for path,b in targets.items():path.write_bytes(b)
            g=Guest(root,runtime.resolve(),args.proof.resolve(),public=True)
            g.tag=tag
            boot=disk
            if choice==1:
                boot=root/"damaged.img"
                shutil.copyfile(disk,boot)
                bad=root/"bad"
                bad.write_bytes(b"Invalid primary boot archive")
                sp.run(["mcopy","-o","-i",str(boot)+"@@1M",bad,"::/initrd"],check=True)
            try:test(g,boot,choice,video)
            finally:g.stop()
            for path,b in targets.items():require(path.read_bytes()==b,"Disk changed "+path.name)
    checked(args.directory.resolve())
    print("Startup, LTS Desk, text console and disk isolation passed")
