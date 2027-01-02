"""Private Pilot, sample firewall only. Arguments are Desktop, packaged Native and an evidence directory."""
import json
from pathlib import Path
import sys
import time
from PIL import Image

sys.path.insert(0, sys.argv[1])
from pacificpilot.native import NativeSandbox

out = Path(sys.argv[3])
out.mkdir(exist_ok=True)

def exercise(d, scale):
    def wait(read, matches):
        until = time.monotonic()+6
        while True:
            try:
                result = read()
            except FileNotFoundError:
                result = None
            if result is not None and matches(result):
                return result
            assert time.monotonic()<until, result
            time.sleep(.07)

    def state(field, value):
        wait(lambda: json.loads((d.run/"pacific-pilot/navigation").read_bytes()), lambda s: s[field]==value)

    def key(keys):
        d("key", keys=keys)

    def click(x, y):
        d("click", x=x, y=y)

    def drag(x, y, dx, dy, drop=True):
        d("drag", x=x, y=y, to_x=x+dx, to_y=y+dy, seconds=.3, drop=drop)

    def picture(name):
        path=out/f"{scale}-{name}.png"
        d("look",path=str(path),cursor=False)
        return Image.open(path).convert("RGB")

    def badge(name,x,y):
        image=picture(name)
        assert image.size==(1120*scale,800*scale)
        r,g,b=image.getpixel(((x+27)*scale,(y+33)*scale))
        assert g>r+65 and g>b+40, (name,r,g,b)
        return image.crop((175*scale,89*scale,409*scale,110*scale)).tobytes()

    state("pane","general")
    key("super+space")
    d("type",text=":s traffic")
    key("Return")
    state("pane","traffic")
    click(787,140)
    state("pane","firewall")
    time.sleep(.6)
    click(945,409)
    state("overlay","firewallSheet")
    parent=badge("before",290,181)
    drag(420,204,156,81)
    assert badge("moved",446,262)==parent, "Settings moved with its sheet"
    try:
        drag(576,285,-160,-70,False)
        badge("held",286,192)
        key("Escape")
    finally:
        d("release")
    badge("reverted",446,262)
    d("type",text="::1")
    click(677,492)
    d("type",text="8443")
    click(905,671)
    review=picture("review")
    r,g,b=review.getpixel((470*scale,297*scale))
    assert r>230 and 110<g<190 and b<30, "Expected the review shield"
    click(793,460) # Back, with three review lines
    badge("back",446,262)
    drag(576,285,525,498)
    badge("edge",580,362)
    click(925,772)
    state("overlay","none")
    click(945,409)
    badge("reopened",580,362)
    key("Escape")
    state("overlay","none")

    d.app("finder")
    key("super+shift+o")
    key("super+shift+n")
    snapshot=d.home/".local/share/pacific-native/.test-controls"
    def cancel():
        rows=wait(lambda:json.loads(snapshot.read_bytes())["nodes"],lambda rows:any(n["label"]=="Cancel" for n in rows))
        return next(n["bounds"] for n in rows if n["label"]=="Cancel")
    before=cancel()
    drag(before["x"],before["y"]-110,92,-40)
    after=cancel()
    assert (after["x"],after["y"])==(before["x"]+92,before["y"]-40),(before,after)
    d("type",text="Draft")
    picture("prompt")
    click(after["x"]+30,after["y"]+12)
    wait(lambda:json.loads(snapshot.read_bytes())["nodes"],lambda rows:all(n["label"]!="Cancel" for n in rows))
    assert not (snapshot.parent/"Documents/Draft").exists()
    logs=d.logs()
    assert "Traceback" not in logs and "Pacific-Native is running." in logs,logs[-500:]
    print(f"{scale}x header, Escape, Review, Back, edge, reopen and Finder prompt passed.",flush=True)

for scale in (1,2):
    with NativeSandbox(Path(sys.argv[2]),width=1120*scale,height=800*scale,scale=scale,dark=scale==2,
                       extra={"PACIFIC_FIREWALL_SAMPLE":"ufw","PACIFIC_TEST_CONTROLS":"1"},
                       settings={"loginApps":"settings","titleBarTheme":"GrayAcrylic","reduceMotion":1}) as desk:
        exercise(desk,scale)
