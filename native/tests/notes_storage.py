"""python3 -IB native/tests/notes_storage.py Desktop Native/native /private/evidence"""
import json,plistlib,sys,time
from pathlib import Path
from PIL import Image

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)

def check(desk,scale,x):
    data=desk.home/".local/share/pacific-native"
    def key(keys):desk("key",keys=keys)
    def click(x,y):desk("click",x=x,y=y)
    def shot(name):
        desk("move",x=86,y=80)
        desk("wait")
        path=out/f"{scale}-{name}.png"
        desk("look",path=str(path),scale=1,cursor=False)
        return Image.open(path).convert("RGB")
    def node(key):
        deadline=time.monotonic()+5
        while True:
            nodes=json.loads((data/".test-controls").read_bytes())["nodes"]
            for n in nodes:
                if (n["id"]["key"]==key or n["label"]==key) and n["enabled"]:return n["bounds"]
            assert time.monotonic()<deadline,(key,[n["label"] for n in nodes])
            time.sleep(.05)
    def press(key):
        box=node(key)
        click(box["x"]+box["w"]//2,box["y"]+box["h"]//2)
    def saved(count):
        path=data/"Preferences/org.pacific.stickies.plist"
        deadline=time.monotonic()+5
        while True:
            values=plistlib.loads(path.read_bytes())["values"] if path.exists() else {}
            if len(values.get("order",[]))==count and "Weekend plans" in str(values):return
            assert time.monotonic()<deadline,values
            time.sleep(.06)
    paper=shot("paper")
    color=paper.getpixel((x+180,205))
    assert all(max(abs(u-v) for u,v in zip(paper.getpixel((x+a,130+b)),color))<=3 for a,b in [(1,90),(298,90),(159,1),(159,188),(159,156),(160,22)])
    click(x+4,222)
    desk("type",text="Weekend plans")
    key("super+h")
    saved(1)
    shot("written")
    click(x+45,303)
    saved(2)
    key("super+h")
    desk("move",x=x+30,y=148)
    desk("wait")
    click(x+190,148)
    shot("small")
    for relative,mb in (("Projects/Archive/Exports",20),("Projects/Art/Icons",8),("Pictures/Coast",12),(".cache/Work",6)):
        folder=desk.home/relative
        folder.mkdir(parents=True,exist_ok=True)
        (folder/"Sample").write_bytes(b"a"*(mb<<20))
    desk.app("settings")
    key("super+f");desk("type",text="Largest Folders");key("Return")
    node("Scan Folders")
    shot("storage")
    press("usage.scan")
    assert node("~/Projects")["y"]<node("~/Pictures")["y"]<node("~/.cache")["y"]
    shot("ranked")
    press("Show All");node("Show Less")
    press("~/Projects")
    assert node("Archive")["y"]<node("Art")["y"]
    shot("details")
    press("Archive");node("usage.back")
    shot("nested")
    key("Escape");node("Archive")
    press("usage.back");node("Show Less")
    press("Show Less");node("Show All")
    (desk.home/"Pictures/Coast/Larger").write_bytes(b"b"*(21<<20))
    press("Scan Again")
    node("Scan Again")
    assert node("~/Pictures")["y"]<node("~/Projects")["y"]
    shot("refreshed")
    print("Paper, editing, creation, size, folder order, drill-down, Back and rescan passed",scale,flush=True)

for scale,w,h in [(1,1160,840),(2,820,620)]:
    x=w-340
    settings={"desktopWidgets":f"Notes,{x},130","desktop_icons":0,"dock_hide":1,"reduceMotion":1,"logoStill":1,"aiNoWeekly":1}
    with NativeSandbox(Path(sys.argv[2]).resolve(),width=w*scale,height=h*scale,dark=scale==2,scale=scale,
                       settings=settings,extra={"PACIFIC_TEST_CONTROLS":"1"}) as desk:
        try:check(desk,scale,x)
        finally:
            logs=desk.logs()
            assert "Traceback" not in logs and "Pacific-Native is running." in logs,logs
