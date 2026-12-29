"""python3 -IB native/tests/quick_pictures.py /path/to/Desktop [Native checkout]"""
from pathlib import Path
import sys,tempfile,time
from PIL import Image

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

root=Path(sys.argv[2]).resolve() if len(sys.argv)>2 else Path(__file__).resolve().parents[2]

def check(desk,shot):
    docs=desk.home/".local/share/pacific-native/Documents"
    docs.mkdir(exist_ok=True)
    colors=[(33,85,175),(37,166,124),(215,83,38)]
    for name,color in zip(("Alpine.jpg","Cove.png","Zenith.png"),colors):
        Image.new("RGB",(420,290),color).save(docs/name)
    (docs/"Detail.txt").write_text("This text must be skipped.")

    def expect(n):
        until=time.monotonic()+5
        while time.monotonic()<until:
            desk("look",path=str(shot),scale=1,cursor=False)
            with Image.open(shot) as image:
                rgb=image.convert("RGB").getpixel((600,400))
            if sum(abs(a-b) for a,b in zip(rgb,colors[n]))<12:return
            time.sleep(.15)
        raise AssertionError((n,rgb))

    desk("key",keys="super+shift+o")
    desk("key",keys="super+r")
    time.sleep(.7)
    desk("click",x=481,y=233)
    desk("key",keys="space")
    expect(1)
    desk("move",x=651,y=705,seconds=.3)
    desk("click",x=651,y=705)
    expect(2)
    desk("key",keys="Right")
    desk("key",keys="Left")
    expect(1)
    desk("click",x=549,y=705)
    expect(0)
    desk("key",keys="Escape")
    time.sleep(.35)
    desk("key",keys="space")
    expect(0)
    assert (docs/"Detail.txt").read_text()=="This text must be skipped."

with tempfile.TemporaryDirectory() as out:
    for scale in (1,2):
        settings={"reduceMotion":1,"titleBarTheme":"GrayAcrylic" if scale==2 else "Standard","frame.borderless":int(scale==2)}
        with NativeSandbox(root,1200*scale,800*scale,dark=scale==2,scale=scale,settings=settings) as desk:
            check(desk,Path(out)/"image.png")
            logs=desk.logs()
            assert "Pacific-Native is running." in logs and "Traceback" not in logs
            print(f"Quick Look at {scale}× passed.")
