"""python3 -IB native/tests/stickies.py /path/to/Desktop Native/native evidence"""
from pathlib import Path
import plistlib,sys,time
import numpy as np
from PIL import Image

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)
swatches=(0xfeeb3d,0x81e9fb,0x86f26f,0xffa5a5,0x95b0fb,0xd9d9d9)

def check(desk,mode):
    def shot(name):
        desk("wait",seconds=2,quiet=.3)
        path=out/f"{mode}-{name}.png"
        desk("look",path=str(path),scale=1,cursor=False)
        with Image.open(path) as image:return np.asarray(image.convert("RGB"),dtype=int)
    def key(keys):desk("key",keys=keys)
    def menu():desk("click",x=518,y=259,button="right")
    def saved(color,glass=True):
        path=desk.home/".local/share/pacific-native/Preferences/org.pacific.stickies.plist"
        for _ in range(40):
            time.sleep(.05)
            if path.exists():
                v=plistlib.loads(path.read_bytes())["values"]
                note=v["note."+v["order"][-1]]
                if note["color"]==color and note["translucent"]==glass:return
        raise AssertionError((mode,color,glass))
    compact=mode!="standard"
    key("super+f");desk("type",text="Appearance");key("Return")
    source=shot("source")
    desk.app("stickies")
    key("super+2")
    desk("drag",x=166,y=85 if compact else 75,to_x=555,to_y=200,seconds=.4)
    frame=shot("blue")
    saved("blue")
    # A patch across the illustration and its labels must keep broad changes in
    # color, but suppress sharp edges. Flat fills and raw alpha both fail.
    region=np.s_[245:353,485:668]
    area=frame[region]
    def edges(pixels):return np.abs(np.diff(pixels,axis=1)).max()
    if mode=="solid":
        assert np.all(area==(173,244,255))
        return
    assert edges(source[region])>40 and edges(area)<12 and np.ptp(area[:,:,0])>12,(mode,edges(area),np.ptp(area[:,:,0]))
    assert area[:,:,2].mean()>area[:,:,0].mean()+20
    menu()
    palette=shot("palette")[265:303,525:763]
    for i,rgb in enumerate(swatches):
        c=list(rgb.to_bytes(3,"big"))
        assert (np.abs(palette[:,i*40:i*40+38]-c).max(axis=2)<5).sum()>250,(mode,i)
    desk("click",x=624,y=283)
    saved("green")
    menu()
    desk("click",x=598,y=466)
    saved("green",False)
    assert np.all(shot("opaque")[region]==(178,255,161))
    menu()
    key("Right");key("Right");key("Return")
    saved("blue",False)
    desk("click",x=287,y=14)
    key("Left");key("Return")
    saved("gray",False)
    key("super+4")
    saved("pink",False)
    menu();key("Escape")
    desk("type",text="A short note")
    key("super+q");time.sleep(.8)
    desk.app("stickies")
    saved("pink",False)
    assert np.all(shot("reopened")[region]==(255,199,199))

for mode,scale in [("minimal",1),("standard",2),("solid",1)]:
    settings={"loginApps":"settings","dock_hide":1,"aiNoWeekly":1,"reduceMotion":1,"contrast":int(mode=="minimal"),
              "titleBarTheme":"Standard" if mode=="standard" else "Minimal","reduceTransparency":int(mode=="solid")}
    with NativeSandbox(Path(sys.argv[2]).resolve(),width=1120*scale,height=800*scale,scale=scale,dark=mode=="standard",settings=settings) as desk:
        try:check(desk,mode)
        finally:
            logs=desk.logs()
            assert "Pacific-Native is running." in logs and "Traceback" not in logs,logs
        print("Stickies passed",mode,scale,flush=True)
