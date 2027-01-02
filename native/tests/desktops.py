"""python3 -IB native/tests/desktops.py Desktop Native/native evidence"""
import hashlib,json,plistlib,sys,time
from pathlib import Path
from shutil import copytree
from tempfile import TemporaryDirectory
from PIL import Image
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

native=Path(sys.argv[2]).resolve()
out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)
settings=dict(reduceMotion=1,aiNoWeekly=1,do_not_disturb=1,logoStill=1,dock_hide=1)

def key(keys):
    desk("key",keys=keys)

def click(x,y):
    desk("click",x=x,y=y)

def navigation():
    return json.loads((desk.run/"pacific-pilot/navigation").read_text())

def shot(name):
    desk("wait",seconds=3,quiet=.45)
    path=out/(name+".png")
    desk("look",path=str(path),cursor=False)
    print(name,navigation(),flush=True)
    with Image.open(path) as im:return im.convert("RGB")

def saved(name):
    path=desk.home/(".local/share/pacific-native/Preferences/org.pacific."+name+".plist")
    return plistlib.loads(path.read_bytes())["values"]

def paper(name):
    return hashlib.sha256(name.encode()).hexdigest()

def background(im):
    return im.crop((16,170,78,606)).tobytes()

def drag(x,y,drop=True):
    desk("drag",x=640,y=443,to_x=x,to_y=y,seconds=.36,drop=drop)

with NativeSandbox(native,width=1280,height=800,settings=settings) as desk:
    one=background(shot("one"))
    desk.app("calculator")
    key("F3")
    before=shot("overview")
    assert navigation()["overlay"]=="overview"
    try:
        drag(730,90,False)
        shot("drag")
        key("Escape")
    finally:
        desk("release")
    shot("cancel")
    assert navigation()["overlay"]=="overview" and navigation()["app"]=="math"
    drag(560,90)
    shot("same")
    assert navigation()["app"]=="math"
    drag(730,90)
    after=shot("moved")
    assert navigation()["overlay"]=="overview" and navigation()["app"]=="desktop"
    for x in (550,730):
        area=(x-22,70,x+22,110)
        assert before.crop(area).tobytes()!=after.crop(area).tobytes()
    click(730,90)
    two=background(shot("two"))
    assert navigation()["app"]=="math" and one!=two
    key("F3");shot("overview-two")
    drag(1250,90)
    shot("added")
    assert saved("windowmanager")["desktopCount"]=="3" and navigation()["app"]=="desktop"
    click(820,90)
    three=background(shot("three"))
    assert navigation()["app"]=="math" and three not in (one,two)
    key("F3");shot("overview-three");click(640,443)
    shot("picked")
    assert navigation()["app"]=="math" and navigation()["overlay"]=="none"
    key("ctrl+super+shift+Right")
    assert background(shot("carried"))==one and navigation()["app"]=="math"
    key("ctrl+super+Right")
    assert background(shot("left"))==two and navigation()["app"]=="desktop"
    assert "Traceback" not in desk.logs(),desk.logs()

coast,light,dark=map(paper,["Pacific.png","LumenOS-Wallpaper-Light.png","LumenOS-Wallpaper-Dark.png"])
with TemporaryDirectory() as home:
    with NativeSandbox(native,width=1280,height=800,dark=False,settings=dict(settings,paper=dark,desktopCount=3)) as desk:
        assert background(shot("legacy"))==three
        click(880,15);shot("menu")
        assert navigation()["overlay"]=="desktops"
        click(880,94)
        assert background(shot("new"))==two
        desk.app("settings")
        key("super+f");desk("type",text="Wallpaper");key("Return")
        shot("wallpaper")
        assert navigation()["pane"]=="wallpaper"
        click(927,416);shot("coast")
        assert saved("appearance")["desktopPapers"]==[dark,coast,coast]
        key("ctrl+super+Left")
        assert background(shot("other"))==three
        desk.app("pictures");shot("pictures")
        click(420,196);key("Return");shot("light")
        assert saved("appearance")["desktopPapers"]==[light,coast,coast]
        key("F3");shot("all");key("Escape")
        # Reuse only these disposable preference files for a second login.
        store=Path(".local/share/pacific-native")
        copytree(desk.home/store/"Preferences",Path(home)/store/"Preferences")
        (Path(home)/store).chmod(0o700)
        click(880,14);shot("merging")
        click(900,168);shot("merged")
        assert saved("appearance")["desktopPapers"]==[coast,coast]
        assert saved("appearance")["paper"]==coast and saved("windowmanager")["desktopCount"]=="2"
        assert "Traceback" not in desk.logs(),desk.logs()

    with NativeSandbox(native,width=1280,height=800,extra={"HOME":home}) as desk:
        assert background(shot("login-first"))==two
        key("ctrl+super+Right")
        assert background(shot("login-second"))==one
        assert "Traceback" not in desk.logs(),desk.logs()

