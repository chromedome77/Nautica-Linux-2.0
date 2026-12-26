"""python3 -IB native/tests/icon_drag.py /path/to/Desktop Native/native evidence"""
from pathlib import Path
from PIL import Image
import sys,time,plistlib
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]);out.mkdir(exist_ok=True)
with NativeSandbox(Path(sys.argv[2]),width=1200,height=840,dark=True,settings={"titleBarTheme":"GrayAcrylic","icon.letters":"Paper","icon.finder":"folder-metal-graphite","reduceMotion":1}) as desk:
    def shot(name):
        time.sleep(.45)
        desk("look",path=str(out/(name+".png")),cursor=False)
        with Image.open(out/(name+".png")) as image:return image.crop((360,170,400,210)).tobytes()
    def click(x,y):desk("click",x=x,y=y)
    def key(name):desk("key",keys=name)
    try:
        key("super+space")
        desk("type",text="Icon Studio")
        key("Return")
        before=shot("studio")
        desk("drag",x=639,y=192,to_x=380,to_y=192,seconds=.5)
        change=shot("copied")
        assert before!=change
        key("super+z");assert shot("undo")==before
        key("super+shift+z");assert shot("redo")==change
        click(1065,793);shot("apply")
        path=desk.home/".local/share/pacific-native/Preferences/org.pacific.appearance.plist"
        assert plistlib.loads(path.read_bytes())["values"]["icon.finder"]=="letter:Paper:terminal"
        click(1000,192)
        shot("library")
        desk("type",text="terminal")
        key("Return");click(1065,793);shot("other")
        assert "terminal" in plistlib.loads(path.read_bytes())["values"]["icon.finder"]
        desk("drag",x=767,y=192,to_x=470,to_y=720,seconds=.5)
        click(1065,793);shot("dock")
        assert plistlib.loads(path.read_bytes())["values"]["icon.finder"]=="letter:Paper:pictures"
        print("Icon drag, Undo and Redo, All Icons, sample Dock and persistence passed.")
    finally:
        logs=desk.logs()
        assert "Pacific-Native is running." in logs and "Traceback" not in logs,logs
