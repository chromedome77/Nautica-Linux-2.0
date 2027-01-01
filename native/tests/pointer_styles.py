"""python3 -IB native/tests/pointer_styles.py Desktop native evidence

Exercise the actual previews, not just the selected labels. See frames.py --pointer for the login path.
"""
from pathlib import Path
import json,plistlib,sys,time
from PIL import Image
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)
for scale,width in [(1,1280),(2,800)]:
    with NativeSandbox(Path(sys.argv[2]).resolve(),width=width*scale,height=800*scale,scale=scale,dark=scale==1,
                       settings=dict(reduceMotion=1,aiNoWeekly=1,do_not_disturb=1,logoStill=1),
                       extra={"PACIFIC_TEST_CONTROLS":"1"}) as desk:
        data=desk.home/".local/share/pacific-native"
        def key(k):desk("key",keys=k)
        def wait(test):
            end=time.monotonic()+5
            while not test():
                assert time.monotonic()<end,[n["label"] for n in controls()["nodes"]]
                time.sleep(.06)
        def controls():return json.loads((data/".test-controls").read_bytes())
        def node(label):
            wait(lambda:any(n["label"]==label for n in controls()["nodes"]))
            return next(n for n in controls()["nodes"] if n["label"]==label)
        def click(label):
            b=node(label)["bounds"]
            desk("click",x=b["x"]+b["w"]//2,y=b["y"]+b["h"]//2)
        def shot(name):
            desk("wait",seconds=2,quiet=.32)
            path=out/f"{scale}-{name}.png"
            desk("look",path=str(path),cursor=True)
            with Image.open(path) as image:return image.convert("RGB")
        def search(text):
            key("super+space");desk("type",text=text);key("Return")
        def saved():
            return plistlib.loads((data/"Preferences/org.pacific.input.plist").read_bytes())["values"].get("pointerStyle")
        time.sleep(1.1)
        search("Pointer style")
        node("Pointer style Classic")
        shot("mouse")
        seen=[]
        for style in ("Classic","White","Graphite","Blue"):
            label="Pointer style "+style
            click(label)
            desk("move",x=520,y=520)
            image=shot(style)
            assert node(label)["checked"]
            assert saved()==style
            seen.append(image.crop(tuple(v*scale for v in (510,510,555,555))).tobytes())
        assert len(set(seen))==4
        search(":s appearance")
        target=node("Cursor Blue")["id"]
        desk("move",x=50,y=80)
        shot("styles")
        for _ in range(30):
            focus=controls().get("focus")
            if focus==target:break
            key("Tab")
            wait(lambda:controls().get("focus")!=focus)
        assert controls().get("focus")==target
        key("space");shot("menu");key("Down");key("Escape")
        assert node("Cursor Blue") and saved()=="Blue"
        click("Cursor Blue");key("Down");key("Return")
        wait(lambda:saved()=="Classic")
        click("Icons Dark Pastels");key("Up");key("Return")
        node("Icons Graphite")
        click("Dock Match Windows");key("Down");key("Down");key("Return")
        node("Dock Standard")
        assert saved()=="Classic"
        search("Pointer style")
        assert node("Pointer style Classic")["checked"]
        assert "Traceback" not in desk.logs() and "Pacific-Native is running." in desk.logs()
        print(scale,"Four distinct cursors, keyboard focus, cancel, reset, icons and Dock passed.",flush=True)
