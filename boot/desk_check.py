"""Exercise the desktop, hotplug, standalone recovery and optional installer / download paths in KVM."""
import argparse
from pathlib import Path
import os
import shutil
import socket
import subprocess as sp
import sys
import tempfile
import time

sys.path.insert(0,str(Path(__file__).resolve().parent))
from check import Guest,file,require
from run import export,finish_usb,SETUP_SHA

def firmware(g,stick):
    rt=g.runtime
    fw=rt/"firmware"
    shutil.copyfile(fw/"OVMF_VARS.4m.fd",g.root/"vars.fd")
    cmd=[rt/"bin/ld-linux-x86-64.so.2","--inhibit-cache","--library-path",rt/"lib",
         rt/"bin/qemu-system-x86_64","-no-user-config","-L",fw,"-machine","q35,vmport=off",
         "-accel","kvm","-cpu","host","-m","1024","-smbios","type=1,product=Nautica Boot Test",
         "-nic","none","-display","none","-monitor","unix:monitor,server=on,wait=off","-serial","stdio","-no-reboot",
         "-drive","if=pflash,format=raw,readonly=on,file="+str(fw/"OVMF_CODE.4m.fd").replace(",",",,"),
         "-drive","if=pflash,format=raw,file=vars.fd","-device","qemu-xhci",
         "-drive","if=none,id=stick,format=raw,readonly=on,file="+stick.name,
         "-device","usb-storage,drive=stick,bootindex=1"]
    g.tag="independent"
    g.serial=g.proof/"independent.log"
    (g.root/"monitor").unlink(missing_ok=True)
    with g.serial.open("xb") as log:
        g.proc=sp.Popen(cmd,cwd=g.root,env={"QEMU_MODULE_DIR":str(rt/"modules")},stdout=log,stderr=sp.STDOUT)
    g.wait("LOGIN 10",timeout=35)
    g.sock=socket.socket(socket.AF_UNIX)
    g.sock.settimeout(5)
    g.sock.connect(str(g.root/"monitor"))
    g.prompt()
    g.login(10)
    time.sleep(.8)
    desktop(g.shot("standalone"))
    require("SYSTEM unavailable PATH console" in g.log(),"Required an installed OS")
    g.shutdown(menu=True,volume=False)
    print("Verified UEFI boot from the USB copy alone")

def desktop(frame,x=303,y=166):
    require(frame.size==(1280,800) and frame.getpixel((x+108,y+19))==(255,250,233),"Desk missing or unexpected window location")

def pointer(g):
    def drag(dx,dy,mx,my):
        for event in [f"mouse_move {dx} {dy}","mouse_button 1",f"mouse_move {mx} {my}","mouse_button 0"]:
            g.send(event)
            time.sleep(.22)
    desktop(g.shot("welcome"))
    drag(-230,-218,120,60)
    desktop(g.shot("moved"),423,226)
    drag(311,380,83,30)
    require(g.shot("resized").getpixel((1140,653))==(255,250,233),"Grip did not resize window")

def compact(g):
    disk=g.root/"system.raw"
    config=file(disk,"rc.xml")
    require(config.startswith(b"<?xml"),"Invalid fixture")
    (g.root/"bad").write_bytes(b"broken\n")
    sp.run(["debugfs","-w","-f","-",disk],cwd=g.root,text=True,check=True,
           input="rm /rc.xml\nwrite bad /rc.xml\nset_inode_field /rc.xml uid 0\n")
    output=[]
    g.options=dict(usb=True,memory=768,media=True,output=output)
    g.start("desk","compact")
    g.processes(["init","nautica-console"])
    for kind,device,ident in [("mouse","mouse","pointer"),("keyboard","kbd","keys")]:
        g.send("device_del "+ident)
        time.sleep(.5)
        offset=len(g.log())
        g.send("device_add usb-"+device+",id=again"+ident+",bus=usb.0")
        g.wait("INPUT 3 "+kind,offset)
    pointer(g)
    g.key("2")
    g.key("f")
    g.text("tools")
    g.key("ret")
    g.key("ret")
    g.key("n")
    g.text("readme.txt")
    g.key("ret",.4)
    g.text("boot")
    g.key("ctrl-s")
    g.key("ctrl-s")
    g.text(" notes")
    g.key("ctrl-s")
    g.shot("nano")
    g.key("ctrl-x")
    g.key("c")
    g.key("y")
    g.key("b")
    g.key("v")
    g.key("r")
    g.text("saved.txt")
    g.key("ret")
    g.shot("files")
    g.key("q")
    for n,key,result,shot in [("4","r","verified","repair"),("9","u","verified","write"),("9","u","failed","refused")]:
        offset=len(g.log())
        g.key(n)
        g.key("ret")
        g.key(key)
        g.wait("RESCUE JOB "+result,offset,timeout=50)
        time.sleep(.3)
        g.shot(shot)
    g.shutdown(menu=True)
    require(file(disk,"rc.xml")==config and file(disk,"rc.xml.previous")==b"broken\n","Manual repair failed")
    for name in ["tools/readme.txt","tools/readme.txt.bak","saved.txt"]:
        require(file(disk,"Work/"+name)==b"boot notes\n","File mismatch "+name)
    stick=finish_usb(*output)
    require(stick,"Invalid USB copy")
    firmware(g,stick)

