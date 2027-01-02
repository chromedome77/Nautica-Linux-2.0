"""python3 -IB native/tests/activity_appearance.py Desktop extracted/usr/lib/pacific-native evidence"""
from pathlib import Path
from PIL import Image
import json,sys,time

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3])
out.mkdir(exist_ok=True,parents=True)
settings=dict(reduceMotion=1,aiNoWeekly=1,logoStill=1,titleBarTheme="GrayAcrylic",dockEdge="Left",accent="slate",
              **{"frame.GrayAcrylic.acrylic":80,"frame.GrayAcrylic.color":"Gray"})

for width,dark,left,w in [(1280,True,524,68),(1024,False,466,57)]:
    with NativeSandbox(sys.argv[2],width,800,dark=dark,samples=False,settings=settings) as desk:
        def shot(label,overlay="none"):
            desk("wait",seconds=2,quiet=.2)
            nav=json.loads((desk.run/"pacific-pilot/navigation").read_bytes())
            assert (nav["app"],nav["overlay"])==("activity",overlay),nav
            path=out/f"{width}-{label}.png"
            desk("look",path=str(path),cursor=False)
            with Image.open(path) as im:return im.convert("RGB").getpixel
        def inset(pixel,i):
            x=left+i*w
            track=pixel((left+20,151))
            for d in (0,1):
                for pt in [(x+12,150+d),(x+12,175-d),(x+d,163),(x+w-1-d,163)]:
                    assert pixel(pt)==track,(width,i,pt,pixel(pt),track)
            assert pixel((x+12,152))!=track and pixel((x+12,153))!=track
        time.sleep(1)
        desk.app("activity")
        desk("move",x=98,y=622)
        inset(shot("cpu"),0)
        desk("click",x=left+6*w-1,y=163)
        inset(shot("gpu"),5)
        desk("key",keys="super+3")
        table=shot("energy")
        inset(table,2)
        header=table((left-331,201))
        for y,name in [(263,"activityItem"),(201,"activityColumns")]:
            desk("click",x=306,y=y,button="right")
            desk("move",x=386,y=y+14)
            menu=shot(name,name)
            assert menu((318,y+40))==header,(name,menu((318,y+40)),header)
            assert menu((318,y+14))!=header
            desk("key",keys="Escape")
        inset(shot("dismissed"),2)
        logs=desk.logs()
        assert "Traceback" not in logs and "Pacific-Native is running." in logs,logs
        print(width,"tab insets, edge click, shortcut, process and column menus, hover and Escape passed",flush=True)
