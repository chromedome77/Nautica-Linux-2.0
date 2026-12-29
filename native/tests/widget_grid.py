"""python3 -IB native/tests/widget_grid.py Desktop Native/native /private/evidence"""
import json,plistlib,sys,time
from pathlib import Path

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)

def check(desk,scale):
    data=desk.home/".local/share/pacific-native"
    def key(keys):desk("key",keys=keys)
    def click(x,y):desk("click",x=x,y=y)
    def shot(name):
        desk("wait")
        desk("look",path=str(out/f"{scale}-{name}.png"),cursor=False)
    def node(label):
        deadline=time.monotonic()+4
        while True:
            nodes=json.loads((data/".test-controls").read_bytes())["nodes"]
            for n in nodes:
                if n["label"]==label:return n["bounds"]
            assert time.monotonic()<deadline,(label,[n["label"] for n in nodes])
            time.sleep(.05)
    def center(label):
        b=node(label)
        return b["x"]+b["w"]//2,b["y"]+b["h"]//2
    def values(domain):
        path=data/f"Preferences/org.pacific.{domain}.plist"
        return plistlib.loads(path.read_bytes())["values"] if path.exists() else {}
    def expect(expected):
        deadline=time.monotonic()+4
        time.sleep(.32)
        while True:
            saved=values("desktop").get("desktopWidgets","")
            if saved==expected:return
            assert time.monotonic()<deadline,(saved,expected)
            time.sleep(.05)
    def drag(what,x,y,drop=True):
        desk("drag",x=what[0],y=what[1],to_x=x,to_y=y,drop=drop,seconds=.28)

    desk.app("widgets")
    display=node("Preview Display")
    assert center("Preview Weather")[0]<display["x"]
    desk("move",x=100,y=85)
    shot("gallery")
    if scale==2:
        key("super+f");desk("type",text="wifi");key("Return")
        node("All Widgets")
        shot("inspector")
        key("Escape");key("Escape")
        node("Preview Weather")
        key("End")
        node("Add VPN")
        shot("scrolled")
        key("Home")
        node("Add Weather")
        key("super+f");desk("type",text="Clock");shot("filter")
        drag((233,180),300,250)
        expect("Clock,151,177")
        shot("desktop")
    else:
        # A gesture on the miniature slider must never set a preference.
        start=display["x"]+display["w"]*2//5,display["y"]+display["h"]*29//100
        before=values("display")
        try:
            drag(start,398,160,False)
            shot("lift")
            expect("")
            key("Escape")
        finally:desk("release")
        node("Preview Display");expect("")
        assert values("display")==before
        drag(start,500,12)
        node("Preview Display");expect("")
        drag(start,342,180)
        left=342-((start[0]-display["x"])*299+display["w"]//2)//display["w"]
        top=180-((start[1]-display["y"])*214+display["h"]//2)//display["h"]
        first=f"Display,{left},{top}"
        expect(first)
        assert values("display")==before
        click(620,760)
        node("Remove Display")
        clock=center("Preview Clock")
        drag(clock,315,222)
        node("Preview Clock");expect(first)
        drag(clock,left+465,top+85)
        pair=first+f"|Clock,{left+311},{top}"
        expect(pair)
        shot("aligned")
        drag((left+40,top+15),180,430)
        moved=f"Clock,{left+311},{top}|Display,140,415"
        expect(moved)
        click(620,760)
        click(*center("Remove Display"))
        expect(pair.split("|")[1])
        click(*center("Add Display"))
        expect(pair.split("|")[1]+"|Display,83,46")
        click(732,760)
        desk.app("widgets")
        node("Preview Weather")
        desk("scroll",x=800,y=535,clicks=12)
        drag(center("Preview VPN"),875,475)
        expect(pair.split("|")[1]+"|Display,83,46|VPN,726,398")
        key("Escape");node("Remove VPN")
        click(*center("Preview VPN"))
        node("All Widgets")
        click(*center("All Widgets"))
        node("Remove VPN")
        shot("scrolled")
    logs=desk.logs()
    assert "Traceback" not in logs and "Pacific-Native is running." in logs,logs
    print(scale,"Widget grid, input and saved placement passed.",flush=True)

for scale,w,h in ((1,1280,800),(2,720,520)):
    with NativeSandbox(Path(sys.argv[2]),width=w*scale,height=h*scale,scale=scale,dark=scale==2,
                       settings={"desktop_icons":0,"reduceMotion":1,"logoStill":1,"aiNoWeekly":1},
                       extra={"PACIFIC_TEST_CONTROLS":"1"}) as desk:
        check(desk,scale)
