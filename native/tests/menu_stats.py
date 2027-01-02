"""Run with the Desktop pilot source, extracted Native installation and an evidence folder."""
from pathlib import Path
import json,plistlib,sys,time
from PIL import Image,ImageChops
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3])
out.mkdir(exist_ok=True,parents=True)
for scale in (1,2):
    settings=dict(titleBarTheme="Graphite",windowControls="Monochrome",clock_day=0,clock_date=0,clock_24h=1,reduceMotion=1,logoStill=1,dock_hide=1,aiNoWeekly=1,brightness=100)
    with NativeSandbox(Path(sys.argv[2]),1280*scale,800*scale,dark=scale==2,scale=scale,settings=settings) as desk:
        def key(k):desk("key",keys=k)
        def click(x,y):
            desk("click",x=x,y=y)
            time.sleep(.4)
        def shot(name,overlay="none"):
            desk("move",x=705,y=709)
            desk("wait",seconds=3,quiet=.45)
            nav=json.loads((desk.run/'pacific-pilot/navigation').read_text())
            assert nav["overlay"]==overlay,(name,nav)
            path=out/f"{scale}-{name}.png"
            desk("look",path=str(path),cursor=False)
            with Image.open(path) as im:
                return im.convert("RGB").crop(tuple(n*scale for n in (769,0,990,30)))
        def values(domain):
            return plistlib.loads((desk.home/f".local/share/pacific-native/Preferences/org.pacific.{domain}.plist").read_bytes())['values']
        time.sleep(1)
        key("super+space");desk("type",text=":s menubar");key("Return")
        time.sleep(.6)
        before=shot("off")
        assert str(values("menubar").get("bar.stats",0))=="0"
        click(1005,526)
        time.sleep(4)
        after=shot("enabled")
        assert str(values("menubar")["bar.stats"])=="1"
        assert ImageChops.difference(before,after).getbbox()
        click(887,14)
        time.sleep(1)
        shot("stats","menuStats")
        key("Escape")
        click(1005,526)
        restored=shot("disabled")
        assert str(values("menubar")["bar.stats"])=="0"
        assert ImageChops.difference(before,restored).getbbox() is None
        click(1005,526)
        time.sleep(4)
        click(887,14)
        shot("reopened","menuStats")
        click(818,409)
        shot("activity")
        assert json.loads((desk.run/"pacific-pilot/navigation").read_text())["app"]=="activity"
        assert "Traceback" not in desk.logs()
        print(scale,"Stats initially off, enabled, dismissed, disabled, restored and opened Activity Monitor",flush=True)
