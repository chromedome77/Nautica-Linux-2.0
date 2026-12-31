"""python3 -IB native/tests/menu_appearance.py Desktop /path/to/usr/lib/pacific-native evidence"""
from pathlib import Path
import json,sys
from PIL import Image

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3])
out.mkdir(exist_ok=True,parents=True)


def check(scale,dark,design,paper,**options):
    name=design["look"].lower().replace(" ","-")
    settings=dict(reduceMotion=1,aiNoWeekly=1,logoStill=1,dock_size=38,dockEdge="Left",accent="slate",
                  titleBarTheme="GrayAcrylic",paper=paper,dockDesign=json.dumps(dict(
                      border=True,opacity=40,radius=20,rgb=0xd8dbde,texture="",**design)),
                  **{"frame.GrayAcrylic.acrylic":"80","frame.GrayAcrylic.color":"Gray"},**options)
    with NativeSandbox(sys.argv[2],1160*scale,760*scale,scale=scale,dark=dark,settings=settings,samples=False) as desk:
        def key(k):desk("key",keys=k)
        def click(x,y):desk("click",x=x,y=y,button="right")
        def shot(label,overlay):
            desk("wait",seconds=2,quiet=.35)
            state=json.loads((desk.run/"pacific-pilot/navigation").read_bytes())
            assert (state["app"],state["overlay"])==("files",overlay),state
            path=out/f"{name}-{scale}-{label}.png"
            desk("look",path=str(path),cursor=False)
            with Image.open(path) as im:return im.convert("RGB")
        def pixel(im,x,y):return im.getpixel((x*scale,y*scale))
        def matches(im,x,y,color):
            value=pixel(im,x,y)
            assert max(abs(a-b) for a,b in zip(value,color))<=3,(name,x,y,value,color)
        desk.app("finder")
        key("super+shift+h")
        key("super+2")
        home=shot("home","none")
        frame=pixel(home,407,118)
        click(30,350) # Terminal
        dock=shot("dock","dockItem")
        expected=pixel(home,10,326) if name=="custom" else frame
        matches(dock,69,335,expected)
        for k in ("Down","Down","Right"):key(k)
        child=shot("options","dockItem")
        matches(child,215,361,expected)
        assert abs(pixel(child,72,349)[1]-expected[1])>24
        key("Escape")
        key("Escape")
        click(30,456)
        matches(shot("divider","dockBar"),70,422,expected)
        key("Escape")
        click(490,426)
        matches(shot("finder","item"),500,442,frame)
        desk("move",x=560,y=608)
        matches(shot("view","item"),710,623,frame)
        key("Escape")
        click(202,231)
        matches(shot("sidebar","sidebarRow"),215,250,frame)
        key("Escape")
        matches(shot("dismissed","none"),500,442,pixel(home,500,442))
        log=desk.logs()
        assert "Traceback" not in log and "Pacific-Native is running." in log,log
        print(name,scale,"Dock",expected,"Finder",frame,"submenus, highlight and Escape passed",flush=True)


check(1,True,dict(look="Custom"),"#505050")
check(2,False,dict(look="Match Windows"),"#C0C0C0")
