"""python3 -IB native/tests/window_stack.py Desktop native evidence [compact]"""
import json,subprocess,sys,time
from PIL import Image
from pathlib import Path
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]).resolve()
out.mkdir(exist_ok=True,parents=True)
compact="compact" in sys.argv
w,h=(900,640) if compact else (1440,900)

def key(name):
    desk("key",keys=name)
    time.sleep(.21)

def scene(name,hand=False):
    desk("wait",seconds=3,quiet=.45)
    desk("look",cursor=hand,path=str(out/(name+".png")))
    state=json.loads((desk.run/"pacific-pilot/navigation").read_text())
    print(name,state["overlay"],state["app"],flush=True)
    return state

def changed(before,after):
    with Image.open(out/(before+".png")) as a, Image.open(out/(after+".png")) as b:
        region=(90,h//3,w-60,2*h//3)
        a,b=a.crop(region).convert("L"),b.crop(region).convert("L")
        return sum(abs(u-v)>20 for u,v in zip(a.tobytes(),b.tobytes()))

settings=dict(reduceMotion=int(compact),windowTransitions=1,aiNoWeekly=1,do_not_disturb=1,logoStill=1,titleBarTheme="Minimal")
with NativeSandbox(sys.argv[2],width=w,height=h,dark=compact,settings=settings) as desk:
    time.sleep(1)
    key("F3")
    key("s")
    assert scene("empty")["overlay"]=="overview"
    key("Escape")
    desk.app("calculator")
    scene("normal")
    key("F3")
    desk("move",x=w//2,y=h//2+42)
    scene("single",True)
    desk("drag",x=w//2,y=h//2+42,to_x=w//2+134,to_y=h//2+42,seconds=.4,drop=False)
    try:scene("gripped",True)
    finally:desk("release")
    scene("moved")
    assert changed("single","moved")>5000
    key("0")
    scene("realigned")
    assert changed("single","realigned")<2500
    key("shift+Right")
    scene("horizontal")
    key("shift+Down")
    scene("vertical")
    assert changed("realigned","horizontal")>1500 and changed("horizontal","vertical")>1500
    key("0")
    key("Escape")
    scene("back")
    assert changed("normal","back")<2500
    for app in ["finder","settings","textedit","pictures"]:
        desk.app(app)
    initial=scene("desktop")["app"]
    key("F3")
    assert scene("grid")["overlay"]=="overview"
    key("s")
    assert scene("stack")["overlay"]=="overview"
    desk("move",x=w//2,y=h//2)
    scene("glove",True)
    # Press two physical keys on the private Wayland seat.
    subprocess.run([sys.executable,"-IB","-c","""
import sys
sys.path.insert(0,sys.argv[1])
from pacificpilot.hand import Hand
h=Hand()
with h.holding("shift"):
    x,y=[h.keymap.named(k)[0] for k in ("Right","Down")]
    h.keyboard.key(h.now(),x,1)
    h.settle(.08)
    h.tap(y)
    h.keyboard.key(h.now(),x,0)
    h.settle()
""",str(Path(sys.argv[1]).resolve())],env=desk.env,check=True)
    scene("diagonal")
    key("0")
    key("shift+Right")
    key("shift+Page_Down")
    scene("corner")
    assert changed("diagonal","stack")>1500 and changed("diagonal","corner")<2500
    key("0")
    key("alt+Left")
    scene("turned-by-key")
    assert changed("stack","turned-by-key")>1500
    key("0")
    desk("drag",x=w//2,y=h//2,to_x=w//2+65,to_y=h//2+60,hold="shift")
    scene("shift-drag")
    assert changed("stack","shift-drag")>5000
    key("0")
    key("r")
    desk("drag",x=w//2,y=h//2,to_x=w//2+w//5,to_y=h//2-h//7,seconds=.5,drop=False)
    try:scene("turn",True)
    finally:desk("release")
    key("m")
    desk("drag",x=w//2,y=h//2,to_x=w//2-w//9,to_y=h//2+h//12,seconds=.5)
    scene("pan")
    key("0")
    scene("reset")
    assert changed("stack","turn")>5000 and changed("turn","pan")>5000
    assert changed("stack","reset")<2500
    key("Left")
    scene("left")
    key("Escape")
    assert scene("cancel")["app"]==initial
    key("F3")
    time.sleep(.45)
    desk("click",x=54,y=30+(min(116,h//8)+50)//2)
    scene("clicked")
    desk("drag",x=w//2,y=h//2,to_x=w//2+w//5,to_y=h//2,seconds=.45)
    scene("drag")
    time.sleep(.5)
    key("Return")
    picked=scene("picked")
    assert picked["overlay"]=="none" and picked["app"]!=initial
    key("F3")
    key("s")
    key("s")
    assert scene("grid-again")["overlay"]=="overview"
    key("Escape")
    assert scene("end")["overlay"]=="none"

    key("F3")
    key("s")
    time.sleep(.5)
    desk("scroll",x=w//2,y=h//2,clicks=1)
    scene("wheel")
    desk("click",x=w//2,y=h//2)
    switched=scene("opened")
    assert switched["overlay"]=="none" and switched["app"]!=picked["app"]
