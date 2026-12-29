"""Run against a Native installation at both scales with the Desktop pilot and an evidence directory."""
from pathlib import Path
import sys,time,json,plistlib
from PIL import Image,ImageChops
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox
out=Path(sys.argv[3])
out.mkdir(exist_ok=True)
for scale in (1,2):
    options={"titleBarTheme":"Graphite","windowControls":"Monochrome","icon.letters":"System","icon.finder":"finder-graphite","reduceMotion":1,"logoStill":1,"aiNoWeekly":1}
    with NativeSandbox(Path(sys.argv[2]),width=1200*scale,height=840*scale,scale=scale,dark=scale==2,settings=options) as desk:
        def key(k):desk("key",keys=k)
        def click(x,y):
            desk("click",x=x,y=y)
            time.sleep(.34)
        def shot(name,overlay="none"):
            desk("move",x=712,y=325)
            desk("wait",seconds=4,quiet=.48)
            nav=json.loads((desk.run/'pacific-pilot/navigation').read_text())
            assert nav['app']=='iconpreview' and nav['overlay']==overlay,(name,nav)
            path=out/f"{scale}-{name}.png"
            desk("look",path=str(path),cursor=False)
            with Image.open(path) as im:
                return im.convert('RGB').crop(tuple(v*scale for v in (19,220,56,257)))
        def studio():
            key("super+space");desk("type",text="Icon Studio");key("Return")
            time.sleep(.6)
        time.sleep(1.7)
        studio()
        before=shot("before")
        click(242,102)
        shot("chooser","iconLibrary")
        desk("type",text="finder-diagonal-cyan")
        key("Return")
        draft=shot("draft")
        assert ImageChops.difference(before,draft).getbbox() is None
        click(1064,793)
        applied=shot("applied")
        assert ImageChops.difference(before,applied).getbbox()
        path=desk.home/".local/share/pacific-native/Preferences/org.pacific.appearance.plist"
        assert plistlib.loads(path.read_bytes())["values"]["icon.finder"]=="finder-diagonal-cyan"
        key("super+w")
        time.sleep(.5)
        studio()
        assert ImageChops.difference(applied,shot("reopened")).getbbox() is None
        click(672,185)
        click(242,102)
        shot("retargeted","iconLibrary")
        key("Escape")
        click(242,102)
        shot("again","iconLibrary")
        assert "Traceback" not in desk.logs()
        print(scale,"Finder picker with Finder selected and after switching roles, draft, Apply, Dock and reopen passed",flush=True)
