"""python3 -IB native/tests/settings_logos.py /path/to/Desktop Native/native evidence"""
from pathlib import Path
import json,plistlib
import re
import shutil
import sys
import time
from PIL import Image

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox


def check(desk,dark):
    out=Path(sys.argv[3]).resolve()/("dark" if dark else "light")
    out.mkdir(parents=True,exist_ok=True)
    prefs=desk.home/".local/share/pacific-native/Preferences"
    def values(domain="desktop"):
        path=prefs/f"org.pacific.{domain}.plist"
        return plistlib.loads(path.read_bytes())["values"] if path.exists() else {}
    def expect(key,value,domain="desktop"):
        until=time.monotonic()+4
        while values(domain).get(key)!=value:
            assert time.monotonic()<until,(key,value,values(domain))
            time.sleep(.05)
    def click(x,y):
        desk("click",x=x,y=y)
    def shot(name):
        desk("wait",seconds=2,quiet=.22)
        path=out/(name+".png")
        desk("look",path=str(path),cursor=False)
        with Image.open(path) as image:
            return image.crop((14,4,40,26)).tobytes(), image.crop((398,167,424,191)).tobytes()

    def open_gallery():
        desk("wait",seconds=3,quiet=.4)
        click(94,363) if dark else click(216,423)
        shot("appearance")
        desk("scroll",x=600,y=470,clicks=16)
        desk("wait",seconds=2,quiet=.25)
        nodes=json.loads((prefs.parent/".test-controls").read_bytes())["nodes"]
        b=next(n for n in nodes if n["label"]=="Logo Gallery…")["bounds"]
        click(b["x"]+b["w"]//2,b["y"]+b["h"]//2)

    if dark:
        # Compact title bar, 800 logical points wide at double density.
        open_gallery()
        shot("gallery")
        click(515,308)
        expect("logo","cube")
        click(97,388)
        shot("menu")
        click(350,252)
        click(700,485)
        expect("logo","bolt")
        shot("selected")
        click(752,150)
        expect("logo",None)
        assert values()["logoStill"]
        print("Double density, narrow Acrylic window, both entry points and independent reset passed.")
        return

    open_gallery()
    original=shot("gallery")
    desk("move",x=848,y=296)
    hovering=shot("hover")
    assert original[0]==hovering[0] and original[1]!=hovering[1]
    assert values()["logo"]=="sunset"
    desk("move",x=977,y=470)
    assert shot("away")==original
    marks=set()
    for i,key in enumerate(["aurora","prism","solar",None,"cube","outline","silver","sunset","star","heart","leaf","bolt"]):
        click(474+198*(i%3),292+88*(i//3))
        expect("logo",key)
        marks.add(shot(key or "default")[0])
    assert len(marks)==12,"The real menu bar should show twelve distinct logos"
    click(387,111)
    shot("back")
    click(216,448)
    shot("menu")
    for name in ("menu","gallery"):
        with Image.open(out/(name+".png")) as image:
            strip=image.crop((400,158,944,164))
            assert all(hi-lo<=1 for lo,hi in strip.getextrema()),"Wallpaper visible in the menu bar preview"
    click(402,548)
    expect("hidden",["Bluetooth"],"menubar")
    shot("camera")
    click(900,548)
    expect("hidden",["Bluetooth","Screenshot"],"menubar")
    assert values()["logo"]=="bolt"
    click(488,322)
    shot("from-menu")
    click(943,221)
    expect("logo",None)
    assert values()["logoStill"]
    click(902,637)
    expect("logoStill",False)
    for i,key in enumerate(["aurora","prism","solar"]):
        click(474+198*i,292)
        expect("logo",key)
        first=shot(key+"-start")
        time.sleep(.4)
        last=shot(key+"-moving")
        assert first[0]!=last[0] and first[1]!=last[1],key
        click(902,637)
        expect("logoStill",True)
        assert shot(key+"-paused")==shot(key+"-still")
        click(902,637)
        expect("logoStill",False)
    click(387,111)
    desk("key",keys="super+f")
    desk("type",text="gradient")
    shot("search")
    desk("key",keys="Return")
    click(670,558)
    expect("logo","leaf")
    shot("from-search")
    pictures=prefs.parent/"Pictures"
    icons=Path(sys.argv[2])/"icons"
    if not (icons/"cube-sunset.png").exists():
        icons=Path(sys.argv[2]).parent/"Packages/native-build/icons"
    shutil.copyfile(icons/"cube-sunset.png",pictures/"Logo.png")
    (pictures/"Test.png").write_bytes(b"bad png")
    desk.app("finder")
    time.sleep(1.2)
    click(218,416)  # Pictures in the Finder sidebar
    desk("key",keys="super+r")
    shot("pictures")
    desk("click",x=393,y=228,button="right")
    shot("context")
    click(487,487)
    shot("imported")
    artwork=values()["logo"]
    assert re.fullmatch("icon-[0-9a-f]{16}",artwork)
    assert (prefs.parent/"Library/Application Support/org.pacific.desktop/Logos"/(artwork+".rgba")).stat().st_size==192*192*4
    desk("click",x=489,y=228,button="right")
    click(583,487)
    custom=shot("unreadable")[0]
    assert values()["logo"]==artwork
    click(795,56)
    desk("key",keys="super+w")
    assert shot("custom")[0]==custom
    click(943,221)
    expect("logo",None)
    print("All twelve logos, moving and paused gradients, transient hover, Back, Menu Bar, status visibility, independent resets, search and custom PNGs passed.")


def check_idle(desk):
    out=Path(sys.argv[3]).resolve()/"idle"
    out.mkdir(parents=True,exist_ok=True)
    def logo(name):
        path=out/(name+".png")
        desk("look",path=str(path),cursor=False)
        with Image.open(path) as image:
            return image.crop((14,4,40,26)).tobytes()
    def updates(seconds):
        # A still image can still be expensive. Count surface damage between captures.
        with (desk.folder/"desktop.log").open("rb") as trace:
            trace.seek(0,2)
            time.sleep(seconds)
            return len(re.findall(rb"wl_surface[#@]\d+\.damage",trace.read()))
    rest=logo("default")
    idle=updates(.75)
    assert logo("idle")==rest,"The default logo moved without interaction"
    desk("move",x=27,y=15)
    playing=updates(1.2)
    assert logo("hover")!=rest,"Pointer entry did not start a pulse"
    time.sleep(4.1)
    assert logo("parked")==rest
    parked=updates(.75)
    assert logo("still")==rest,"A stationary pointer restarted the pulse"
    # Allow incidental frames such as the minute changing. Check the trace sees the active pulse too.
    assert max(idle,parked)<4<=playing,(idle,playing,parked)
    desk("move",x=640,y=400)
    desk("wait",seconds=1,quiet=.2)
    desk("move",x=27,y=15)
    time.sleep(1.2)
    assert logo("again")!=rest,"A second pointer entry did not start a pulse"
    print("Default N rests, plays on hover, stops under a parked pointer and plays on re-entry.")

with NativeSandbox(Path(sys.argv[2]).resolve(),width=1280,height=840,extra={"WAYLAND_DEBUG":"server"}) as desk:
    check_idle(desk)

for dark in (False,True):
    settings={"loginApps":"settings","dock_hide":1,"logo":"sunset","logoStill":1,
              "hidden":"Bluetooth,Screenshot","titleBarTheme":"GrayAcrylic" if dark else "Standard"}
    with NativeSandbox(Path(sys.argv[2]).resolve(),width=1600 if dark else 1120,height=1400 if dark else 800,
                       dark=dark,scale=2 if dark else 1,settings=settings,extra={"PACIFIC_TEST_CONTROLS":"1"}) as desk:
        try:
            check(desk,dark)
        except Exception:
            desk("look",path=str(Path(sys.argv[3]).resolve()/"failure.png"))
            raise
        finally:
            logs=desk.logs()
            assert "Pacific-Native is running." in logs and "Traceback" not in logs,logs

for pause in ("reduceMotion","lowPower"):
    settings={"loginApps":"settings","dock_hide":1,"logo":"prism",pause:1,"bar.base":1}
    with NativeSandbox(Path(sys.argv[2]).resolve(),width=1120,height=800,dark=True,settings=settings) as desk:
        desk("key",keys="super+f")
        desk("type",text="gradient")
        desk("key",keys="Return")
        desk("wait",seconds=2,quiet=.3)
        def sample(name):
            path=Path(sys.argv[3]).resolve()/(pause+name+".png")
            desk("look",path=str(path),cursor=False)
            with Image.open(path) as image:
                return (image.crop((14,4,40,26)).tobytes(),image.crop((380,252,962,336)).tobytes())
        desk("move",x=27,y=15)
        before=sample("-start")
        time.sleep(.6)
        assert before==sample("-end"),pause
        desk("move",x=670,y=292)
        time.sleep(.25)
        before=sample("-tile")
        time.sleep(.6)
        assert before==sample("-paused"),pause
        saved=desk.home/".local/share/pacific-native/Preferences/org.pacific.desktop.plist"
        assert plistlib.loads(saved.read_bytes())["values"]["logo"]=="prism"
        logs=desk.logs()
        assert "Pacific-Native is running." in logs and "Traceback" not in logs,logs
        print(pause,"keeps the menu and gallery still with a saved gradient.")
