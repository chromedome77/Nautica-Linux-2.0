"""python3 -IB native/tests/spotlight_categories.py Desktop Native/native evidence"""
from pathlib import Path
import json,sys,time
from PIL import Image
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)

def key(name):desk("key",keys=name)
def type_query(text):desk("type",text=text)
def wait(field,value):
    end=time.monotonic()+3
    while True:
        state=json.loads((desk.run/"pacific-pilot/navigation").read_text())
        if state[field]==value:return
        assert time.monotonic()<end,state
        time.sleep(.1)

def shot(name):
    time.sleep(.45)
    path=out/(name+".png")
    desk("look",path=str(path),cursor=False)
    with Image.open(path) as im:return im.convert("RGB")

def search():
    key("super+space")
    wait("overlay","spotlight")

with NativeSandbox(Path(sys.argv[2]).resolve(),width=1280,height=840,dark=False,
                   settings={"reduceMotion":1,"aiNoWeekly":1,"do_not_disturb":1}) as desk:
    search()
    initial=shot("all")
    key("super+1")
    top=shot("apps")
    for _ in range(9):key("Down")
    lower=shot("scrolled")
    assert top.crop((340,277,560,320)).tobytes()!=lower.crop((340,277,560,320)).tobytes()
    desk("click",x=623,y=242)
    files=shot("files")
    key("Right")
    actions=shot("actions")
    key("super+4")
    clips=shot("clipboard")
    for image,x in zip((initial,top,files,actions,clips),(325,402,580,696,824)):
        r,g,b=image.getpixel((x,229))
        assert b>r+80,(x,r,g,b)
    key("BackSpace")
    type_query("Calculator")
    key("super+c")
    time.sleep(.6)
    key("Escape")
    search()
    type_query("Pictures")
    key("super+c")
    time.sleep(.6)
    key("Escape")
    search()
    key("super+4")
    type_query("calc")
    shot("filtered")
    key("Return")
    wait("overlay","none")
    time.sleep(.6)
    search()
    key("super+v")
    key("super+1")
    key("Return")
    wait("app","math")
    search()
    key("super+2")
    type_query("Documents")
    key("Return")
    wait("app","files")
    search()
    key("super+3")
    type_query("new text")
    key("Return")
    wait("app","textedit")
    search()
    type_query(":s firewall")
    key("Return")
    wait("pane","firewall")
    search()
    type_query("7*6")
    key("Return")
    wait("app","math")
    assert "Traceback" not in desk.logs()
    print("Keyboard and pointer categories, scrolling, clipboard restore, file and action launch, settings and math passed.")
