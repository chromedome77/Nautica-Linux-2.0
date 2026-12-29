"""Test a disposable copy of an extracted package with two in-memory outputs.
python3 -IB native/tests/widget_audio.py Desktop /path/to/usr/lib/pacific-native /private/evidence
"""
from pathlib import Path
import ast,shutil,sys,tempfile,time
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]).resolve()
out.mkdir(exist_ok=True,parents=True)
sandbox=tempfile.TemporaryDirectory(dir=out)
src=Path(sys.argv[2])
dest=Path(sandbox.name)/"desktop"
assert (src/"PacificNative").is_file()
shutil.copytree(src,dest,ignore=shutil.ignore_patterns("__pycache__"))
file=dest/"host/system/hardware_service.nsys"
with file.open("a") as f:f.write("""
# Disposable Pilot fixture. The normal controller and transport are intact.
assert os.getenv("PACIFIC_TEST")=="1"
from dataclasses import replace
outputs=[Device("sink","first","Studio Speakers",True,56),Device("sink","second","USB Audio",False,31)]
def devices(pane):
    return outputs if pane=="sound" else []
def apply(device,action):
    global outputs
    if action=="select":
        outputs=[replace(row,active=row==device) for row in outputs]
    elif action=="mute":
        outputs=[replace(row,muted=not row.muted) if row==device else row for row in outputs]
    else:
        outputs=[replace(row,volume=int(action),muted=False) if row==device else row for row in outputs]
    Path(os.environ["HOME"],"test-audio").write_text(str([(row.label,row.volume,row.muted) for row in outputs if row.active]))
""")

with NativeSandbox(dest,width=1180,height=670,dark=False,
                   settings={"desktopWidgets":"Sound,90,52|Wi-Fi,420,52|Bluetooth,750,52|Spotlight,90,234|Focus,420,234|Accessibility Shortcuts,750,234|Storage,90,418|Now Playing,420,418|Clock,750,418","desktop_icons":0,"aiNoWeekly":1,"reduceMotion":1}) as desk:
    def shot(name):
        desk("wait")
        desk("look",path=str(out/(name+".png")),cursor=False)
    def click(x,y):desk("click",x=x,y=y)
    def check(name,mute,level):
        deadline=time.monotonic()+3
        while True:
            p=desk.home/'test-audio'
            data=ast.literal_eval(p.read_text()) if p.exists() and p.stat().st_size else []
            if len(data)==1 and data[0][0]==name and data[0][2]==mute and abs(data[0][1]-level)<=1:return
            assert time.monotonic()<deadline,data
            time.sleep(.06)
    shot("ready")
    desk("drag",x=274,y=109,to_x=201,to_y=109)
    check("Studio Speakers",False,25)
    click(118,108)
    check("Studio Speakers",True,25)
    click(268,148)
    shot("outputs")
    click(179,178)
    check("USB Audio",False,31)
    desk("key",keys="Escape")
    click(1008,291)
    shot("changed")
    click(206,336)
    shot("files")
    assert "Traceback" not in desk.logs()
    print("Slider drag, mute and audio output change reached the expected endpoint and level in isolated test.")
sandbox.cleanup()
