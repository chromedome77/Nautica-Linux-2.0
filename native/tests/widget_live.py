"""python3 -IB native/tests/widget_live.py Desktop Native/native /private/evidence"""
from pathlib import Path
import sys,plistlib,time

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)
layout="Calendar,90,52|Reminders,408,52|System Monitor,726,52|Storage,1044,52|Notes,90,317|Now Playing,408,317|Sound,726,317|Wi-Fi,1044,317|Bluetooth,90,530|VPN,408,530|Focus,726,530|Clock,1044,530"

with NativeSandbox(Path(sys.argv[2]),width=1400,height=814,dark=True,settings={"desktopWidgets":layout,
                  "desktop_icons":0,"reduceMotion":1,"logoStill":1,"aiNoWeekly":1}) as desk:
    data=desk.home/".local/share/pacific-native/Preferences"
    def key(keys):desk("key",keys=keys)
    def click(x,y):desk("click",x=x,y=y)
    def shot(name):
        desk("move",x=670,y=736)
        desk("wait")
        desk("look",path=str(out/f"{name}.png"),cursor=False)
    def tasks():
        path=data/"org.pacific.reminders.plist"
        return plistlib.loads(path.read_bytes())["values"]["items"] if path.exists() else []
    def expect(n,text="",done=False):
        deadline=time.monotonic()+3
        while True:
            saved=tasks()
            if len(saved)==n and (not n or saved[0][1:]==[text,done]):return
            assert time.monotonic()<deadline,saved
            time.sleep(.06)
    def enter(text):
        desk("type",text=text)
        key("Return")
    shot("empty")
    click(364,279)
    enter("28:66 Invalid")
    shot("invalid")
    key("Escape")
    expect(0)
    click(474,225)
    enter("Studio visit")
    expect(1,"Studio visit")
    click(508,106)
    enter("14:30 Studio visit")
    expect(1,"14:30 Studio visit")
    click(430,106)
    expect(1,"14:30 Studio visit",True)
    click(430,106)
    expect(1,"14:30 Studio visit")
    click(366,102)
    click(120,163)
    enter("Walk the coastal trail")
    expect(2,"14:30 Studio visit")
    click(129,101)
    shot("live")
    click(152,490)
    desk("type",text="Lists for the weekend")
    key("super+h")
    shot("note")
    assert "Lists for the weekend" in str(plistlib.loads(next(data.glob("*stickies.plist")).read_bytes()))
    def saved(domain):
        time.sleep(.55)
        return plistlib.loads((data/("org.pacific."+domain+".plist")).read_bytes())["values"]
    click(876,650)
    timed=saved("notifications")
    assert timed["do_not_disturb"] and 1700<int(timed["focusUntil"])-time.time()<=1800,timed
    click(782,650)
    assert not saved("notifications")["do_not_disturb"]
    def hover(x,y):
        desk("move",x=x,y=y)
        desk("wait")
    hover(1140,549)
    click(1234,549)
    assert "Clock,1044,530,S" in saved("desktop")["desktopWidgets"]
    hover(1110,546)
    desk("drag",x=1090,y=544,to_x=1090,to_y=590)
    assert "Clock,1044,576,S" in saved("desktop")["desktopWidgets"]
    shot("resized")
    key("Escape")
    desk("click",x=740,y=95)
    desk("wait")
    click(778,262)
    shot("activity")
    assert "Traceback" not in desk.logs() and "Pacific-Native is running." in desk.logs(),desk.logs()
    print("Calendar dates, validation, reminders, edit, complete, reopen and storage passed.")