def expanded(g,online):
    g.options=dict(memory=4096)
    g.start("desk","expanded",net=online)
    g.processes(["init","nautica-console"])
    pointer(g)
    g.key("2")
    g.key("down")
    g.shot("preview")
    g.key("t")
    g.shot("text")
    g.key("g")
    g.vt(1)
    g.vt(0)
    g.shot("returned")
    if online:
        g.key("6",.5)
        g.wait(r"Name:\s+reader")
        g.text("example.org")
        g.key("ret",4)
        g.shot("reader")
        g.key("spc")
    g.shutdown()

def installer(g):
    output=[]
    g.options=dict(usb=True,memory=768,installer=True,output=output)
    g.start("desk","setup",login_timeout=50)
    g.key("9")
    g.key("ret")
    g.shot("confirm")
    g.key("u")
    g.wait("RESCUE JOB verified",timeout=240)
    time.sleep(.4)
    g.shot("verified")
    g.shutdown()
    require(output[1]==SETUP_SHA and finish_usb(*output),"Installer copy mismatch")

def download(g,url,sha):
    g.options=dict(memory=768)
    g.start("desk","internet",net=True)
    g.key("3")
    g.shot("network")
    g.key("i",.45)
    g.text(url)
    g.key("ret")
    g.text(sha.lower())
    g.key("ret")
    g.text("sample.iso")
    g.key("ret",.6)
    g.shot("transfer")
    deadline=time.monotonic()+180
    while time.monotonic()<deadline and "fetch-image" in g.log().split("BEGIN TASKS")[-1]:
        time.sleep(.6)
    g.processes(["init","nautica-console"])
    g.shot("verified")
    g.key("spc")
    g.key("2")
    g.shot("files")
    g.shutdown()
    def refuse(name,digest):
        try:export(g.root,name,digest)
        except ValueError:return
        raise RuntimeError("Export accepted "+name)
    refuse("../sample.iso",sha)
    refuse("sample.iso","0"*64)
    export(g.root,"sample.iso",sha)
    refuse("sample.iso",sha)

if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("source",type=Path)
    p.add_argument("proof",type=Path)
    p.add_argument("--installer",action="store_true")
    p.add_argument("--download",nargs=2,metavar=("URL","SHA256"))
    p.add_argument("--runtime",type=Path,default=Path.home()/"Downloads/Pacific Arch Desktop VM/runtime")
    args=p.parse_args()
    args.proof.mkdir(mode=0o700)
    with tempfile.TemporaryDirectory(dir=args.proof.resolve()) as temp:
        root=Path(temp)
        for name in ["inventory.json","guest-code","linux-lts","desk-initrd","rescue.raw","rescue.sha256","boot.raw","boot.sha256","system.raw"]:
            src=args.source/name
            require(src.is_file() and not src.is_symlink(),"Missing "+name)
            sp.run(["cp","--reflink=auto","--sparse=always",src,root/name],check=True)
        g=Guest(root,args.runtime.resolve(),args.proof.resolve())
        try:
            compact(g)
            expanded(g,bool(args.download))
            if args.download:download(g,*args.download)
            if args.installer:installer(g)
        finally:g.stop()
    print("Desk checks passed")
