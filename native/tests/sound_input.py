"""Sound badges follow the default devices. The input meter closes on leaving.
python3 -IB native/tests/sound_input.py Desktop Project /private/evidence
Project has native/ and its build in Packages/native-build. The microphone is simulated."""
from pathlib import Path
import json,shutil,sys,tempfile,time
import numpy as np
from PIL import Image
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]).resolve();out.mkdir(exist_ok=True,parents=True)
src=Path(sys.argv[2]).resolve()
with tempfile.TemporaryDirectory(dir=out) as tmp:
    copy=Path(tmp)
    shutil.copytree(src/"native",copy/"native",ignore=shutil.ignore_patterns("__pycache__"))
    shutil.copytree(src/"assets",copy/"assets")
    shutil.copytree(src/"tools",copy/"tools")
    (copy/"Packages").mkdir()
    (copy/"Packages/native-build").symlink_to((src/"Packages/native-build").resolve())
    with (copy/"native/host/system/hardware_service.nsys").open("a") as f:f.write("""
assert os.getenv("PACIFIC_TEST")=="1"
from dataclasses import replace
rows=[Device("sink","out","Headset",True,70),Device("sink","hdmi","Display Audio",False,60,True),
      Device("source","mic","Headset Microphone",True,55),Device("source","line","Line In",False,40)]
def devices(pane):return rows if pane=="sound" else []
def apply(device,action):
    global rows
    if action=="select":rows=[replace(r,active=r==device) if r.kind==device.kind else r for r in rows]
    elif action=="mute":rows=[replace(r,muted=not r.muted) if r==device else r for r in rows]
""")
    with (copy/"native/host/media/recorder_service.nmedia").open("a") as f:f.write("""
assert os.getenv("PACIFIC_TEST")=="1"
halt,meter=Controller.halt,Controller.meter
def note(c,word):
    with (Path.home()/"meter").open("a") as f:f.write(word+"\\n")
def traced_halt(c):
    if c.state=="meter":note(c,"closed")
    halt(c)
def traced_meter(c):
    if c.state!="meter":note(c,"open")
    meter(c)
Controller.halt,Controller.meter=traced_halt,traced_meter
""")
    with NativeSandbox(copy,width=1280,height=860,settings=dict(reduceMotion=1,aiNoWeekly=1,loginApps="settings",stage=0),
                       extra={"PACIFIC_TEST_CONTROLS":"1","PACIFIC_TEST_ATSPI":"actions"}) as d:
        def badges(active,inactive):
            expected={active+" · Active",inactive+" · Inactive","Headset Microphone · Active","Line In · Inactive"}
            for _ in range(50):
                nodes=json.loads((d.home/".local/share/pacific-native/.test-controls").read_text())["nodes"]
                if {n["label"] for n in nodes if n["id"]["key"].startswith("status.")}==expected:
                    return next(n["bounds"] for n in nodes if n["label"]=="Use "+inactive)
                time.sleep(.05)
            raise AssertionError([n["label"] for n in nodes])
        def trace():
            p=d.home/"meter"
            return p.read_text().split() if p.exists() else []
        def expect(n,word,wait=6):
            until=time.monotonic()+wait
            while len(trace())!=n and time.monotonic()<until:time.sleep(.05)
            assert len(trace())==n and trace()[-1]==word,(n,word,trace())
        def look(name):
            d("look",path=str(out/(name+".png")),scale=1,cursor=False)
            return np.asarray(Image.open(out/(name+".png")).convert("RGB"),dtype=int)
        time.sleep(1)
        assert trace()==[],"the microphone opened before Sound"
        d("key",keys="super+f");d("type",text="microphone input");d("key",keys="Return")
        expect(1,"open")
        one=look("level");frames=[]
        for i in range(6):time.sleep(.13);frames.append(look("level-%d"%i))
        assert any((abs(f-one)>40).any() for f in frames),"the level stands still"
        time.sleep(4)                                   # longer than one lease
        assert trace()==["open"],("the stream was interrupted",trace())
        for active,inactive in [("Headset","Display Audio"),("Display Audio","Headset")]:
            b=badges(active,inactive)
            d("click",x=b["x"]+b["w"]-54,y=b["y"]+b["h"]//2)
        badges("Headset","Display Audio")
        d("key",keys="super+f");d("key",keys="super+a");d("type",text="displays");d("key",keys="Return")
        expect(2,"closed",1.5)
        look("left")
        d("key",keys="super+f");d("key",keys="super+a");d("type",text="microphone input");d("key",keys="Return")
        expect(3,"open")
        d("key",keys="super+space");time.sleep(.5);d("key",keys="Escape");time.sleep(.5)
        assert len(trace())==3,("Spotlight leaves the page in view",trace())
        d("key",keys="super+m");expect(4,"closed",4);look("minimized")
        assert "Traceback" not in d.logs() and "is running" in d.logs()
        print("No question, a moving level, one stream while open, closed on leaving and when minimized.")
