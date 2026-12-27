"""python3 -IB native/tests/settings_ai.py /path/to/Desktop Native/native evidence"""
from pathlib import Path
import sys
from PIL import Image

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox


def check(desk,mode):
    def shot(name):
        desk("wait",seconds=2,quiet=.25)
        path=out/(mode+"-"+name+".png")
        desk("look",path=str(path),cursor=False)
        with Image.open(path) as image:
            return image.convert("RGB")
    def blue(image,area):
        return sum(b>170 and g<145 and r<60 for r,g,b in image.crop(area).get_flattened_data())
    compact=mode!="standard"
    before=shot("idle")
    middle=560 if compact else 672
    band=(middle-50,85,middle+50,130)
    def pill(image):
        mask=Image.new("L",(100,45))
        mask.putdata([int(max(rgb)<12) for rgb in image.crop(band).get_flattened_data()])
        return mask.getbbox()
    if mode=="hidden":
        assert not pill(before)
        return
    left,top,right,bottom=pill(before)
    assert 68<=right-left<=78 and 17<=bottom-top<=19,(mode,pill(before))
    place=(band[0]+left,band[1]+top,band[0]+right,band[1]+bottom)
    x,y=(place[0]+place[2])//2,(place[1]+place[3])//2
    assert abs(x-middle)<=2 and abs(y-(100 if compact else 111))<=1,(mode,place)
    text=[j for j in range(y-7,y+8) for i in range(x-28,x+28) if min(before.getpixel((i,j)))>175]
    assert len(text)>80 and abs((min(text)+max(text))/2-y)<=1,(mode,text)
    assert all(max(before.getpixel((i,j)))>12 for i in (place[0],place[2]-1) for j in (place[1],place[3]-1))
    desk("move",x=x,y=y)
    hover=shot("hover")
    assert 25<max(hover.getpixel((x-31,y)))<50
    desk("move",x=783,y=281)
    assert shot("away").crop(place).tobytes()==before.crop(place).tobytes()
    desk("click",x=215,y=414 if compact else 423)
    assert not pill(shot("appearance"))
    desk("click",x=215,y=230 if compact else 240)
    assert pill(shot("wifi"))==pill(before)
    desk("click",x=x,y=y)
    setup=shot("setup")
    # With no provider, the setup sheet opens on the first of three steps.
    first=(305,234,473,237)
    assert blue(setup,first)>480
    desk("key",keys="Escape")
    assert blue(shot("dismissed"),first)<100


out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)
for mode in ("standard","acrylic","hidden"):
    settings={"loginApps":"settings","dock_hide":1,"aiModel":"none","aiPrivate":1,
              "titleBarTheme":"Standard" if mode=="standard" else "GrayAcrylic"}
    if mode=="hidden":settings["frame.tools.settings"]="!Ask AI|Back|Forward|Search"
    with NativeSandbox(Path(sys.argv[2]).resolve(),width=1120,height=800,dark=mode!="standard",settings=settings) as desk:
        check(desk,mode)
        logs=desk.logs()
        assert "Pacific-Native is running." in logs and "Traceback" not in logs,logs
        print("Settings AI button passed:",mode)
