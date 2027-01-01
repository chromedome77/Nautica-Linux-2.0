"""python3 -IB native/tests/desktop_themes.py Desktop /path/to/usr/lib/pacific-native evidence"""
import json,plistlib,sys,time
from pathlib import Path
from PIL import Image,ImageChops
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3])
out.mkdir(exist_ok=True,parents=True)
layout="Calendar,40,50,S|Clock,206,50|Weather,40,413|Reminders,40,579,S|Notes,206,579,S|Spotlight,895,497"
for scale in (1,2):
    settings=dict(desktopWidgets=layout,desktop_icons=0,dock_hide=1,reduceMotion=1,logoStill=1,aiNoWeekly=1)
    with NativeSandbox(Path(sys.argv[2]),1280*scale,800*scale,dark=scale==2,scale=scale,
                       settings=settings,extra={"PACIFIC_TEST_CONTROLS":"1"}) as desk:
        data=desk.home/".local/share/pacific-native"
        def key(k):desk("key",keys=k)
        def click(x,y):desk("click",x=x,y=y)
        def shot(name):
            desk("move",x=824,y=396)
            desk("wait",seconds=2,quiet=.36)
            path=out/f"{scale}-{name}.png"
            desk("look",path=str(path),cursor=False)
            with Image.open(path) as im:return im.convert("RGB")
        def wait(test):
            end=time.monotonic()+5
            while not test():
                assert time.monotonic()<end,((desk.run/"pacific-pilot/navigation").read_text(),[n["label"] for n in nodes()])
                time.sleep(.08)
        def nav(k,v):wait(lambda:json.loads((desk.run/"pacific-pilot/navigation").read_text())[k]==v)
        def pane(name):
            key("super+space");desk("type",text=":s "+name);key("Return");nav("pane",name)
        def nodes():return json.loads((data/".test-controls").read_bytes())["nodes"]
        def node(label):
            wait(lambda:any(n["label"]==label for n in nodes()))
            return next(n for n in nodes() if n["label"]==label)
        def press(label):
            b=node(label)["bounds"]
            click(b["x"]+b["w"]//2,b["y"]+b["h"]//2)
        def values(domain):return plistlib.loads((data/f"Preferences/org.pacific.{domain}.plist").read_bytes())["values"]
        time.sleep(1.2)
        before=shot("standard")
        pane("appearance")
        shot("appearance")
        press("Widgets Standard");key("Up");key("Return")
        wait(lambda:values("appearance")["widgetTheme"]=="Ink")
        assert values("appearance")["spotlightTheme"]=="Standard"
        key("super+w");time.sleep(.55)
        tiled=shot("ink")
        # The square calendar has an orange inset even in dark mode.
        tile=tiled.crop(tuple(i*scale for i in (40,50,194,204)))
        assert sum(n for n,color in tile.getcolors(tile.width*tile.height)
                   if color==(255,84,45))>8000*scale*scale
        pane("appearance")
        press("Widgets Ink");key("Up");key("Up");key("Return")
        wait(lambda:values("appearance")["widgetTheme"]=="Color")
        assert values("appearance")["spotlightTheme"]=="Standard"
        press("Widgets Color");key("Down");key("Down");key("Return")
        press("Spotlight Standard");key("Up");key("Return")
        wait(lambda:all(values("appearance")[key]=="Glass" for key in ("widgetTheme","spotlightTheme")))
        shot("chosen")
        key("super+w");time.sleep(.55)
        glass=shot("glass")
        rect=tuple(i*scale for i in (41,51,193,203))
        assert ImageChops.difference(glass.crop(rect),before.crop(rect)).getbbox()
        key("super+space");nav("overlay","spotlight");shot("spotlight")
        for x,label in [(737,"apps"),(802,"files"),(867,"actions"),(932,"clipboard")]:
            click(x,332);nav("overlay","spotlight");shot(label)
        click(501,332);desk("type",text=":s docktheme");key("Return");nav("pane","docktheme")
        press("Background");shot("background")
        click(853,410)
        press("Apply");nav("pane","docktheme")
        assert node("Background")["checked"] and not node("Applied")["enabled"]
        wait(lambda:"Custom" in values("dock").get("dockDesign",""))
        saved=values("dock")["dockDesign"]
        shot("applied")
        click(934,410);press("Apply")
        wait(lambda:values("dock")["dockDesign"]!=saved)
        assert node("Background")["checked"]
        updated=values("dock")["dockDesign"]
        click(853,410);press("Cancel");time.sleep(.5)
        assert values("dock")["dockDesign"]==updated
        assert "Traceback" not in desk.logs() and "Pacific-Native is running." in desk.logs()
        print(scale,"Appearance, Spotlight scopes, repeated Dock Apply and Cancel passed.",flush=True)
