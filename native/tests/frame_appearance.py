"""python3 -IB native/tests/frame_appearance.py Desktop evidence [extracted Native]"""
from pathlib import Path
import plistlib
import sys
import time
from PIL import Image

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

project=Path(sys.argv[3]) if len(sys.argv)>3 else Path(__file__).resolve().parents[1]
out=Path(sys.argv[2]).resolve()
out.mkdir(parents=True,exist_ok=True)


def check(desk,theme,scale):
    prefix=f"frame.{theme}."
    path=desk.home/".local/share/pacific-native/Preferences/org.pacific.appearance.plist"
    def values():
        return plistlib.loads(path.read_bytes())["values"]
    def expect(key,expected):
        until=time.monotonic()+4
        while values().get(prefix+key)!=expected:
            assert time.monotonic()<until,(key,expected,values())
            time.sleep(.05)
    def shot(name):
        desk("wait",seconds=2,quiet=.25)
        file=out/f"{theme}-{name}.png"
        desk("look",path=str(file),cursor=False)
        with Image.open(file) as image:
            return image.convert("RGB")
    def click(x,y):
        desk("click",x=x,y=y)
    def edge(image):
        x,y=135*scale,575*scale
        pixel=image.getpixel((x,y))
        if scale==1:return pixel
        # A nested 1x surface can be bilinearly scaled by the outer display at 2x.
        neighbor=image.getpixel((x-1,y))
        return tuple(max(0,min(255,round((3*a-b)/2))) for a,b in zip(pixel,neighbor))
    def matches(image,rgb):
        return all(abs(a-b)<=2 for a,b in zip(edge(image),rgb))
    def title(image):
        return image.crop(tuple(v*scale for v in (291,89,333,98))).tobytes()
    time.sleep(1.5)
    desk("key",keys="super+f")
    desk("type",text="window button size")
    desk("key",keys="Return")
    desk("scroll",x=790,y=615,clicks=3)
    time.sleep(.6)
    dy=63 if theme=="Solid" else -6
    before=shot("before")
    white=(255,255,255)
    assert matches(before,white)==(scale==1),edge(before)
    def drag(y,end):
        desk("drag",x=790,y=y+dy,to_x=end,to_y=y+dy,seconds=.22)
    drag(572,923)
    expect("shade","100")
    light=shot("light")
    drag(572,625)
    expect("shade","-100")
    dark=shot("dark")
    assert title(dark)!=title(light)
    drag(617,923)
    expect("acrylic","100")
    clear=shot("clear")
    assert title(clear)!=title(dark)
    if theme=="Solid":
        assert len(set(clear.crop((265,90,772,96)).get_flattened_data()))>8
    drag(617,625)
    expect("acrylic","0")
    assert title(shot("opaque"))==title(dark)
    click(808,662+dy)
    desk("type",text="EA1472")
    shot("picker")
    desk("key",keys="Escape")
    assert prefix+"stroke" not in values()
    click(808,662+dy)
    desk("type",text="EA1472")
    desk("key",keys="Return")
    expect("stroke","#EA1472")
    pink=(234,20,114)
    assert matches(shot("pink"),pink)
    click(894,662+dy)
    expect("strokeEnabled","0")
    assert not matches(shot("off"),pink)
    click(894,662+dy)
    expect("strokeEnabled",None)
    assert matches(shot("on"),pink)
    desk.app("calculator")
    other=shot("inactive")
    assert not matches(other,pink)
    area=other.crop((0,110*scale,405*scale,525*scale))
    assert sum(r>165 and g<85 and 60<b<165 for r,g,b in area.get_flattened_data())>700*scale
    click(748,100)
    assert matches(shot("refocused"),pink)
    click(938,662+dy)
    expect("stroke",None)
    assert matches(shot("reset"),white)==(scale==1)
    expect("shade","-100")
    click(938,572+dy)
    click(938,617+dy)
    expect("shade",None)
    expect("acrylic",None)
    logs=desk.logs()
    assert "Pacific-Native is running." in logs and "Traceback" not in logs,logs
    print(theme,scale,"shade, acrylic, stroke, cancel, focus transfer and individual resets passed",flush=True)


for theme,scale in [("Solid",1),("Standard",2)]:
    settings={"loginApps":"settings","titleBarTheme":theme,"dock_hide":1,"reduceMotion":1}
    with NativeSandbox(project,width=1120*scale,height=800*scale,dark=scale==1,scale=scale,settings=settings) as desk:
        check(desk,theme,scale)
