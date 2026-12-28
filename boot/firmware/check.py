"""Exercise the actual pflash pair and both RAM sessions in disposable Q35 machines."""
import argparse
from contextlib import contextmanager
import json
from pathlib import Path
import shutil
import socket
import subprocess as sp
import sys
import tempfile
import time

from PIL import Image

sys.path.insert(0,str(Path(__file__).resolve().parent))
import firmware as fw

RED=(243,47,73)
BLUE=(38,143,246)

def expect(ok,label):
    if not ok:
        raise RuntimeError(label)

def until(test,label,timeout=12):
    limit=time.monotonic()+timeout
    while time.monotonic()<limit:
        if test(): return
        time.sleep(.1)
    raise TimeoutError(label)

@contextmanager
def guest(setup=True,disks=fw.DRIVES):
    for name in ("qmp","monitor","serial"):
        (work/name).unlink(missing_ok=True)
    proc=fw.start(folder,work,args.runtime,setup=setup,headless=True,drives=disks)
    client=socket.socket(socket.AF_UNIX)
    try:
        until(lambda:(work/"qmp").exists(),"QEMU startup")
        client.settimeout(8)
        client.connect(str(work/"qmp"))
        with client.makefile() as stream:
            def call(command,**fields):
                client.sendall((json.dumps({"execute":command,"arguments":fields})+"\n").encode())
                while True:
                    response=json.loads(stream.readline())
                    if "error" in response: raise RuntimeError(response["error"])
                    if "return" in response: return response["return"]
            call("qmp_capabilities")
            yield call,proc
    finally:
        client.close()
        if proc.poll() is None:
            proc.terminate()
            proc.wait(timeout=10)

def keys(*names):
    for key in names:
        q("send-key",keys=[{"type":"qcode","data":key}],**{"hold-time":45})
        time.sleep(.21)

def click(x,y):
    q("input-send-event",events=[{"type":"abs","data":{"axis":a,"value":v}}
        for a,v in (("x",round(x*32767/1279)),("y",round(y*32767/799)))])
    time.sleep(.15)
    for down in (True,False):
        q("input-send-event",events=[{"type":"btn","data":{"button":"left","down":down}}])
        time.sleep(.18)

def shot(name=None):
    q("screendump",filename="frame.ppm")
    with Image.open(work/"frame.ppm") as img:
        frame=img.convert("RGB")
    if name: frame.save(args.proof/(name+".png"))
    return frame

def tab(index,color=RED):
    screen=shot()
    return screen.size==(1280,800) and screen.getpixel((52+164*index,146))==color

def splash():
    frame=shot()
    return frame.size==(1280,800) and frame.getpixel((601,304)) in (RED,BLUE)

def serial():
    return (work/"serial").read_text(errors="ignore")

def sign_in(release,name):
    until(lambda:"LOGIN 10" in serial(),"Login "+release,90)
    log=serial()
    expect("NAUTICA "+release in log and "RAM session. No system disk mounted." in log,release)
    expect(all("STAGE "+str(i)+" " in log for i in range(1,7)),"Missing startup stage")
    shot(name)
    q("system_powerdown")
    expect(proc.wait(15)==0 and "POWER OFF" in serial(),"Shutdown")
    print("Sign-in and clean shutdown",release,flush=True)

p=argparse.ArgumentParser(description=__doc__)
p.add_argument("folder",type=Path)
p.add_argument("proof",type=Path)
p.add_argument("--runtime",type=Path,default=fw.RUNTIME)
p.add_argument("--lab",type=Path)
args=p.parse_args()
folder=args.folder.resolve()
args.proof.mkdir(mode=0o700)
args.runtime=args.runtime.resolve()
fw.verify(folder)
template=(folder/fw.VARS).read_bytes()
code=(folder/fw.CODE).read_bytes()
expect(len(code)==3653632 and len(template)==540672 and template+code==(folder/"Nautica.rom").read_bytes(),"4 MiB layout")
expect(fw.hardware(template)==fw.hardware(b"invalid")== (4,4096),"Fresh defaults")

with tempfile.TemporaryDirectory() as temp:
    work=Path(temp)
    nvram=work/"nvram.fd"
    with guest() as (q,proc):
        until(lambda:tab(0),"Setup")
        shot("Overview")
        keys("f1","esc","right")
        expect(tab(1),"Boot")
        shot("Boot")
        click(431,120)
        expect(tab(2),"Click on Security")
        shot("Security")
        keys("right","ret","down","ret")
        expect(tab(3),"Tools")
        shot("Diagnostics")
        keys("right","right","down","down","down","down","ret")
        expect(tab(5),"Tuning")
        shot("Tuning")
        keys("right","minus","down","ret","down","ret")
        expect(tab(0,BLUE),"Quick settings")
        keys("left","left","ret")
        expect(tab(4,BLUE),"Profiles")
        shot("Profiles")
        keys("f9","ret")
        expect(tab(4),"Defaults")
        keys("down","ret")
        expect(tab(4,BLUE),"Reload saved slot")
        keys("f10")
        shot("Save")
        keys("esc","f10","ret")
        sign_in("6.18.71-2-lts","LTS")
    saved=nvram.read_bytes()
    expect(fw.hardware(saved)==(8,8192),"Saved performance preset")
    corrupt=bytearray(saved)
    pos=corrupt.index("NauticaSetup\0".encode("utf-16-le"))+26
    corrupt[pos+8]=255
    expect(fw.hardware(corrupt)==(4,4096),"Reject out-of-range CPU index")
    with guest(False) as (q,proc):
        until(splash,"POST")
        shot("Startup")
        keys("delete")
        until(lambda:tab(0,BLUE),"Delete and persistent accent")
        expect(len(q("query-cpus-fast"))==8 and q("query-memory-size-summary")["base-memory"]==8192<<20,"Live VM resources")
        shot("Restored")
        keys("right","down","ret")
        sign_in("7.3.11-nautica-hw","Main")
    with guest(False) as (q,proc):
        until(splash,"Cold boot")
        keys("f2")
        until(lambda:tab(0,BLUE),"F2")
        keys("f9","ret","esc","esc","f7","ret")
        until(lambda:"Boot Maintenance Manager" in serial(),"Advanced mode")
        keys("down","ret")
        until(lambda:"Secure Boot Configuration" in serial(),"Secure Boot page")
        shot("Advanced")
    expect(fw.hardware(nvram.read_bytes())==(8,8192),"Discard pending changes")
    with guest(False) as (q,proc):
        sign_in("6.18.71-2-lts","Default")
    nvram.unlink()
    with guest(disks=()) as (q,proc):
        until(lambda:tab(0),"Diskless setup")
        keys("right","right","right","up","ret","ret")
        expect(proc.wait(10)==0,"Firmware shutdown")
    if args.lab:
        lab=args.lab.resolve()
        shutil.copyfile(folder/fw.CODE,work/"code.fd")
        shutil.copyfile(lab/"template.fd",work/"vars.fd")
        result=sp.run([lab/"boot"],cwd=work,timeout=32)
        report=(work/"report").read_text()
        expect(result.returncode==67 and all(s in report.splitlines() for s in
               ("vendor=Nautica","graphics=1","nvram=1","setup=1","secure=0","PROBE-COMPLETE")),"Firmware Lab")
        print(report,flush=True)
fw.verify(folder)
print("Firmware checks passed")
