"""Exercise Calculator's prompt, timeline and opt-in public examples in a disposable desktop."""
import json,plistlib,sys,time
from pathlib import Path
from PIL import Image
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

native=Path(sys.argv[2]).resolve()
out=Path(sys.argv[3]).resolve()
out.mkdir(exist_ok=True)
def key(k):desk("key",keys=k)
def click(x,y):desk("click",x=x,y=y)
def shot(name):
    desk("wait",seconds=2,quiet=.35)
    path=out/(name+".png")
    desk("look",path=str(path),cursor=False)
    with Image.open(path) as im:return im.convert("RGB")
def rows():
    store=desk.home/".local/share/pacific-native/Preferences/org.pacific.services.plist"
    return json.loads(plistlib.loads(store.read_bytes())["values"]["calculator"])["rows"]
def plot(name,f,expect=None):
    desk("type",text=f);key("Return")
    im=shot(name)
    until=time.monotonic()+3
    while rows()!=[expect or f] and time.monotonic()<until:time.sleep(.08)
    print(name,rows(),flush=True)
    assert rows()==[expect or f]
    return im

settings=dict(titleBarTheme="Original",reduceMotion=1,aiNoWeekly=1)
with NativeSandbox(native,width=1200,height=840,dark=False,settings=settings) as desk:
    desk.app("calculator");key("super+3")
    plot("wave","z=sin(sqrt(x^2+y^2))")
    cap=plot("cap","z=min(0.1284,sin(sqrt(x^2+y^2)))")
    for box in ((167,374,345,397),(145,495,365,514)):
        pixels=cap.crop(box).get_flattened_data()
        assert sum(r>b+70 for r,g,b in pixels)>20
        assert sum(b>r+70 for r,g,b in pixels)>20
    plot("cos","z=min(0.26,cos(sqrt(x^2+y^2)))")
    plot("new","y=3x^2")
    plot("factor","y=7x^2")
    click(186,521);shot("restored");assert rows()==["y=3x^2"]
    click(183,320);shot("undo");assert rows()==["y=7x^2"]
    click(283,423);shot("chat")
    click(345,320);shot("web");key("Escape")
    click(350,422);shot("pdf")
    assert "Traceback" not in desk.logs(),desk.logs()

with NativeSandbox(native,width=980,height=660,dark=True,settings=dict(settings,titleBarTheme="GrayAcrylic",aiPrivate=1)) as desk:
    desk.app("calculator");key("super+3")
    plot("sine","y=sin(x)")
    plot("darkwave","y=2cos(x)+1")
    changed=plot("darkchange","y=3x+1")
    click(290,187);message=shot("private")
    assert message.crop((350,46,624,67)).tobytes()!=changed.crop((350,46,624,67)).tobytes()
    assert message.getpixel((602,277))==changed.getpixel((602,277))
    assert "Traceback" not in desk.logs(),desk.logs()

with NativeSandbox(native,width=1200,height=840,dark=False,settings=dict(settings,aiModel="codex")) as desk:
    # A provider confined to this test home. Data from one turn must never reach another search.
    stub=desk.home/".local/bin/codex"
    stub.parent.mkdir(parents=True,exist_ok=True)
    stub.write_text('''#!/usr/bin/python3 -I
import json,sys
from pathlib import Path
home=Path.home()
q=sys.stdin.read()
if 'web_search="live"' in sys.argv:
    (home/"research").write_text(q)
    reply=[dict(title="Sine wave example",example="A wave of amplitude 2 ranges from -2 to 2.",url="https://example.org/wave")]
else:
    (home/"graph").write_text(q)
    reply=dict(status="math",formulas=["y=2sin(x)"],note="The amplitude is now twice as large.")
Path(sys.argv[sys.argv.index("--output-last-message")+1]).write_text(json.dumps(reply))
''')
    stub.chmod(0o700)
    desk.app("calculator");key("super+3")
    plot("original","y=sin(x)")
    plot("scale","Double the amplitude","y=2sin(x)")
    assert (desk.home/"graph").exists() and not (desk.home/"research").exists()
    click(343,305);shot("consent");key("Escape")
    assert not (desk.home/"research").exists()
    time.sleep(1)
    click(343,305);click(627,588);time.sleep(1);shot("examples")
    search=(desk.home/"research").read_text()
    assert "Double the amplitude" in search and "y=2sin(x)" in search and "Last question" not in search
    click(208,553);review=shot("link")
    assert min(review.getpixel((590,400)))>175
    key("Escape")
    (desk.home/"research").unlink()
    time.sleep(1)
    plot("automatic","y=3sin(x)")
    time.sleep(.7)
    assert "y=3sin(x)" in (desk.home/"research").read_text()
    click(345,306);(desk.home/"research").unlink()
    plot("off","y=4sin(x)")
    assert not (desk.home/"research").exists()
    assert "Traceback" not in desk.logs(),desk.logs()
print("Formula changes, restore, undo, separate families, AI chat and consent for web examples passed.")
