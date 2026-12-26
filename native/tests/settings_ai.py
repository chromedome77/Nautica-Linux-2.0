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
    def blue(image,area=(815,91,972,125)):
        return sum(b>170 and g<145 and r<60 for r,g,b in image.crop(area).get_flattened_data())
    compact=mode!="standard"
    x,y=(842,100) if compact else (946,111)
    target=(750,118,843,142) if compact else (815,99,915,123)
    before=shot("idle")
    if mode=="hidden":
        assert blue(before)<20
        return
    def circle(image):
        diameter=22 if compact else 28
        mask=Image.new("L",(40,30))
        mask.putdata([int(b>170 and g<145 and r<60) for r,g,b in image.crop((x-20,y-15,x+20,y+15)).get_flattened_data()])
        left,top,right,bottom=mask.getbbox()
        assert right-left==bottom-top==diameter,(mode,mask.getbbox())
        assert all(not mask.getpixel((i,j)) for i in (left,right-1) for j in (top,bottom-1))
    circle(before)
    desk("move",x=x,y=y)
    hover=shot("hover")
    circle(hover)
    assert before.crop(target).tobytes()!=hover.crop(target).tobytes()
    desk("move",x=783,y=281)
    assert shot("away").crop(target).tobytes()==before.crop(target).tobytes()
    desk("click",x=215,y=491 if compact else 512)
    assert blue(shot("appearance"))<20
    desk("click",x=215,y=238 if compact else 261)
    assert blue(shot("wifi"))>250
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
