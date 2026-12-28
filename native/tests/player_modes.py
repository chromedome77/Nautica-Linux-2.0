"""python3 -IB native/tests/player_modes.py Desktop Native evidence [scale]"""
from pathlib import Path
import sys,time,subprocess
from PIL import Image

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3])
out.mkdir(parents=True,exist_ok=True)
scale=int(sys.argv[4]) if len(sys.argv)>4 else 1
settings=dict(titleBarTheme="Standard",dock_hide=1,reduceMotion=int(scale==2),aiNoWeekly=1,logoStill=1)

def check(d):
    data=d.home/".local/share/pacific-native"
    def fixture(folder,name,source,*opts):
        (data/folder).mkdir(exist_ok=True)
        subprocess.run(["ffmpeg","-loglevel","error","-nostdin","-f","lavfi","-i",source,*opts,data/folder/name],check=True)
    fixture("Music","Shoreline.wav","anoisesrc=color=pink:amplitude=.6:duration=32")
    fixture("Videos","Color Study.mp4","testsrc2=size=384x216:rate=12:duration=36","-c:v","mpeg4","-q:v","6")
    def shot(name,delay=.6):
        time.sleep(delay)
        image=out/(name+".png")
        d("look",path=str(image),scale=1,cursor=False)
        return Image.open(image).convert("RGB")
    def check_video(im):
        # Sample broad regions. The test pattern has moving bands over its color bars.
        pixels=im.crop((230,270,890,560)).resize((66,29)).get_flattened_data()
        for channel in range(3):
            assert sum(c[channel]>180 and min(c)<55 for c in pixels)>360
    def check_audio(im):
        region=im.crop((150,300,690,420))
        assert sum(1 for r,g,b in region.get_flattened_data() if b>195 and r>55 and g>100)>500
    d.app("player");time.sleep(.64)
    d("key",keys="space")
    check_audio(shot("audio",1.2))
    d("click",x=850,y=286)
    shot("transition",.05)
    check_video(shot("movie",1.2))
    d("key",keys="space")
    check_video(shot("paused"))
    d("key",keys="Right")
    check_video(shot("paused-seek",1.1))
    d("click",x=509,y=653)
    check_audio(shot("return",1.25))
    d("click",x=930,y=650)
    hidden=shot("hidden",.85)
    assert hidden.getpixel((949,350))[2]>hidden.getpixel((949,350))[0]+16
    d("drag",x=1000,y=521,to_x=729,to_y=521,seconds=.4)
    shot("narrow")
    print("Audio levels, switching to video, paused seek, return to audio and hiding the queue passed.",flush=True)

with NativeSandbox(Path(sys.argv[2]),width=1120*scale,height=800*scale,scale=scale,dark=scale==1,settings=settings) as desk:
    try:check(desk)
    finally:
        log=desk.logs()
        print(log[-500:],flush=True)
        assert "Traceback" not in log and "Pacific-Native is running." in log
