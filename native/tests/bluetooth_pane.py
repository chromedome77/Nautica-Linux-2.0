"""python3 -IB native/tests/bluetooth_pane.py Desktop Native/native evidence"""
import json,sys,time
from pathlib import Path
from PIL import Image
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)

def shot(name):
    time.sleep(.4)
    state=json.loads((desk.run/"pacific-pilot/navigation").read_text())
    assert state["pane"]=="bluetooth",state
    path=out/(theme+"-"+name+".png")
    desk("look",path=str(path),cursor=False)
    with Image.open(path) as image:return image.convert("RGB")

def blue(image,x,y):
    r,g,b=image.getpixel((x,y))
    return b>r+100

for theme,w,h,dark in [("GrayAcrylic",1280,840,False),("Standard",930,630,True)]:
    with NativeSandbox(Path(sys.argv[2]).resolve(),width=w,height=h,dark=dark,settings=dict(
        titleBarTheme=theme,reduceMotion=1,aiNoWeekly=1,logoStill=1,do_not_disturb=1,loginApps="settings")) as desk:
        assert desk.env["PACIFIC_SAMPLES"]==desk.env["PACIFIC_TEST"]=="1"
        desk("key",keys="super+space")
        time.sleep(.3)
        desk("type",text=":s bluetooth")
        desk("key",keys="Return")
        initial=shot("initial")
        time.sleep(1.5)
        result=shot("nearby")
        box=(512,446,542,473) if not dark else (329,390,365,423)
        assert initial.crop(box).tobytes()!=result.crop(box).tobytes()
        if not dark:
            assert not blue(result,989,410)
            desk("click",x=1018,y=411)
            assert blue(shot("stop"),989,410)
            desk("click",x=1018,y=411)
            assert not blue(shot("restart"),989,410)
            time.sleep(1.55)
            desk("click",x=1034,y=460)
            paired=shot("paired")
            assert blue(paired,989,471)
            desk("click",x=1044,y=172)
            assert json.loads((desk.run/"pacific-pilot/navigation").read_text())["pane"]=="bluetooth"
            confirm=shot("confirm")
            desk("key",keys="Escape")
            assert blue(shot("cancel"),1028,172)
        assert "Traceback" not in desk.logs()
        print(theme,"passed")
