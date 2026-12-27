"""python3 -IB native/tests/textedit_web.py Desktop Native evidence [scale]"""
from pathlib import Path
import sys,time
from PIL import Image

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3])
out.mkdir(parents=True,exist_ok=True)
scale=int(sys.argv[4]) if len(sys.argv)>4 else 1
settings={"titleBarTheme":"Standard","dock_hide":1,"reduceMotion":1,"openOutside":""}
blue=(226,242,250)
original='<!doctype html><style>body{background:#e2f2fa;font:32px sans-serif;margin:40px;height:40000px}body:after{content:"";position:absolute;left:0;top:40000px;width:100%;height:80px;background:#167552}</style>Ocean <i>sky</i> &amp; sea'


def check(desk):
    root=desk.home/".local/share/pacific-native"
    docs=root/"Documents"
    docs.mkdir(exist_ok=True)
    first=docs/"LagoonProof.html"
    first.write_text(original)
    (docs/"SunriseProof.html").write_text('<style>body{background:#ffc080}</style>Sunrise')
    def key(name):desk("key",keys=name)
    def click(x,y):desk("click",x=x,y=y)
    def shot(name):
        time.sleep(.28)
        path=out/(name+".png")
        desk("look",path=str(path),cursor=False,scale=1)
        return Image.open(path).convert("RGB")
    def web(name):
        for i in range(14):
            image=shot(name)
            footer=(22,117,82) if name in ("bottom","restored") else blue
            if image.getpixel((540,410))==blue and image.getpixel((510,624))==footer:return image
        raise AssertionError(name)
    def save():
        key("ctrl+s");time.sleep(.35)
        return first.read_text()
    def open_file(name):
        key("super+space");desk("type",text=name);key("Return");time.sleep(1)
    def choose(x,index):
        click(x,226)
        for _ in range(index+1):key("Down")
        key("Return")
    desk.app("finder");key("super+shift+o");key("super+r");time.sleep(.7);key("super+w")
    open_file("LagoonProof")
    shot("code")
    click(727,226);web("web")
    desk("drag",x=280,y=304,to_x=373,to_y=304)
    selection=web("drag")
    assert selection.getpixel((282,288))[0]<200 and selection.getpixel((396,288))==blue
    click(396,227);shot("font-menu");key("Escape")
    click(35,512);web("outside")
    click(547,189);web("refocus")
    click(561,227);web("bold")
    saved=save()
    assert '<span data-textedit style="font-weight:bold">Ocean</span> <i>sky</i> &amp; sea' in saved,saved
    choose(450,10);web("size")
    assert 'font-size:48px' in save()
    choose(398,2);web("font")
    assert 'font-family:monospace' in save()
    choose(504,3);web("color")
    assert 'color:#d62727' in save()
    key("ctrl+z");web("undo")
    assert 'color:' not in save()
    key("ctrl+y");web("redo")
    assert 'color:#d62727' in save()
    key("ctrl+u");web("underline")
    styled=save()
    assert styled.count("<span")==1 and "text-decoration:underline" in styled,styled
    click(638,227);web("strike")
    assert "text-decoration:underline line-through" in save()
    key("ctrl+u");web("ununderline")
    assert "text-decoration:line-through" in save()
    key("Escape");key("ctrl+v");desk("type",text="no hidden edits")
    web("escape")
    assert 'no hidden' not in save()
    key("ctrl+a");key("ctrl+c");key("ctrl+n");key("ctrl+v")
    for _ in range(32):
        if any(f.read_bytes().endswith(b"Ocean sky & sea") for f in (root/"Unsaved").glob("[0-9]*")):break
        time.sleep(.1)
    else:raise AssertionError("Copy must put the visible text on the pasteboard")
    key("ctrl+z");key("ctrl+w");web("returned")
    key("Escape");key("End")
    scrolled=web("bottom")
    assert scrolled.getpixel((282,304))==blue
    open_file("SunriseProof");shot("second-code")
    click(846,266);time.sleep(1.5)
    both=shot("second-web")
    assert both.getpixel((540,410))==(255,192,128) and both.getpixel((268,505))==blue
    key("ctrl+w")
    assert web("restored").getpixel((282,304))==blue
    key("Home");web("home")
    desk("click",x=310,y=304,count=2)
    key("ctrl+i");web("italic")
    assert "font-style:italic" in save()
    desk("drag",x=878,y=542,to_x=696,to_y=542,seconds=.45)

    narrow=web("narrow")
    assert narrow.getpixel((282,288))[0]<200
    assert narrow.getpixel((540,410))==blue and narrow.getpixel((770,410))!=blue
    click(632,226)
    assert shot("source").getpixel((540,410))!=blue
    print("Web View drag, menus, focus, save, undo/redo, copy, two windows, 40,080-pixel HTML, word selection and explicit Code View passed.")


with NativeSandbox(Path(sys.argv[2]),width=1120*scale,height=800*scale,scale=scale,dark=scale>1,settings=settings) as desk:
    try:check(desk)
    finally:
        desk("look",path=str(out/"last.png"),cursor=False,scale=1)
        logs=desk.logs()
        assert "Pacific-Native is running." in logs and "Traceback" not in logs,logs
