"""python3 -IB native/tests/quick_pictures.py /path/to/Desktop [Native checkout]"""
from pathlib import Path
import sys,tempfile,time
from PIL import Image

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

root=Path(sys.argv[2]).resolve() if len(sys.argv)>2 else Path(__file__).resolve().parents[2]

def check(desk,shot,borderless):
    docs=desk.home/".local/share/pacific-native/Documents"
    docs.mkdir(exist_ok=True)
    colors=[(33,85,175),(37,166,124),(215,83,38)]
    sizes=[(270,480),(640,360),(420,420)]
    for name,size,color in zip(("Alpine.jpg","Cove.png","Zenith.png"),sizes,colors):
        Image.new("RGB",size,color).save(docs/name)
    (docs/"Detail.txt").write_text("This text must be skipped.")

    def expect(n):
        # 1200 × 800 desktop, 920 × 656 maximum panel. The framed viewer has a 31 pt title and 5 pt rim.
        w,h=([(369,656),(920,518),(656,656)] if borderless else [(349,620),(910,512),(620,620)])[n]
        x,y=(1200-w)//2,(800-h)//2+(0 if borderless else 13)
        bottom=y+h
        points=[(600,y+2),(600,bottom-3),(x+2,410),(x+w-3,410)]
        outside=[(600,y-3),(600,bottom+2),(x-3,410),(x+w+2,410)]
        desk("move",x=600,y=400,seconds=.2)
        def matches(point):
            return sum(abs(a-b) for a,b in zip(image.getpixel(point),colors[n]))<12
        until=time.monotonic()+5
        while time.monotonic()<until:
            desk("look",path=str(shot),scale=1,cursor=False)
            with Image.open(shot) as frame:
                image=frame.convert("RGB")
            if all(map(matches,points)) and not any(map(matches,outside)):
                # The counter disappears with the pointer away from the bottom edge.
                if matches((600,bottom-30)):return bottom-30
            time.sleep(.15)
        raise AssertionError((n,[(p,image.getpixel(p)) for p in points+outside]))

    time.sleep(1)
    desk("key",keys="super+shift+o")
    desk("key",keys="super+r")
    time.sleep(.7)
    desk("click",x=481,y=233)
    desk("key",keys="space")
    desk("wait")
    controls=expect(1)
    desk("move",x=651,y=controls,seconds=.3)
    desk("click",x=651,y=controls)
    expect(2)
    desk("key",keys="Right")
    desk("key",keys="Left")
    controls=expect(1)
    desk("move",x=549,y=controls,seconds=.3)
    desk("click",x=549,y=controls)
    expect(0)
    desk("key",keys="Escape")
    time.sleep(.35)
    desk("key",keys="space")
    expect(0)
    assert (docs/"Detail.txt").read_text()=="This text must be skipped."

with tempfile.TemporaryDirectory() as out:
    for scale,borderless in ((1,False),(2,False),(2,True)):
        settings={"reduceMotion":1,"titleBarTheme":"GrayAcrylic" if scale==2 else "Standard","frame.borderless":int(borderless)}
        with NativeSandbox(root,1200*scale,800*scale,dark=scale==2,scale=scale,settings=settings) as desk:
            check(desk,Path(out)/"image.png",borderless)
            logs=desk.logs()
            assert "Pacific-Native is running." in logs and "Traceback" not in logs
            print(f"Quick Look at {scale}× (borderless={borderless}) passed.")
