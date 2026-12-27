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
    band=(300,85,1000,130)          # the title bar beside the search field
    if mode=="hidden":
        assert blue(before,band)<20
        return
    def button(image):
        mask=Image.new("L",(band[2]-band[0],band[3]-band[1]))
        mask.putdata([int(b>170 and g<145 and r<60) for r,g,b in image.crop(band).get_flattened_data()])
        left,top,right,bottom=mask.getbbox()
        assert right-left>120 and bottom-top==(21 if compact else 26),(mode,mask.getbbox())
        assert all(not mask.getpixel((i,j)) for i in (left,right-1) for j in (top,bottom-1))
        return band[0]+left,band[1]+top,band[0]+right,band[1]+bottom
    place=button(before)
    x,y=(place[0]+place[2])//2,(place[1]+place[3])//2
    middle=560 if compact else 672          # of the window, or of the page beside the sidebar that reaches to the top
    assert abs(x-middle)<=2,(mode,"not in the middle",place)
    desk("move",x=x,y=y)
    hover=shot("hover")
    assert button(hover)==place and before.crop(place).tobytes()!=hover.crop(place).tobytes()
    desk("move",x=783,y=281)
    assert shot("away").crop(place).tobytes()==before.crop(place).tobytes()
    desk("click",x=215,y=491 if compact else 512)
    assert blue(shot("appearance"),band)<20
    desk("click",x=215,y=238 if compact else 261)
    assert blue(shot("wifi"),band)>250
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
