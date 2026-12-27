"""python3 -IB native/tests/calculator_study.py Desktop Native/native evidence"""
import json
from pathlib import Path
import plistlib
import sys
import time
from PIL import Image

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)

def key(keys):
    desk("key",keys=keys)

def click(x,y):
    desk("click",x=x,y=y+dy)

def submit(text):
    desk("type",text=text)
    key("Return")

def shot(label,area=None):
    path=out/(label+".png")
    time.sleep(.4)
    desk("look",path=str(path),cursor=False)
    if area:
        with Image.open(path) as image:
            x,y,r,b=area
            return image.crop((x,y+dy,r,b+dy)).tobytes()

def check_mode(index):
    path=desk.home/".local/share/pacific-native/Preferences/org.pacific.services.plist"
    until=time.monotonic()+4
    while time.monotonic()<until:
        prefs=plistlib.loads(path.read_bytes())["values"] if path.exists() else {}
        if json.loads(prefs.get("calculator","{}")).get("mode")==index:
            return
        time.sleep(.1)
    raise AssertionError(("expected Calculator mode",index))

native=Path(sys.argv[2]).resolve()
dy=75
with NativeSandbox(native,width=1200,height=840,dark=False,settings={"titleBarTheme":"Original"}) as desk:
    desk.app("calculator")
    time.sleep(.45)
    submit("2+3")
    key("super+4")
    submit("7*8")
    shot("tape")
    check_mode(3)
    click(1078,576)
    shot("clear")
    key("Escape")
    click(290,579)
    shot("reuse")
    check_mode(0)
    key("super+5")
    check_mode(4)
    point=(452,510,487,545)
    start=shot("scores",point)
    click(612,318)
    assert shot("selected",point)!=start
    click(180,220)
    shot("paired")
    click(166,308)
    click(875,175)
    submit("9/3")
    shot("practice")
    click(875,175)
    click(180,476)
    area=(755,302,1030,342)
    estimate=shot("newton",area)
    click(820,602)
    assert shot("step",area)!=estimate
    click(192,535)
    shot("tangent")
    click(1073,173)
    shot("recorded")
    check_mode(3)
    key("Tab")
    strip=(145,652,1100,737)
    replies=[]
    for i,question in enumerate(("help","tell me a joke","how is the weather","write a poem","another joke","6*7")):
        submit(question)
        replies.append(shot("reply"+str(i),strip))
    assert replies[3]==replies[4]
    assert len(set(replies))==5
    key("super+3")
    submit("y=x^2")
    shot("parabola")
    check_mode(2)
    assert "Pacific-Native is running." in desk.logs() and "Traceback" not in desk.logs()
    print("Light mode tape, recall, examples, practice, tutor pause and recovery, graph passed.")

dy=0
with NativeSandbox(native,width=980,height=660,dark=True,settings={"titleBarTheme":"GrayAcrylic"}) as desk:
    desk.app("calculator")
    time.sleep(.45)
    shot("compact")
    key("super+5")
    for y,label in [(209,"correlation"),(319,"linear"),(350,"matrix"),(405,"roots"),(487,"calculus"),(521,"area"),(574,"flight")]:
        click(165,y)
        shot(label)
    check_mode(4)
    graph=(285,250,608,514)
    def part(name,area):
        with Image.open(out/(name+".png")) as image:return image.crop(area).tobytes()
    def selected(name,y):
        r,g,b=Image.open(out/(name+".png")).getpixel((235,y))
        return b>r+25
    flight=part("flight",graph)
    assert selected("flight",574)
    click(709,205)
    assert shot("angle",(325,277,590,485))!=part("flight",(325,277,590,485))
    key("Return")
    submit("solve 3x+4=19")
    line=shot("asked-line",graph)
    assert line!=flight and selected("asked-line",263)
    submit("solve 3x+4=10")
    assert shot("edited-line",graph)!=line
    click(610,130)
    assert shot("undo",graph)==line
    submit("derivative of x^2 at x=3")
    tangent=shot("asked-tangent",graph)
    assert tangent!=line and selected("asked-tangent",489)
    submit("help")
    assert shot("clarification",graph)==tangent
    submit("graph y=sin(x)")
    assert shot("asked-graph",graph)!=tangent and not selected("asked-graph",489)
    submit("6*7")
    shot("plain")
    click(876,130)
    assert shot("back",graph)==tangent
    check_mode(4)
    key("super+2")
    shot("scientific")
    check_mode(1)
    assert "Pacific-Native is running." in desk.logs() and "Traceback" not in desk.logs()
    print("Compact dark study examples and scientific mode passed.")
