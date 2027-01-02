"""python3 -IB native/tests/settings_documents.py /path/to/Desktop Native/native evidence [--settings-only]"""
from pathlib import Path
import sys,time,plistlib,cairo,json
from PIL import Image

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]);out.mkdir(exist_ok=True)
settings={"loginApps":"settings","dock_hide":1,"titleBarTheme":"GrayAcrylic","frame.GrayAcrylic.color":"Ocean","reduceMotion":1,
          "openOutside":""}  # Exercise the built-in TextEdit association for HTML.


def check(desk):
    root=desk.home/".local/share/pacific-native"
    def key(name):desk("key",keys=name)
    def click(x,y):desk("click",x=x,y=y)
    def type_in(text):desk("type",text=text)
    def shot(name):
        desk("wait",seconds=2,quiet=.32)
        path=out/(name+".png")
        desk("look",path=str(path),cursor=False)
        with Image.open(path) as image:return image.convert("RGB")
    def values(domain):
        path=root/("Preferences/org.pacific."+domain+".plist")
        return plistlib.loads(path.read_bytes())["values"]
    def spotlight(name):
        key("super+space");type_in(name);key("Return");time.sleep(1.5)
    def search(q):
        key("super+f");type_in(q);key("Return")
    docs=root/"Documents";docs.mkdir(exist_ok=True)
    (docs/"WebProof.html").write_text('<style>body{background:#abcdef;height:1650px}</style><h1>Web proof</h1>')
    p=cairo.PDFSurface(str(docs/"PageProof.pdf"),250,400)
    ctx=cairo.Context(p)
    for i in range(2):
        ctx.set_source_rgb(0.1,0.5,0.4*i);ctx.paint();ctx.show_page()
    p.finish()
    source=(docs/"PageProof.pdf").read_bytes()
    Image.new("RGB",(512,300),"purple").save(docs/"ImageProof.png")
    (root/"Pictures").mkdir(exist_ok=True)
    Image.new("RGB",(24,24),"magenta").save(root/"Pictures/Marker.png")
    nav=desk.run/"pacific-pilot/navigation"
    until=time.monotonic()+5
    while not nav.exists() or json.loads(nav.read_bytes())["app"]!="settings":
        assert time.monotonic()<until,"Settings did not open"
        time.sleep(.05)
    key("super+f");type_in("frame color")
    assert shot("results").getpixel((330,198))[2]>210
    key("Return");shot("appearance")
    desk("scroll",x=790,y=615,clicks=27)
    click(895,527);shot("picker")
    click(516,350)
    click(471,487)
    assert shot("desaturated").getpixel((630,300))==(181,181,181)
    click(674,487)
    assert shot("saturated").getpixel((630,300))==(0,181,175)
    key("Escape")
    assert values("appearance")["frame.GrayAcrylic.color"]=="Ocean"
    click(895,527)
    type_in("237abc");click(691,562);shot("custom")
    assert values("appearance")["frame.GrayAcrylic.color"].lower()=="#237abc"
    search("menu bar");shot("menu")
    click(740,301);shot("colors")
    click(774,297);black=shot("black")
    click(868,297);white=shot("white")
    assert max(black.getpixel((540,10)))<10 and min(white.getpixel((540,10)))>245
    click(787,387);shot("tint")
    search("menu bar transparency");solid=shot("solid")
    click(895,436);hidden=shot("hidden")
    click(736,481);partial=shot("partial")
    style=values("menubar")
    assert style["bar_background"] and style["bar.opacity"]=="75" and 0<int(style["bar.strength"])<100
    desk("drag",x=736,y=481,to_x=920,to_y=481,seconds=.25)
    clear=shot("clear")
    assert values("menubar")["bar.opacity"]=="0"
    for point in [(540,10),(600,144)]:
        assert clear.getpixel(point)==hidden.getpixel(point)
        assert partial.getpixel(point) not in (clear.getpixel(point),solid.getpixel(point))
    click(938,481);reset=shot("reset")
    assert "bar.opacity" not in values("menubar") and reset.getpixel((540,10))==solid.getpixel((540,10))
    click(868,301);shot("items")
    click(632,261);click(703,589);shot("choose");key("Down");key("Return")
    loaded=shot("loaded")
    icon=values("menubar")["bar.icon.Desktops"]
    assert icon.startswith("icon-") and (root/(".art-"+icon)).is_file()
    assert sum(r>180 and g<10 and b>180 for r,g,b in loaded.crop((520,2,990,27)).get_flattened_data())>120
    click(796,261);shot("reordered")
    assert values("menubar")["bar.items"].split("|")[2]=="Desktops"
    key("Escape")
    search("Wi-Fi");shot("wifi")
    print("Settings search, custom frame, menu background, tint, transparency, PNG and order passed.")
    if "--settings-only" in sys.argv:return

    key("super+w");desk.app("finder");key("super+shift+o");key("super+r")
    shot("finder")
    for index in (1,2,3,0):
        click(837+30*index,142)
        time.sleep(.5)
        assert values("finder")["finderView"]==index
    first=shot("icons").crop((290,170,715,490)).tobytes()
    key("ctrl+super+Right");assert shot("two").crop((290,170,715,490)).tobytes()!=first
    key("ctrl+super+Left");assert shot("one").crop((290,170,715,490)).tobytes()==first
    key("ctrl+super+shift+Right");assert shot("carry").crop((290,170,715,490)).tobytes()==first
    key("ctrl+super+Left");assert shot("leave").crop((290,170,715,490)).tobytes()!=first
    key("ctrl+super+Right")
    key("F3");shot("overview");key("Escape")
    key("super+shift+n");type_in("Sample");key("Return");key("super+i")
    info=shot("info")
    desk("drag",x=560,y=177,to_x=690,to_y=230,seconds=.5)
    moved=shot("moved")
    assert info.getpixel((432,176))[2]>130 and moved.getpixel((432,176))[2]<90
    assert moved.getpixel((565,227))[2]>130
    click(540,240);assert shot("closed").getpixel((565,227))[2]<100
    print("Switching desktops, restoring Finder and dragging and closing Get Info passed.")

    spotlight("PageProof")
    assert shot("pdf").getpixel((520,380))[2]<5
    key("Right");time.sleep(.5)
    second=shot("next")
    assert second.getpixel((520,380))[2]>95 and second.getpixel((898,277))[2]<70
    click(316,84);time.sleep(.5)
    assert shot("rotate").getpixel((898,277))[2]>95
    key("super+s");time.sleep(1)
    assert (docs/"PageProof Edited.pdf").read_bytes().startswith(b"%PDF-")
    assert (docs/"PageProof.pdf").read_bytes()==source
    key("Escape")
    spotlight("WebProof");shot("html")
    click(686,135);time.sleep(2)
    assert shot("web").getpixel((520,380))==(171,205,239)
    click(770,135);assert shot("code").getpixel((520,380))!=(171,205,239)
    key("Escape");key("super+w");key("Escape")
    click(314,208);key("space")
    assert shot("photo").getpixel((740,277))==(128,0,128)
    click(946,85);time.sleep(2);editor=shot("advanced")
    assert editor.getpixel((520,380))==(128,0,128) and editor.getpixel((740,277))!=(128,0,128)
    print("PDF page navigation, rotate and export, HTML Web View and Code View and advanced image tools passed.")


with NativeSandbox(Path(sys.argv[2]),width=1120,height=800,dark=True,settings=settings) as desk:
    try:check(desk)
    finally:
        logs=desk.logs()
        assert "Pacific-Native is running." in logs and "Traceback" not in logs,logs
