"""Exercise the packaged apps, including an abrupt exit with a second app still in use."""
from pathlib import Path
import plistlib
import signal
import subprocess
import sys
import time
import zipfile

root=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(root))
from pacificpilot.sandbox import Sandbox

apps,fixtures=map(lambda p:Path(p).resolve(),sys.argv[1:3])


def run(desk):
    children=[]
    def launch(name,path):
        bundle=apps/(name+".app")/"Contents"
        program=bundle/"MacOS"/name
        record=plistlib.loads((bundle/"Info.plist").read_bytes())
        meta=plistlib.loads(subprocess.check_output([program,"--pacific-app-info"],env=desk.env,timeout=8))
        assert meta.items()<=record.items() and meta["CFBundleName"]==name
        p=subprocess.Popen([program,path],env=desk.env,stdout=desk.log,stderr=desk.log)
        children.append(p)
        return p

    def until(read,ok):
        deadline=time.monotonic()+9
        while True:
            value=read()
            if ok(value):return value
            assert time.monotonic()<deadline,(value,desk.logs(8))
            time.sleep(.08)

    def widget(name,role="button"):
        return until(lambda:desk("tree")["widgets"],
                     lambda rows:any(w.get("name")==name and w["role"]==role and not w.get("disabled") for w in rows))

    def press(name):
        row,=[w for w in widget(name) if w.get("name")==name and w["role"]=="button"]
        desk("press",id=row["id"])

    def windows(count):
        return until(lambda:desk("windows")["windows"],lambda rows:len(rows)==count)

    path=desk.home/"Field Notes.zip"
    with zipfile.ZipFile(path,"w") as z:
        z.writestr("Spring.txt","One")
        z.writestr("Winter.txt","Two")
    try:
        roller=launch("Roller",path)
        windows(1)
        widget("Test")
        desk("key",keys="super+t")
        widget("Test")
        widget("Find a file or folder","text")
        press("Select Winter.txt")
        widget("Extract Selected…")
        def filtered():
            rows=widget("Select Spring.txt")
            assert all("Winter.txt" not in w.get("name","") for w in rows)
            widget("Clear 1 selected")
        row,=[w for w in widget("Find a file or folder","text") if w.get("name")=="Find a file or folder"]
        x,y,w,h=row["box"]
        desk("click",x=x+w//2,y=y+h//2)
        desk("type",text="spring")
        filtered()
        installer=launch("Pacific Installer",fixtures/"sample.deb")
        windows(2)
        widget("Create .ppm…")
        widget("Choose Local Source…")
        installer.kill()
        assert installer.wait(5)==-signal.SIGKILL
        assert windows(1)[0]["title"]=="Roller" and roller.poll() is None
        filtered()
        desk("key",keys="super+a")
        desk("key",keys="BackSpace")
        press("Deselect Winter.txt")
        widget("Extract All…")
        press("Test")
        widget("Test")
        again=launch("Pacific Installer",fixtures/"swift.ppm")
        windows(2)
        widget("Install…")
        desk("key",keys="super+n")
        windows(3)
        widget("Open Package…")
        desk("key",keys="super+w")
        windows(2)
        widget("Install…")
        desk("key",keys="super+q")
        assert again.wait(6)==0
        windows(1)
        desk("key",keys="super+w")
        windows(0)
        assert roller.wait(6)==0
        assert "Traceback" not in desk.logs()
        print("Command, accessible name, filter continuity, process failure, relaunch and independent windows passed.")
    finally:
        for p in children:
            if p.poll() is None:p.terminate()
            p.wait(6)


for dark in (True,False):
    with Sandbox(root,width=1260,height=835,software=True,dark=dark) as desk:
        run(desk)
