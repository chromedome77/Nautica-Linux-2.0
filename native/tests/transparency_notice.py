"""python3 -IB native/tests/transparency_notice.py /path/to/Desktop Native/native evidence"""
from pathlib import Path
import plistlib
import sys
import time
from PIL import Image

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)
for name,contrast,reduce,acrylic,dark in [("contrast",1,0,100,True),("reduce",0,1,100,False),("both",1,1,100,True),("opaque",1,1,0,True)]:
    settings={"loginApps":"settings","dock_hide":1,"titleBarTheme":"Minimal","contrast":contrast,"reduceTransparency":reduce,
              "frame.Minimal.acrylic":acrylic,"frame.Minimal.color":"Ocean","frame.Minimal.shade":5}
    with NativeSandbox(Path(sys.argv[2]).resolve(),width=1120,height=800,dark=dark,settings=settings) as desk:
        def values():
            return plistlib.loads((desk.home/".local/share/pacific-native/Preferences/org.pacific.appearance.plist").read_bytes())["values"]
        def look(state):
            desk("wait",seconds=2,quiet=.3)
            path=out/f"{name}-{state}.png"
            desk("look",path=str(path),cursor=False)
            with Image.open(path) as image:
                image=image.convert("RGB")
                bar=image.crop((400,92,800,108)).getextrema()
                pixel=image.getpixel((880,693))
                return bar,pixel[2]>220 and pixel[0]<60
        desk("click",x=216,y=414)
        look("top")
        desk("scroll",x=790,y=615,clicks=4)
        solid,button=look("before")
        assert all(hi-lo<=2 for lo,hi in solid),(name,"the frame should be solid",solid)
        assert button==(acrylic>0),(name,"notice",button)
        if acrylic:
            saved=values()
            desk("click",x=908,y=701)
            end=time.monotonic()+4
            while values().get("contrast") or values().get("reduceTransparency"):
                assert time.monotonic()<end,values()
                time.sleep(.05)
            drop=lambda d:{k:v for k,v in d.items() if k not in ("contrast","reduceTransparency")}
            assert drop(values())==drop(saved),"Turn Off changed another setting"
            desk("move",x=600,y=770)
            clear,button=look("after")
            assert not button and max(abs(a[0]-b[0]) for a,b in zip(solid,clear))>15,(name,"the wallpaper should show and the notice go",solid,clear)
        logs=desk.logs()
        assert "Pacific-Native is running." in logs and "Traceback" not in logs,logs
        print(name,"passed",flush=True)
