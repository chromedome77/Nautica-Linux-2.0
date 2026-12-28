"""python3 -IB native/tests/player_modes.py Desktop Native evidence [scale] [shared]"""
from pathlib import Path
import sys,time,subprocess
from PIL import Image, ImageChops

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3])
out.mkdir(parents=True,exist_ok=True)
scale=int(sys.argv[4]) if len(sys.argv)>4 else 1
shared=sys.argv[5:]==["shared"]
settings=dict(titleBarTheme="Standard",dock_hide=1,reduceMotion=int(scale==2),aiNoWeekly=1,logoStill=1)

def check(d):
    data=d.home if shared else d.home/".local/share/pacific-native"
    def fixture(folder,name,source,*opts):
        (data/folder).mkdir(exist_ok=True)
        subprocess.run(["ffmpeg","-loglevel","error","-nostdin","-f","lavfi","-i",source,*opts,data/folder/name],check=True)
    fixture("Music","Shoreline.mp3" if shared else "Shoreline.wav","anoisesrc=color=pink:amplitude=.6:duration=32")
    fixture("Videos","Color Study.mp4","testsrc2=size=384x216:rate=12:duration=36","-c:v","mpeg4","-q:v","6")
    def shot(name,delay=.6):
        time.sleep(delay)
        image=out/(name+".png")
        d("look",path=str(image),scale=1,cursor=False)
        return Image.open(image).convert("RGB")
    def check_video(im):
        # Sample broad regions. The test pattern has moving bands over its color bars.
        pixels=im.crop((230,160,890,450)).resize((66,29)).get_flattened_data()
        for channel in range(3):
            assert sum(c[channel]>180 and min(c)<55 for c in pixels)>360
    def check_audio(im):
        region=im.crop((570,197,964,292))
        assert sum(1 for r,g,b in region.get_flattened_data() if b>210 and r>55 and g>100 and b-r>64)>500
    d.app("player");time.sleep(.64)
    if shared:
        d.app("finder")
        time.sleep(.5)
        d("click",x=220,y=499)
        shot("finder")
        d("click",x=392,y=284,count=2)
    else:
        d("key",keys="space")
    playing=shot("audio",1.2)
    check_audio(playing)
    if shared:
        for x in [448,672]:d("click",x=x,y=359)
        selected=shot("shuffle-repeat")
        for x in [448,672]:
            assert ImageChops.difference(playing,selected).crop((x-11,348,x+11,378)).getbbox()
        for x in [448,672,672]:d("click",x=x,y=359)
    d("click",x=850,y=491)
    shot("transition",.05)
    check_video(shot("movie",1.2))
    d("key",keys="space")
    before=shot("paused")
    check_video(before)
    if shared:d("click",x=663,y=583)
    else:d("key",keys="Right")
    after=shot("paused-seek",1.1)
    check_video(after)
    assert ImageChops.difference(before,after).crop((240,180,870,455)).getbbox()
    d("click",x=930,y=583)
    both=shot("both",.85)
    check_video(both)
    # Opening the lower pane leaves the paused picture at exactly the same size and position.
    diff=ImageChops.difference(after,both)
    assert not diff.crop((190,104,930,515)).getbbox()
    assert diff.crop((145,636,315,730)).getbbox()
    # The list below the picture can switch straight back to music.
    d("click",x=227,y=679)
    check_audio(shot("from-playlist",1.25))
    d("click",x=620,y=359)
    again=shot("remembered",1.25)
    check_video(again)
    assert not ImageChops.difference(both,again).crop((145,633,305,660)).getbbox()
    d("click",x=930,y=583)
    check_video(shot("collapsed",.85))
    if shared:
        for folder in ("Music","Videos"):
            assert not list((d.home/".local/share/pacific-native"/folder).iterdir())
    d("click",x=509,y=583)
    check_audio(shot("return",1.25))
    d("click",x=930,y=359)
    hidden=shot("hidden",.85)
    assert hidden.getpixel((949,350))[2]>hidden.getpixel((949,350))[0]+16
    d("drag",x=1000,y=521,to_x=729,to_y=521,seconds=.4)
    shot("narrow")
    print("Audio, video, paused seek, both panes, independent playlists and return to audio passed.",flush=True)

with NativeSandbox(Path(sys.argv[2]),width=1120*scale,height=800*scale,scale=scale,dark=scale==1,settings=settings) as desk:
    try:check(desk)
    finally:
        log=desk.logs()
        print(log[-500:],flush=True)
        assert "Traceback" not in log and "Pacific-Native is running." in log
