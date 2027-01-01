"""python3 -IB native/tests/settings_resets.py /path/to/Desktop [evidence [native]]"""
from pathlib import Path
import plistlib
import subprocess
import sys
import time

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

def check(desk,dark):
    def values(domain="appearance"):
        path=desk.home/f".local/share/pacific-native/Preferences/org.pacific.{domain}.plist"
        return plistlib.loads(path.read_bytes())["values"] if path.exists() else {}
    def wait_for(test,domain="appearance"):
        end=time.monotonic()+4
        while not test(values(domain)):
            assert time.monotonic()<end,values(domain)
            time.sleep(.04)
    def shot(name):
        desk("wait",seconds=2,quiet=.22)
        if len(sys.argv)>2:
            folder=Path(sys.argv[2])
            folder.mkdir(exist_ok=True,parents=True)
            subprocess.run(["grim",folder/(name+("-dark" if dark else "-light")+".png")],env=desk.env,check=True)
        return subprocess.check_output(["grim","-t","ppm","-g","797,479 155x32","-"],env=desk.env)
    def click(x,y):
        desk("click",x=x,y=y)
    click(216,414)
    shot("appearance")
    click(835 if dark else 890,578)
    wait_for(lambda d:d.get("dark")==(not dark))
    click(890 if dark else 835,578)
    wait_for(lambda d:d.get("dark") is dark)
    desk("scroll",x=790,y=615,clicks=27)
    idle=shot("before")
    desk("move",x=938,y=527)
    badge=shot("hover")
    assert badge!=idle
    desk("move",x=1032,y=410)
    assert shot("away")==idle
    frame="frame.GrayAcrylic."
    original=values()
    click(938,527)
    wait_for(lambda d:frame+"color" not in d)
    assert values()=={k:v for k,v in original.items() if k!=frame+"color"}
    desk("move",x=1032,y=410)
    plain=shot("default")
    desk("move",x=938,y=527)
    assert shot("default-hover")!=plain
    click(938,527)
    click(622,527)
    wait_for(lambda d:d.get(frame+"color")=="Gray")
    click(584,527)
    wait_for(lambda d:frame+"color" not in d)
    assert values()[frame+"shade"]=="15" and frame+"color" not in values()
    size=frame+"buttonSize"
    for x,expected in [(625,"10"),(923,"24")]:
        desk("drag",x=790,y=572,to_x=x,to_y=572,seconds=.25)
        wait_for(lambda d:d.get(size)==expected)
        shot("size-"+expected)
    click(938,572)
    wait_for(lambda d:size not in d)
    assert values()[frame+"shade"]=="15" and values()[frame+"controls"]=="Color"
    desk("scroll",x=790,y=615,clicks=10)
    click(938,647)
    wait_for(lambda d:frame+"blur" not in d)
    assert values()[frame+"shade"]=="15" and values()[frame+"transparency"]=="-7"
    click(938,692)
    wait_for(lambda d:d["windowControls"]=="Monochrome")
    desk("scroll",x=790,y=615,clicks=2)
    click(938,689)
    wait_for(lambda d:d["frame.borderless"]=="0")
    click(938,689)
    shot("reset")
    assert values()["frame.borderless"]=="0"
    click(883,689)
    wait_for(lambda d:d["frame.borderless"]=="1")
    click(938,689)
    wait_for(lambda d:d["frame.borderless"]=="0")
    for pane,row,domain,key,expected,neighbor,untouched in [
        ("desktop dock",225,"dock","dock_size",52,"dock_hide",True),
        ("screenshots",189,"desktop","captureFolder","Desktop","captureDelay",10),
        ("notifications",369,"notifications","notification_size","regular","notification_seconds",10),
        ("sound",284,"sound","alertVolume",75,"soundEffects",False)
    ]:
        desk("key",keys="super+f");desk("type",text=pane);desk("key",keys="Return")
        shot(domain)
        assert values(domain)[key]!=expected
        click(938,row)
        wait_for(lambda d:d[key]==expected,domain)
        assert values(domain)[neighbor]==untouched
    desk("key",keys="super+f");desk("type",text="DPI");desk("key",keys="Return")
    desk("wait",seconds=2,quiet=.22)
    desk("scroll",x=800,y=565,clicks=10)
    shot("displays")
    click(898,676)
    click(680,364)
    wait_for(lambda d:d["night"] is True,"display")
    desk("move",x=727,y=415)
    shot("night")
    click(727,415)
    wait_for(lambda d:d["warmth"]==75,"display")
    assert values("display")["night"] is True
    click(727,364)
    wait_for(lambda d:d["night"] is False,"display")
    click(696,477)
    click(216,414)
    click(883,282)
    desk("key",keys="Down");desk("key",keys="Return")
    wait_for(lambda d:d["titleBarTheme"]=="Standard")
    assert values()[frame+"shade"]=="15"
    click(226,398)
    shot("accessibility")
    click(943,201)
    wait_for(lambda d:d["reduceTransparency"] is False)
    assert values()["contrast"] is True
    click(891,518)
    shot("keyboard")
    click(943,201)
    wait_for(lambda d:"keyRate" not in d,"input")
    assert values("input")["keyDelay"]==975
    click(868,291)
    wait_for(lambda d:"keyDelay" not in d,"input")
    logs=desk.logs()
    assert "Pacific-Native is running." in logs and "Traceback" not in logs,logs
    print("Badge, hover exit, Neutral, Gray, mode switching, swatch, slider, controls, switch, Accessibility, Dock, Screenshots, Notifications, Sound, Night Shift and Keyboard passed.",flush=True)

if __name__=="__main__":
    settings={"loginApps":"settings","dock_hide":1,"dock_size":74,"titleBarTheme":"GrayAcrylic","windowControls":"Color",
              "frame.GrayAcrylic.color":"Ocean","frame.GrayAcrylic.controls":"Color","frame.GrayAcrylic.blur":8,
              "frame.GrayAcrylic.shade":15,"frame.GrayAcrylic.transparency":-7,"frame.borderless":1,
              "keyRate":45,"keyDelay":975,"night":0,"warmth":30,"alertVolume":35,"soundEffects":0,"captureFolder":"Pictures","captureDelay":10,
              "notification_size":"large","notification_seconds":10,
              "reduceTransparency":1,"contrast":1,"reduceMotion":1}
    for dark in (True,False):
        with NativeSandbox(Path(sys.argv[3]) if len(sys.argv)>3 else Path(__file__).resolve().parents[1],width=1120,height=800,dark=dark,settings=settings) as desk:
            check(desk,dark)
