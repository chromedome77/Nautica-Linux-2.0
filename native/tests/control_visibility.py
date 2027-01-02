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
                return im.convert("RGB").crop(tuple(n*scale for n in (940,0,1180,30)))
        def values(domain):
            return plistlib.loads((desk.home/f".local/share/pacific-native/Preferences/org.pacific.{domain}.plist").read_bytes())['values']
        time.sleep(1)
        click(1204,15)
        shot("center","controls")
        desk("drag",x=1237,y=242,to_x=1159,to_y=242,seconds=.36)
        shot("brightness","controls")
        assert 67<=int(values("display")["brightness"])<=71
        click(1240,242)
        click(1130,156)
        shot("stage")
        assert values("windowmanager")["stage"]
        click(1204,15)
        shot("enabled","controls")
        click(1130,156)
        key("super+space");desk("type",text=":s controlcenter");key("Return")
        time.sleep(.6)
        first=shot("settings")
        assert not values("windowmanager").get("stage",False)
        click(965,359)
        shot("choices","controlVisibility")
        click(939,358)
        shown=shot("shown")
        assert str(values("menubar")["bar.active.Focus"])=="0"
        assert ImageChops.difference(first,shown).getbbox()
        click(965,359);click(939,381)
        restored=shot("restored")
        assert str(values("menubar")["bar.active.Focus"])=="1"
        assert ImageChops.difference(first,restored).getbbox() is None
        click(965,498);click(934,496)
        shot("display")
        assert "Display" in values("menubar")["modules"]
        click(965,498);click(934,519)
        shot("hidden")
        assert "Display" not in values("menubar")["modules"]
        click(960,646)
        shot("link")
        assert json.loads((desk.run/'pacific-pilot/navigation').read_text())["pane"]=="menubar"
        assert "Traceback" not in desk.logs()
        print(scale,"Control Center, brightness, Stage Manager and saved visibility passed",flush=True)
