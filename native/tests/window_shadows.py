"""python3 -IB native/tests/window_shadows.py Desktop Native/native evidence"""
from pathlib import Path
import sys
from PIL import Image, ImageStat

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)

def shot(name):
    path=out/f"{scale}x-{name}.png"
    desk("wait",seconds=2,quiet=.35)
    desk("look",path=str(path),cursor=False)
    with Image.open(path) as image:return image.convert("RGB")

def shade(image,x,y,w,h):
    box=tuple(i*scale for i in (x,y,x+w,y+h))
    total=lambda im:sum(ImageStat.Stat(im.crop(box)).sum)
    return round(1-total(image)/total(wall),3)

for scale in (1,2):
    with NativeSandbox(Path(sys.argv[2]).resolve(),width=1280*scale,height=860*scale,scale=scale,dark=scale==2,
                       settings={"titleBarTheme":"GrayAcrylic","dock_hide":1,"reduceMotion":1}) as desk:
        wall=shot("wall")
        desk.app("pictures")
        front=shot("pictures")
        desk.app("calculator")
        behind=shot("inactive")
        # Pictures is centered in the work area at (100,95), 1080 by 700.
        # Calculator opens over the left edge. Sample the exposed right edge in both shots.
        side=shade(front,1181,150,1,350)
        inactive=shade(behind,1181,150,1,350)
        top=shade(front,300,93,600,1)
        bottom=[shade(front,300,795+i,600,1) for i in (1,6,12,24,40)]
        print(scale,side,inactive,top,bottom,flush=True)
        assert 0.03<inactive<side<0.25
        assert 0<top<side<bottom[0]<0.30
        assert all(a>b for a,b in zip(bottom,bottom[1:])) and abs(bottom[-1])<.01
        logs=desk.logs()
        assert "Pacific-Native is running." in logs and "Traceback" not in logs,logs
