"""python3 -IB native/tests/settings_modules.py Desktop Native evidence"""
import json
import os
from pathlib import Path
import plistlib
import sys
import time

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

proof=Path(sys.argv[3]).resolve()
proof.mkdir(parents=True,exist_ok=True)
os.environ["PACIFIC_PILOT_VIEW"]="0"
with NativeSandbox(Path(sys.argv[2]),width=2320,height=1580,scale=2,dark=True,
                   settings=dict(titleBarTheme="GrayAcrylic",reduceMotion=1,aiNoWeekly=1)) as desk:
    services=desk.home/".local/share/pacific-native/Preferences/org.pacific.services.plist"
    def click(x,y):
        desk("click",x=x,y=y)
        time.sleep(.45)
    def saved(key,expected):
        until=time.monotonic()+5
        while True:
            values=plistlib.loads(services.read_bytes())["values"]
            if values.get(key)==expected:return
            assert time.monotonic()<until,(key,values.get(key),expected)
            time.sleep(.1)
    def shot(name):
        desk("wait",seconds=2,quiet=.25)
        desk("look",path=str(proof/(name+".png")),cursor=False)
    desk.app("settings")
    time.sleep(1)
    click(938,693)
    click(982,259)
    saved("hiddenPanes",["wifi"])
    shot("customize")
    desk("key",keys="super+f")
    desk("type",text="Wi-Fi")
    time.sleep(.4)
    shot("hidden-search")
    desk("key",keys="Escape")
    time.sleep(.4)
    click(477,135)
    saved("hiddenPanes",[])
    click(970,134)
    assert json.loads((desk.run/"pacific-pilot/navigation").read_bytes())["pane"]=="general"
    click(505,227)
    time.sleep(.7)
    click(956,245)
    click(983,289)
    saved("hidePartitions",True)
    click(983,329)
    saved("hideBootUSB",True)
    shot("both-off")
    click(983,329)
    saved("hideBootUSB",False)
    shot("usb-only")
    click(983,289)
    saved("hidePartitions",False)
    click(956,245)
    shot("restored")
    assert "Traceback" not in desk.logs()
    print("Page visibility, Show All Pages, independent Storage tools and saved preferences passed.")
