"""Exercise the VM using real virtual keyboard events. Never mutate the supplied disk."""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import socket
import subprocess as sp
import sys
import tempfile
import time

from PIL import Image
sys.path.insert(0,str(Path(__file__).resolve().parent))
from run import command


def require(ok,message):
    if not ok:
        raise RuntimeError(message)


class Guest:
    def __init__(self,root,runtime,proof,*,public=False,**options):
        self.options=options
        self.root,self.runtime,self.proof=root,runtime,proof
        self.code=None if public else (root/"guest-code").read_text().strip()
        require(public or re.fullmatch("[a-f0-9]{16}",self.code),"Not a test guest")
        self.sock=None

    def log(self):
        return self.serial.read_text(errors="replace")

    def wait(self,pattern,offset=0,timeout=18):
        until=time.monotonic()+timeout
        while time.monotonic()<until and self.proc.poll() is None:
            match=re.search(pattern,self.log()[offset:],re.M)
            if match: return match
            time.sleep(.08)
        raise RuntimeError(f"Missing {pattern} in {self.serial}")

    def boot(self,mode,tag,net=False,plain=False):
        self.serial=self.proof/(tag+".log")
        self.tag=tag
        (self.root/"monitor").unlink(missing_ok=True)
        print("Boot",tag,flush=True)
        with self.serial.open("xb") as out:
            self.proc=sp.Popen(command(self.runtime,self.root,mode,net,plain,**self.options),cwd=self.root,
                stdout=out,stderr=sp.STDOUT,env={"QEMU_MODULE_DIR":str(self.runtime/"modules")})

    def start(self,mode,tag,net=False,plain=False,negative=False,desktop_pattern="first frame",login_timeout=18):
        self.boot(mode,tag,net,plain)
        self.wait(r"LOGIN 10(?![0-9])",timeout=login_timeout)
        self.sock=socket.socket(socket.AF_UNIX)
        self.sock.settimeout(5)
        self.sock.connect(str(self.root/"monitor"))
        self.prompt()
        time.sleep(.35)
        self.shot("login")
        require([int(n) for n in re.findall(r"^STAGE (\d+)",self.log(),re.M)]==list(range(1,7)),"Missing stage")
        if negative:
            if not plain:require("KMS 6" in self.log(),"Expected graphical sign-in")
            self.text("invalid")
            self.key("ret")
            self.wait("REFUSED 10")
            require("SIGNED IN" not in self.log(),"Bad login accepted")
            self.wait("REFUSED 10[\\s\\S]+LOGIN 10")
            time.sleep(.25)
        self.login(10)
        self.wait(desktop_pattern if mode in ("normal","current","backup") else "Name:\\s+nautica-console")
        time.sleep(.5)
        self.shot("start")

    def prompt(self):
        data=b""
        while not data.endswith(b"(qemu) "):
            part=self.sock.recv(4096)
            if not part: raise RuntimeError("Closed QEMU monitor")
            data+=part
        return data

    def send(self,line):
        self.sock.sendall(line.encode()+b"\n")
        self.prompt()

    def key(self,key,delay=.2):
        self.send(f"sendkey {key} 42")
        time.sleep(delay)

    def text(self,value):
        for c in value:
            self.key({" ":"spc",".":"dot","_":"shift-minus","-":"minus","=":"equal","$":"shift-4",">":"shift-dot",":":"shift-semicolon","|":"shift-backslash","/":"slash"}.get(c,c),.077)

    def login(self,number):
        self.text(self.code)
        self.key("ret")
        self.wait(rf"SIGNED IN {number}(?![0-9])")

    def vt(self,n):
        offset=len(self.log())
        self.key("shift-delete-"+str(n),.38)
        # seatd may prefix an event on the shared serial console.
        self.wait(rf"(?<![A-Za-z])VT {n or 10}(?![0-9])",offset)
        if n: self.shot("tty"+str(n))

    def shot(self,kind):
        self.send("screendump frame.ppm")
        image=Image.open(self.root/"frame.ppm").convert("RGB")
        require(len(image.getcolors(3) or [])!=1,"Blank display")
        image.save(self.proof/(self.tag+"-"+kind+".png"))
        return image

    def processes(self,expected):
        until=time.monotonic()+9
        while time.monotonic()<until:
            groups=re.findall("BEGIN TASKS\n(.*?)END TASKS",self.log(),re.S)
            if groups:
                lines=groups[-1].splitlines()
                if sorted(re.findall(r"Name:\s+(\S+)",groups[-1]))==sorted(expected):
                    for row in lines:
                        if not re.search(r"Name:\s+(init|seatd)\s",row):
                            require(re.search(r"Uid:\s+1000\s",row) and re.search(r"CapEff:\s+0+\s",row)
                                    and re.search(r"NoNewPrivs:\s+1\s+Seccomp:\s+2",row),row)
                    print("Verified",self.tag,expected,flush=True)
                    return
            time.sleep(.15)
        raise RuntimeError("Unexpected processes in "+self.tag)

    def shutdown(self,menu=False,volume=True):
        if menu:
            self.key("8")
            self.key("p")
        else:
            self.send("system_powerdown")
        require(self.proc.wait(timeout=12)==0 and "POWER OFF" in self.log(),"Guest failed to stop")
        if volume and (self.root/"system.raw").exists():
            require("SYSTEM read-only" in self.log(),"Disk did not become read-only")
        self.stop()

    def stop(self):
        if self.sock:
            self.sock.close()
            self.sock=None
        if hasattr(self,"proc") and self.proc.poll() is None:
            self.proc.terminate()
            self.proc.wait(timeout=10)


