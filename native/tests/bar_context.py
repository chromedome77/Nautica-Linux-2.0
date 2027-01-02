"""python3 -IB native/tests/bar_context.py Desktop /path/to/usr/lib/pacific-native evidence"""
import json,plistlib,sys,time
from pathlib import Path
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3])
out.mkdir(exist_ok=True,parents=True)
for scale in (1,2):
    settings=dict(clock_day=0,clock_date=0,clock_24h=1,reduceMotion=1,logoStill=1,dock_hide=1,aiNoWeekly=1)
    w=1280 if scale==1 else 800
    with NativeSandbox(Path(sys.argv[2]),w*scale,800*scale,dark=scale==2,scale=scale,settings=settings) as desk:
        def check(overlay="none",pane=None):
            until=time.monotonic()+4
            while True:
                nav=json.loads((desk.run/'pacific-pilot/navigation').read_text())
                if nav["overlay"]==overlay and (pane is None or nav["pane"]==pane):return
                assert time.monotonic()<until,(nav,overlay,pane)
                time.sleep(.08)
        def prefs():
            time.sleep(.38)
            return plistlib.loads((desk.home/'.local/share/pacific-native/Preferences/org.pacific.menubar.plist').read_bytes())["values"]
        def shot(label):
            desk("wait",seconds=2,quiet=.25)
            desk("look",path=str(out/f"{scale}-{label}.png"),cursor=False)
        def click(x,y=15,right=False):
            desk("click",x=x,y=y,button="right" if right else "left")
        def key(keys):desk("key",keys=keys)
        x=600 if scale==1 else 498
        def menu():
            click(x,right=True)
            check("barContext")
        time.sleep(1.3)
        for pos in [27,77,130,w-80]:
            click(pos,right=True);check()
        click(w-35,right=True);check("notifications");key("Escape");check()
        click(x);check()
        click(130);check("File")
        menu();shot("menu")
        key("Escape");check()
        desk("click",x=x,y=15,hold=["ctrl"]);check("barContext")
        click(15,320);check()
        menu();click(x+50,46);check("barEditor")
        key("Escape");check()
        menu();desk("move",x=x+54,y=101);shot("spacing")
        key("Right");key("Return");check()
        assert prefs()["bar.pitch"]=="26"
        menu()
        for _ in range(4):key("Down")
        key("Right");key("Down");key("Down");key("Return")
        check()
        assert prefs()["bar.padding"]=="16"
        for y,k in [(123,"bar.padding"),(101,"bar.pitch")]:
            menu();desk("move",x=x+50,y=y)
            key("Right");key("Down");key("Return")
            check()
            assert k not in prefs()
        menu();click(x+50,145);check()
        assert not prefs()["bar_background"]
        menu();click(x+50,145);check()
        menu();click(x+50,167);check()
        assert prefs()["bar.stats"]=="1"
        click(w-2,right=True);check("barContext")
        key("Up");key("Return");check(pane="menubar");shot("settings")
        if scale==1:
            menu();click(x+48,68);check(pane="extensions");shot("extensions")
            click(968,292);check("extensionAsk")
            key("Escape");check()
            click(968,292);check("extensionAsk");time.sleep(1.2);shot("consent")
            click(846,563);check();time.sleep(2)
            menu();shot("installed")
            click(x+60,200);check()
            assert "!extension:org.pacific.temperature" in prefs()["bar.items"]
            menu();click(x+60,200);check()
            assert "!extension:" not in prefs()["bar.items"]
        assert "Traceback" not in desk.logs(),desk.logs()
        print(scale,"blank bar, item boundaries, keyboard, visibility, spacing and settings passed",flush=True)