with NativeSandbox(native,width=960,height=640,dark=False,settings=dict(settings,desktopCount=8,desktopPapers=",".join([dark,light,coast]))) as desk:
    original=shot("restored")
    key("F3");shot("eight")
    click(211,76)
    assert navigation()["overlay"]=="none"
    assert background(shot("eight-two"))!=background(original)
    key("ctrl+super+Left")
    assert background(shot("eight-one"))==background(original)
    assert "Traceback" not in desk.logs(),desk.logs()
print("Desktop previews, window dragging, cancellation, wallpapers and merging passed.")

def check_color(name,color):
    time.sleep(.5)
    image=shot(name)
    for at in [(60,220),(1180,650),(590,224)]:
        assert image.getpixel(at)==color,(name,at,image.getpixel(at))
    return image

with TemporaryDirectory() as home:
    with NativeSandbox(native,width=1280,height=800,dark=False,settings={**settings,"titleBarTheme":"GrayAcrylic","frame.GrayAcrylic.color":"Ocean"}) as desk:
        desk.app("settings")
        key("super+f");desk("type",text="Solid colors");key("Return")
        shot("wallpapers")
        assert navigation()["pane"]=="wallpaper"
        click(939,245);shot("colors");time.sleep(.6)
        title=(55,5,162,25)
        click(506,375);white=check_color("white",(255,255,255))
        assert white.crop(title).convert("L").getextrema()[0]<50
        click(998,375);black=check_color("black",(0,0,0))
        assert black.crop(title).convert("L").getextrema()[1]>205
        click(801,465);check_color("ocean",(36,83,122))
        assert saved("appearance")["paper"]=="#24537A"
        click(939,245);shot("picker")
        assert navigation()["overlay"]=="frameColor"
        desk("type",text="fca")
        key("Return")
        assert navigation()["overlay"]=="frameColor"
        key("Escape");check_color("cancel-color",(36,83,122))
        click(939,245);desk("type",text="254a60");click(775,563)
        color=(37,74,96)
        check_color("custom-color",color)
        values=saved("appearance")
        assert values["paper"]=="#254A60" and values["desktopPapers"]==["#254A60",light]
        assert values["frame.GrayAcrylic.color"]=="Ocean"
        key("ctrl+super+Right");other=shot("other-desktop")
        assert other.getpixel((60,220))!=color
        key("F3");overview=shot("color-overview")
        assert overview.getpixel((477,75))==color
        key("Escape")
        desk("click",x=60,y=200,button="right");click(138,315)
        shot("second-wallpaper")
        assert navigation()["pane"]=="wallpaper"
        click(943,245);shot("second-picker")
        assert navigation()["overlay"]=="frameColor"
        click(754,385);click(775,563)
        other=(255,83,122)
        check_color("second-color",other)
        assert saved("appearance")["desktopPapers"]==["#254A60","#FF537A"]
        key("F3");both=shot("two-colors")
        assert both.getpixel((477,75))==color and both.getpixel((665,75))==other
        key("Escape")
        store=Path(".local/share/pacific-native")
        copytree(desk.home/store/"Preferences",Path(home)/store/"Preferences")
        (Path(home)/store).chmod(0o700)
        assert "Traceback" not in desk.logs(),desk.logs()
    with NativeSandbox(native,width=1280,height=800,extra={"HOME":home}) as desk:
        assert shot("login-color").getpixel((60,220))==color
        key("ctrl+super+Right")
        assert shot("login-other-color").getpixel((60,220))==other
        key("ctrl+super+Left")
        desk.app("pictures")
        click(420,196);key("Return")
        assert shot("replace-color").getpixel((60,220))!=color
        path=Path(home)/store/"Preferences/org.pacific.appearance.plist"
        assert plistlib.loads(path.read_bytes())["values"]["paper"]==light
        assert "Traceback" not in desk.logs(),desk.logs()
print("Solid colors, custom hex, cancellation, desktop previews, login and returning to pictures passed.")
