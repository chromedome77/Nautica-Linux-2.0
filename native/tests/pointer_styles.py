"""python3 -IB native/tests/pointer_styles.py Desktop native evidence

Settings → Mouse & Trackpad changes the pointer at once."""
from pathlib import Path
import sys,time
from PIL import Image
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)
with NativeSandbox(Path(sys.argv[2]).resolve(),width=1280,height=840,dark=True,settings=dict(reduceMotion=1,aiNoWeekly=1,do_not_disturb=1,logoStill=1)) as desk:
    def shot(name,cursor=True):
        time.sleep(.5)
        path=out/(name+".png")
        desk("look",path=str(path),cursor=cursor)
        return Image.open(path).convert("RGB")
    time.sleep(2)
    desk("key",keys="super+space")
    time.sleep(.5)
    desk("type",text="Pointer style")
    time.sleep(.6)
    desk("key",keys="Return")
    time.sleep(1.2)
    shot("settings")
    if len(sys.argv)>4:sys.exit()
    seen=[]
    for name,x in (("Classic",692),("White",788),("Graphite",884),("Blue",980)):
        desk("click",x=x,y=448)
        desk("move",x=700,y=700)
        seen.append(shot(name).crop((690,690,730,730)).tobytes())
    assert len(set(seen))==4
    print("Four pointer styles, each at once, passed")
