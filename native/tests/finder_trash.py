"""python3 -IB native/tests/finder_trash.py Desktop native evidence [write|read]"""
from pathlib import Path
import sys,time
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]).resolve()
out.mkdir(exist_ok=True,parents=True)
mode=sys.argv[4] if len(sys.argv)>4 else "write"

def key(keys):
    desk("key",keys=keys)
    time.sleep(.22)

def shot(name):
    desk("wait",seconds=3,quiet=.4)
    desk("look",cursor=False,path=str(out/(name+".png")))

def verify(destination,other):
    for _ in range(45):
        if all((destination/name).is_file() and (destination/name).read_bytes()==data and
               not (other/name).exists() for name,data in rows.items()):return
        time.sleep(.1)
    shot("failure")
    raise AssertionError((destination.name,len(list(destination.glob("*.csv"))),len(list(other.glob("*.csv")))))

settings={"otherFiles":mode,"reduceMotion":1,"aiNoWeekly":1,"logoStill":1,"titleBarTheme":"Minimal"}
with NativeSandbox(sys.argv[2],width=1100,height=760,dark=True,settings=settings,samples=False) as desk:
    source=desk.home/"Downloads/Tide logs"
    source.mkdir(parents=True)
    trash=desk.home/".local/share/pacific-native/Trash"
    rows={f"Station {i:02}.csv":f"day,tide\n{i},high\n".encode() for i in range(1,16)}
    for name,data in rows.items():(source/name).write_bytes(data)
    time.sleep(2)
    desk.app("finder")
    key("super+shift+g")
    key("ctrl+a")
    desk("type",text="~/Downloads/Tide logs")
    key("Return")
    time.sleep(.7)
    key("super+2")
    desk("click",x=374,y=181)
    time.sleep(.35)
    for _ in range(14):desk("key",keys="shift+Down")
    shot("all")
    desk("click",x=401,y=185,button="right")
    shot("menu")
    desk("click",x=477,y=235)
    if mode=="read":
        key("Escape")
        key("super+BackSpace")
    time.sleep(.7)
    if mode=="write":
        verify(trash,source)
        shot("trashed")
        key("super+z")
        verify(source,trash)
        key("super+shift+z")
        verify(trash,source)
        desk("click",x=164,y=625)
        time.sleep(.65)
        key("super+2")
        desk("click",x=374,y=181)
        for _ in range(14):desk("key",keys="shift+Down")
        desk("click",x=401,y=185,button="right")
        shot("put-back")
        desk("click",x=460,y=201)
    verify(source,trash)
    shot("restored")
    print("15 intact CSV files verified in",mode,"mode")
