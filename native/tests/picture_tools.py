"""python3 -IB native/tests/picture_tools.py Desktop Native/native evidence"""
from pathlib import Path
import hashlib,json,sys,time
from PIL import Image
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

native=Path(sys.argv[2]).resolve()
out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)

def shot(name):
    time.sleep(.5)
    path=out/(name+".png")
    desk("look",path=str(path),cursor=False)
    with Image.open(path) as im:return im.convert("RGB")

def app():return json.loads((desk.run/"pacific-pilot/navigation").read_text())["app"]
def fingerprint(path):return hashlib.sha256(path.read_bytes()).digest()

for theme,action,x,y in [("Standard","adjust",942,111),("GrayAcrylic","crop",1045,100),("GrayAcrylic","rotate",1075,100)]:
    with NativeSandbox(native,width=1280,height=840,dark=False,settings=dict(
        titleBarTheme=theme,reduceMotion=1,aiNoWeekly=1,do_not_disturb=1,logoStill=1)) as desk:
        desk("key",keys="super+space")
        time.sleep(.3)
        desk("type",text="Pictures")
        desk("key",keys="Return")
        time.sleep(.8)
        assert app()=="pictures"
        pictures=desk.home/".local/share/pacific-native/Pictures"
        def copies():return list(pictures.glob("* Edited*.png"))
        desk("click",x=430,y=196)
        image=shot(theme)
        left,top=(329,137) if theme=="Standard" else (334,116)
        assert sum(image.getpixel((left+10,top+10)))-sum(image.getpixel((left,top)))>35
        assert not copies()
        desk("click",x=x,y=y)
        time.sleep(1.4)
        edited=shot(action)
        assert app()=="preview",(theme,action,app())
        if action=="rotate":
            # A portrait canvas with Save enabled only after the turn.
            assert sum(b>r+140 for r,g,b in (edited.getpixel((x,y)) for x in range(934,1040) for y in range(732,758)))>1000
        else:
            assert (edited.getpixel((1078,188))[0]>248)==(action=="adjust")
            assert (edited.getpixel((1170,184))[0]>248)==(action=="crop")
        assert len(copies())==1 and copies()[0].stem=="Nautica OS Light Edited",copies()
        assert fingerprint(copies()[0])==fingerprint(native.parent/"assets/LumenOS-Wallpaper-Light.png")
        assert "Traceback" not in desk.logs()
        print(theme,action,"passed")
