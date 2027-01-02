"""python3 -IB native/tests/about_stack.py Desktop Native evidence"""
from pathlib import Path
import sys,time
from PIL import Image

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox
out=Path(sys.argv[3])
out.mkdir(parents=True,exist_ok=True)


def check(desk,mode,scale):
    def shot(label):
        path=out/f"{mode}-{label}.png"
        desk("look",path=str(path),cursor=False)
        return Image.open(path).convert("RGB")
    def extent(image):
        # The four blue tiles share a center line in the diagram.
        x=523*scale
        rows=[y for y in range(180*scale,410*scale)
              if any(b>150 and b-r>45 for r,g,b in image.crop((x-12,y,x+12,y+1)).get_flattened_data())]
        return (max(rows)-min(rows))//scale
    def click(x,y):desk("click",x=x,y=y)
    def key(keys):desk("key",keys=keys)
    click(215,491)
    key("super+f")
    desk("type",text="About")
    key("Return")
    start=extent(shot("opening"))
    time.sleep(.12)
    middle=extent(shot("middle"))
    time.sleep(.85)
    end=extent(shot("about"))
    assert 195<=end<=210,end
    if mode=="motion":assert start<middle<=end,(start,middle,end)
    else:assert start==middle==end,(start,middle,end)
    click(26,14);key("Down");key("Return")
    time.sleep(.36)
    small=shot("summary")
    r,g,b=small.getpixel((652*scale,663*scale))
    assert b>185 and r<90,(r,g,b)
    click(700,668)
    time.sleep(.65)
    assert extent(shot("details"))==end
    print(mode,scale,"stack height at entry, mid-animation and settled",start,middle,end)


for mode,scale in [("motion",1),("reduced",2),("lowPower",1)]:
    settings={"loginApps":"settings","dock_hide":1,"titleBarTheme":"GrayAcrylic","reduceMotion":int(mode=="reduced"),
              "lowPower":int(mode=="lowPower")}
    with NativeSandbox(Path(sys.argv[2]),width=1120*scale,height=800*scale,dark=mode=="reduced",scale=scale,settings=settings) as desk:
        try:check(desk,mode,scale)
        finally:
            logs=desk.logs()
            assert "Pacific-Native is running." in logs and "Traceback" not in logs,logs
