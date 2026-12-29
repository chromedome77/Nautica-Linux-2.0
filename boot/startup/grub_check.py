"""Inspect the Nautica GRUB choices on a disposable Q35 guest. No workstation disks."""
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

def check_header(im):
    # Sample both menu renderers in the plate's 1080p coordinates, outside the live timer.
    scale=im.height/1080
    def sample(x,y):
        return im.getpixel((round((138+x)*scale),round((151+y)*scale)))[:3]
    def mint(x,y):
        r,g,b=sample(x,y)
        return g>160 and g-r>55 and b>130
    require(mint(65,94) and mint(105,72),"Missing mint N")
    ink=[any(min(sample(x,y))>170 for y in range(60,109)) for x in range(120,408)]
    require(sum(b and not a for a,b in zip([False]+ink,ink))==6,"Expected six letters after the N")
    require(any(sample(x,y)[1]>96 for x in range(622,648) for y in range(35,84)),"Missing wave")

def run(folder,preview,proof,mode,choices):
    runtime=preview.resolve()/"runtime"
    disk=checked(folder.resolve())
    proof=proof.resolve()
    proof.mkdir(mode=0o700)
    for row in choices:
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            shutil.copyfile(preview/"recovery-code",root/"guest-code")
            g=Guest(root,runtime,proof)
            g.tag=str(row)
            g.serial=proof/(g.tag+".log")
            cmd=command(runtime,disk,root,True,"VGA,vgamem_mb=64")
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
                def selected(im,index):
                    x,y=im.size
                    r,b,c=im.getpixel((int(x*0.33),round((368+index*78)*y/1080)))
                    return r<50 and 75<b<165 and c>190
                while time.monotonic()<end:
                    g.send("screendump frame.ppm")
                    with Image.open(root/"frame.ppm") as im:
                        if im.size==mode and selected(im,0):break
                    time.sleep(.12)
                else:raise RuntimeError("Theme did not load")
                check_header(g.shot("menu"))
                if row:
                    g.key("spc")
                    time.sleep(2.2)
                    for _ in range(row):g.key("down")
                    require(selected(g.shot("selection"),row),"Highlight missed")
                    g.key("ret")
                if row>=3:
                    require(g.proc.wait(timeout=40)==0 and "BOOT OK" in g.log(),"Arch probe failed")
                    require(("-lts" in g.log())==(row==5),"Unexpected fallback kernel")
                elif row:
                    g.wait("LOGIN 10",timeout=45)
                    require("-lts" in g.log(),"Recovery kernel")
                    require(("SCANOUT" not in g.log())==(row==2),"Unexpected console")
                    time.sleep(.5)
                    g.shot("login")
                    g.login(10)
                    time.sleep(.8)
                    g.shot("signed-in")
                else:
                    g.wait("STARTUP UID 65534",timeout=45)
                    time.sleep(1)
                    g.shot("startup")
                require(g.code not in g.log(),"Login code appeared on serial")
                print(mode,"row",row+1,"passed",flush=True)
            finally:g.stop()

if __name__=="__main__":
    os.umask(0o077)
    run(*map(Path,sys.argv[1:4]),tuple(map(int,sys.argv[4].split("x"))),list(map(int,sys.argv[5:])) or range(6))
