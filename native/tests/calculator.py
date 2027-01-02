"""Use Calculator's keys, history and graph. python3 -IB tests/calculator.py Desktop Native/native evidence"""
import json,plistlib,sys,time
from pathlib import Path
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

native=Path(sys.argv[2]).resolve()
out=Path(sys.argv[3]).resolve();out.mkdir(parents=True,exist_ok=True)

def until(what,check):
    end=time.monotonic()+6
    while time.monotonic()<end:
        if check():return
        time.sleep(.1)
    desk("look",path=str(out/"failure.png"),cursor=False);raise AssertionError((what,saved()))
def saved():
    p=desk.home/".local/share/pacific-native/Preferences/org.pacific.services.plist"
    return json.loads(plistlib.loads(p.read_bytes())["values"].get("calculator","{}")) if p.exists() else {}
def nodes():
    p=desk.home/".local/share/pacific-native/.test-controls"
    return json.loads(p.read_bytes())["nodes"] if p.exists() else []
def press(label):
    until(label,lambda:any(n["label"]==label and n["enabled"] for n in nodes()))
    b=next(n["bounds"] for n in nodes() if n["label"]==label)
    desk("click",x=b["x"]+b["w"]//2,y=b["y"]+b["h"]//2);time.sleep(.3)
def key(k):desk("key",keys=k);time.sleep(.15)
def shot(name):time.sleep(.4);desk("look",path=str(out/(name+".png")),cursor=False)

old=dict(mode=4,spatial=False,radians=False,rows=["y=x"],hidden=[],note="Keep me",sums=True)
for theme,dark,size in (("Original",True,(1280,840)),("GrayAcrylic",False,(1100,720))):
    with NativeSandbox(native,width=size[0],height=size[1],dark=dark,extra={"PACIFIC_TEST_CONTROLS":"1"},
                       settings={"titleBarTheme":theme,"aiNoWeekly":1,"reduceMotion":1,"calculator":json.dumps(old)}) as desk:
        def name(s):return theme+"-"+s
        time.sleep(2);desk.app("calculator");time.sleep(1)
        desk("type",text="12+3*4");key("Return")
        until("first sum",lambda:[h["result"] for h in saved().get("history",[])]==["24"])
        # A Study window saved by an older version opens as Basic. Its formulas and note survive.
        assert (saved()["mode"],saved()["rows"],saved()["note"])==(0,["y=x"],"Keep me"),saved()
        shot(name("basic"))
        press("Show History")
        for s in ("2+2","7/2","1/0"):desk("type",text=s);key("Return")
        until("four sums",lambda:len(saved()["history"])==4)
        shot(name("history"))
        desk("type",text="10+");press("12+3×4 = 24");key("Return")
        until("recall",lambda:saved()["history"][-1]["result"]=="34")
        press("Scientific");shot(name("scientific"))
        press("Hide History");press("Show History")
        press("Clear");time.sleep(.3);shot(name("question"));press("Clear History")
        until("cleared",lambda:saved()["history"]==[])
        press("Graph");time.sleep(.5)
        until("graph",lambda:saved()["mode"]==2)
        key("ctrl+a");key("BackSpace");key("BackSpace");time.sleep(.3);shot(name("empty"))
        press("x^2 + y^2 = 25")
        until("example",lambda:saved()["rows"]==["x^2 + y^2 = 25"])
        key("Return");desk("type",text="y = 2sin(x");shot(name("typing"))
        key("Return");desk("type",text="z = sin(x) cos(y)");shot(name("graph"))
        # The view follows the formula that is typed.
        until("solid",lambda:saved()["spatial"]);press("2D");shot(name("flat"))
        for _ in range(3):press("Remove Formula")
        until("removed",lambda:saved()["rows"]==[""])
        assert "Traceback" not in desk.logs(),desk.logs()
print("Calculator keys, history, older settings, graph and examples passed")
