"""python3 -IB native/tests/control_center.py Desktop Native evidence"""
import os,sys,time,wave
from pathlib import Path
import numpy as np
from PIL import Image

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)
os.environ["PACIFIC_PILOT_VIEW"]="0"
prefs=dict(titleBarTheme="GrayAcrylic",clock_day=0,clock_date=0,clock_24h=1,reduceMotion=1)
with NativeSandbox(Path(sys.argv[2]),width=1280,height=800,dark=False,settings=prefs) as d:
    music=d.home/".local/share/pacific-native/Music"
    music.mkdir(exist_ok=True)
    for title in ("A long track name that will be truncated","Beacon"):
        with wave.open(str(music/(title+".wav")),"wb") as f:
            f.setparams((1,2,16000,0,"NONE","NONE"))
            f.writeframes(bytes(16000*2*60))

    def click(x,y):
        d("click",x=x,y=y)
        d("wait",seconds=1,quiet=.3)
    def shot(name):
        d("move",x=700,y=550)
        time.sleep(.6)
        path=out/(name+".png")
        d("look",path=str(path),scale=1,cursor=False)
        with Image.open(path) as image:return np.asarray(image.convert("L"),dtype=int)
    def changed(a,b,area):
        return (abs(a[area]-b[area])>60).sum()

    title=np.s_[270:287,1029:1163]
    toggle=np.s_[280:296,1200:1218]
    time.sleep(1)
    click(1204,15)
    idle=shot("idle")
    click(1050,288)
    d("key",keys="space")
    time.sleep(1)
    click(1204,15)
    first=shot("playing")
    assert changed(idle,first,title)>100
    click(1209,288)
    assert changed(first,shot("paused"),toggle)>40
    click(1209,288)
    assert changed(first,shot("resumed"),toggle)<20
    click(1239,288)
    assert changed(first,shot("next"),title)>100
    click(1179,288)
    assert changed(first,shot("previous"),title)<30
    click(1050,288)
    assert changed(first,shot("player"),np.s_[323:344,988:1250])>800
    assert "Traceback" not in d.logs() and "Pacific-Native is running." in d.logs()
    print("Control Center opened Player, paused, resumed, changed both tracks and returned to Player.")
