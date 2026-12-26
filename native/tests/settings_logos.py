"""python3 -IB native/tests/settings_logos.py /path/to/Desktop Native/native evidence"""
from pathlib import Path
import plistlib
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

    if dark:
        # Compact title bar, 800 logical points wide at double density.
        click(94,441)
        shot("appearance")
        click(350,368)
        shot("gallery")
        click(515,228)
        expect("logo","cube")
        click(97,468)
        shot("menu")
        click(350,206)
        click(700,445)
        expect("logo","bolt")
        shot("selected")
        click(752,150)
        expect("logo",None)
        assert values()["logoStill"]
        print("Double density, narrow Acrylic window, both entry points and independent reset passed.")
        return

    click(216,512)
    shot("appearance")
    click(490,440)
    original=shot("gallery")
    desk("move",x=848,y=514)
    hovering=shot("hover")
    assert original[0]==hovering[0] and original[1]!=hovering[1]
    assert values()["logo"]=="sunset"
    desk("move",x=977,y=470)
    assert shot("away")==original
    marks=set()
    for i,key in enumerate([None,"cube","outline","silver","sunset","star","heart","leaf","bolt"]):
        click(474+198*(i%3),302+106*(i//3))
        expect("logo",key)
        marks.add(shot(key or "default")[0])
    assert len(marks)==9,"The real menu bar should show nine distinct logos"
    click(387,111)
    shot("back")
    click(216,540)
    shot("menu")
    click(402,413)
    expect("hidden",["Bluetooth"],"menubar")
    shot("camera")
    click(943,413)
    expect("hidden",["Bluetooth","Screenshot"],"menubar")
    assert values()["logo"]=="bolt"
    click(488,276)
    shot("from-menu")
    click(943,221)
    expect("logo",None)
    assert values()["logoStill"]
    click(902,601)
    expect("logoStill",False)
    click(387,111)
    click(222,149)
    desk("type",text="logo")
    shot("search")
    desk("key",keys="Return")
    click(670,513)
    expect("logo","leaf")
    shot("from-search")
    pictures=prefs.parent/"Pictures"
    icons=Path(sys.argv[2])/"icons"
    if not (icons/"cube-sunset.png").exists():
        icons=Path(sys.argv[2]).parent/"Packages/native-build/icons"
    shutil.copyfile(icons/"cube-sunset.png",pictures/"Logo.png")
    (pictures/"Test.png").write_bytes(b"bad png")
    click(877,653)
    desk("key",keys="super+r")
    shot("pictures")
    desk("click",x=313,y=228,button="right")
    shot("context")
    click(408,487)
    expect("logo","own:Pictures/Logo.png")
    desk("click",x=410,y=228,button="right")
    click(504,487)
    custom=shot("unreadable")[0]
    assert values()["logo"]=="own:Pictures/Logo.png"
    click(795,56)
    click(107,151)
    assert shot("custom")[0]==custom
    click(943,221)
    expect("logo",None)
    print("All nine logos, transient hover, Back, Menu Bar, status visibility, independent resets, search and custom PNGs passed.")


for dark in (False,True):
    settings={"loginApps":"settings","dock_hide":1,"logo":"sunset","logoStill":1,
              "hidden":"Bluetooth,Screenshot","titleBarTheme":"GrayAcrylic" if dark else "Standard"}
    with NativeSandbox(Path(sys.argv[2]).resolve(),width=1600 if dark else 1120,height=1400 if dark else 800,
                       dark=dark,scale=2 if dark else 1,settings=settings) as desk:
        try:
            check(desk,dark)
        except Exception:
            desk("look",path=str(Path(sys.argv[3]).resolve()/"failure.png"))
            raise
        finally:
            logs=desk.logs()
            assert "Pacific-Native is running." in logs and "Traceback" not in logs,logs
