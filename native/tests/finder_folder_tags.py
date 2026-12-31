"""python3 -IB native/tests/finder_folder_tags.py Desktop native evidence [write|read|off]"""
import json,plistlib,sys,time
from pathlib import Path
from PIL import Image
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]).resolve()
out.mkdir(exist_ok=True,parents=True)
mode=sys.argv[4] if len(sys.argv)>4 else "write"
assert mode in ("write","read","off")
scale=2 if mode=="read" else 1
shared="tag:Pacific-Hybrid/Projects/Field Notes"
local="tag:group:Documents/Field Notes"
settings={"otherFiles":mode,"finderView":1,"collapsed":"0,1","reduceMotion":1,"aiNoWeekly":1,"logoStill":1,"titleBarTheme":"Minimal"}
if mode=="off":settings[shared]="Red"

def key(*keys):
    for name in keys:desk("key",keys=name)

def click(x,y,button="left"):desk("click",x=x,y=y,button=button)

def shot(name):
    path=out/(mode+"-"+name+".png")
    desk("look",cursor=False,scale=1,path=str(path))
    return Image.open(path).convert("RGB")

def wait_for(test):
    end=time.monotonic()+5
    while not test():
        if time.monotonic()>=end:
            shot("failure")
            raise AssertionError((test,values(),desk.logs(6)))
        time.sleep(.08)

def overlay(name):
    wait_for(lambda:json.loads((desk.run/"pacific-pilot/navigation").read_bytes())["overlay"]==name)

def values():
    return plistlib.loads(prefs.read_bytes())["values"] if prefs.exists() else {}

def tags(expected):
    wait_for(lambda:{k:v for k,v in values().items() if k.startswith("tag:")}==expected)

def menu(name):
    click(401,184,"right")
    overlay("item")
    image=shot(name)
    # Menu height depends on sharing and mail actions. Find the green swatch.
    ys=[y for y in range(240,650) if sum(abs(a-b) for a,b in zip(image.getpixel((504,y)),(48,209,88)))<12]
    assert len(ys)>=9,(name,ys)
    return ys[len(ys)//2]

def red_folder(image):
    r,g,b=image.getpixel((340,182))
    return r>200 and max(g,b)<160

with NativeSandbox(sys.argv[2],width=1160*scale,height=760*scale,scale=scale,dark=scale==1,settings=settings,samples=False) as desk:
    data=desk.home/".local/share/pacific-native"
    prefs=data/"Preferences/org.pacific.finder.plist"
    folder=desk.home/"Projects/Field Notes"
    folder.mkdir(parents=True)
    (folder.parent/"Field Notes 2").mkdir()
    (folder/"Keep.txt").write_text("Original")
    before=folder.stat()
    (data/"Documents/Field Notes").mkdir(parents=True)
    time.sleep(2)
    desk.app("finder")
    if mode!="off":
        key("super+shift+g","ctrl+a")
        desk("type",text="~/Projects")
        key("Return","super+2","super+r")
        time.sleep(.6)
        click(438,menu("projects"))
        tags({shared:"Red"})
        assert red_folder(shot("red"))
        click(469,menu("customize")+24)
        overlay("tags")
        shot("panel")
        click(518,369)
        tags({shared:"Red|Green"})
        click(518,369)
        tags({shared:"Red"})
        key("Escape","super+i")
        overlay("info")
        click(510,268)
        overlay("tags")
        key("Escape","Escape")
        if mode=="write":
            key("shift+Down")
            click(438,menu("add-both"))
            tags({shared:"Red",shared+" 2":"Red"})
            click(438,menu("remove-both"))
            tags({})
            click(401,184)
            click(438,menu("single"))
            tags({shared:"Red"})
        assert folder.stat().st_ctime_ns==before.st_ctime_ns
        assert list(folder.iterdir())==[folder/"Keep.txt"]
        assert (folder/"Keep.txt").read_text()=="Original"
    # With Favorites and Locations collapsed the Red row is visible at both scales.
    click(199,236)
    image=shot("sidebar")
    assert red_folder(image)==(mode!="off")
    tags({shared:"Red"})
    if mode=="write":
        click(400,184)
        key("F2","ctrl+a")
        desk("type",text="Survey")
        key("Return")
        updated=folder.with_name("Survey")
        wait_for(updated.is_dir)
        tags({"tag:Pacific-Hybrid/Projects/Survey":"Red"})
        click(400,184)
        key("super+BackSpace")
        tags({"tag:group:Trash/Survey":"Red"})
        key("super+z")
        tags({"tag:Pacific-Hybrid/Projects/Survey":"Red"})
        assert (updated/"Keep.txt").read_text()=="Original"
        click(438,menu("remove"))
        tags({})
        key("super+shift+o","super+r")
        time.sleep(.5)
        click(438,menu("native"))
        tags({local:"Red"})
        assert red_folder(shot("native-red"))
    logs=desk.logs()
    assert "Traceback" not in logs and "Pacific-Native is running." in logs,logs
    print("Finder folder tags passed",mode,scale,flush=True)