def file(disk,name):
    return sp.check_output(["debugfs","-R","cat /"+name,disk],stderr=sp.DEVNULL)


def suite(g,online):
    normal=["init","seatd","labwc","bwrap","PacificNative"]
    disk=g.root/"system.raw"
    release=json.loads((g.root/"inventory.json").read_text())["kernels"]["linux"]
    shoal=release in ("7.3.11-nautica-shoal","7.3.11-nautica-shoal-usb")
    g.start("normal","normal",negative=True)
    g.processes(normal)
    require(("NAUTICA "+release) in g.log(),"Wrong main kernel")
    if shoal:require("CONSOLE NETWORK isolated" in g.log(),"Unexpected console network")
    require("SYSTEM verified PATH primary" in g.log(),"No primary boot")
    pid=re.search(r"TASK (\d+) Name:\s+labwc",g.log())[1]
    g.key("meta_l-spc",.5)
    g.text("calculator")
    g.key("ret",.6)
    g.shot("calculator")
    g.vt(1)
    g.login(1)
    g.wait("Name:\\s+nautica-console")
    g.shot("menu")
    for number in [2,3,4,5,6,7,8,9,0,1]: g.vt(number)
    g.key("7",.4)
    if shoal:
        g.wait(r"Name:\s+shoal")
        g.text("let color = teal")
        g.key("ret")
        g.text("echo $color > sample")
        g.key("ret",.8)
        g.shot("shoal")
    g.text("kill -9 "+pid)
    g.key("ret",.4)
    g.wait("SESSION EXIT 10 9")
    g.key("ctrl-d",.4)
    g.shot("survived")
    g.vt(0)
    offset=len(g.log())
    g.text(g.code)
    g.key("ret")
    g.wait("SIGNED IN 10",offset)
    time.sleep(.4)
    g.shot("fallback-menu")
    g.shutdown(menu=True)

    if shoal:
        require(file(disk,"Work/sample")==b"teal\n","Shoal variable, redirection or storage failed")
        if online:
            g.start("normal","connected",net=True)
            require("CONSOLE NETWORK enabled" in g.log(),"Network missing")
            g.processes(normal)
            g.vt(1)
            g.login(1)
            g.wait(r"Name:\s+nautica-console")
            g.key("7",.5)
            g.wait(r"Name:\s+shoal")
            g.text("curl -fs --max-time 12 https://example.org/ > page")
            g.key("ret",4)
            g.shot("network")
            g.key("ctrl-d")
            g.shutdown()
            require(b"Example Domain" in file(disk,"Work/page"),"HTTPS request failed")

    # Damage only the private copy after QEMU has released it.
    config=file(disk,"rc.xml")
    require(config.startswith(b"<?xml"),"Wrong test disk")
    (g.root/"bad").write_bytes(b"broken configuration\n")
    sp.run(["debugfs","-w","-f","-",disk],cwd=g.root,text=True,
           input="rm /rc.xml\nwrite bad /rc.xml\nset_inode_field /rc.xml uid 0\n",check=True)
    require(file(disk,"rc.xml")==b"broken configuration\n","Failed to create test case")
    g.start("backup","backup",plain=True)
    g.processes(normal)
    require("SYSTEM unavailable PATH backup" in g.log(),"Backup depends on primary")
    g.shutdown()
    require(file(disk,"rc.xml")==b"broken configuration\n","Backup wrote system files")

    g.start("repair","repair",net=online)
    require("ADMIN uid=0" in g.log() and "RESTORED rc.xml" in g.log(),"Repair skipped")
    g.processes(["init","seatd","labwc","foot","nautica-console"])
    g.key("1")
    g.shot("status")
    g.key("d")
    g.key("h")
    g.shot("log")
    g.key("q")
    g.key("7")
    g.text("printf dolphin | wl-copy")
    g.key("ret",.5)
    g.key("ctrl-d",.4)
    g.key("2")
    g.key("n")
    g.text("work.txt")
    g.key("ret",.7)
    g.text("nautica ")
    # The focus is in Nano. Neither Delete nor shifted digits may reach the buffer.
    g.vt(3)
    g.vt(0)
    time.sleep(.45)
    g.key("ctrl-shift-v",.4)
    g.key("ctrl-s",.4)
    g.shot("paste")
    g.key("ctrl-x",.35)
    g.key("c",.5)
    g.shot("backup")
    g.key("q")
    g.key("6",1.8)
    g.wait("Name:\\s+Tern")
    g.shot("browser")
    if online:
        g.key("meta_l-l")
        g.text("example.org")
        g.key("ret",4)
        g.shot("https")
    g.shutdown()
    require(file(disk,"rc.xml")==config and file(disk,"rc.xml.previous")==b"broken configuration\n","Repair mismatch")
    for name in ("work.txt","work.txt.bak"):
        require(file(disk,"Work/"+name)==b"nautica dolphin\n","Paste or persistence failed for "+name)

    g.start("normal","restored")
    require("SYSTEM verified PATH primary" in g.log(),"Repaired boot failed")
    g.processes(normal)
    g.shutdown()
    g.start("console","offline",plain=True)
    g.processes(["init","nautica-console"])
    g.key("2")
    g.shot("files")
    if shoal:
        for _ in range(2 if online else 1):g.key("j")
    g.key("ret",.5)
    g.shot("reopened")
    g.key("ctrl-x")
    g.key("q")
    g.key("5")
    g.text("explain a linux kernel in one short sentence")
    g.key("ret")
    g.wait(r"Name:\s+llama-server")
    time.sleep(6)
    g.processes(["init","nautica-console"])
    g.shot("answer")
    g.shutdown()
    if online:
        g.start("console","network",net=True)
        g.key("6")
        g.text("example.org")
        g.key("ret",4)
        g.shot("reader")
        g.key("spc")
        g.key("3")
        g.key("t",3)
        g.shot("test")
        g.shutdown()


    for name in ("system.raw","linux","initrd"):
        (g.root/name).unlink()
    g.start("console","diskless",plain=True)
    g.processes(["init","nautica-console"])
    require("SYSTEM unavailable PATH console" in g.log(),"Console required primary disk")
    g.key("2")
    g.shot("files")
    g.key("q")
    g.shutdown(menu=True)


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory",type=Path)
    parser.add_argument("proof",type=Path)
    parser.add_argument("--online",action="store_true")
    parser.add_argument("--runtime",type=Path,default=Path.home()/"Downloads/Pacific Arch Desktop VM/runtime")
    args=parser.parse_args()
    args.proof.mkdir(mode=0o700)
    with tempfile.TemporaryDirectory() as tmp:
        folder=Path(tmp)
        for name in ("inventory.json","system.raw","guest-code","linux","linux-lts","initrd","recovery-initrd","rescue.raw","rescue.sha256"):
            source=args.directory/name
            require(source.is_file() and not source.is_symlink(),"Missing "+name)
            shutil.copyfile(source,folder/name)
        guest=Guest(folder,args.runtime.resolve(),args.proof.resolve())
        try:
            suite(guest,args.online)
        finally:
            guest.stop()
    print("Boot suite passed. Inspect the screenshots for visual content.")
