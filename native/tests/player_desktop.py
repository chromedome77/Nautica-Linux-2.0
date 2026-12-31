"""Run explicitly with Desktop, Native and an evidence directory. Uses the desktop sound server with silent samples."""
from pathlib import Path
import json,os,subprocess,sys,time
from PIL import Image,ImageChops

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3])
out.mkdir(parents=True,exist_ok=True)

def streams():
    env=dict(PATH="/usr/bin",PULSE_SERVER=f"unix:/run/user/{os.getuid()}/pulse/native")
    rows=json.loads(subprocess.check_output(["pactl","--format=json","list","sink-inputs"],env=env))
    return {r["index"]:r["sample_specification"] for r in rows if r["properties"].get("application.name")=="Pacific Player"}

def check(d):
    def shot(name,delay=.85):
        time.sleep(delay)
        path=out/(name+".png")
        d("look",path=str(path),scale=1,cursor=False)
        return Image.open(path).convert("RGB")
    def sound():
        active=streams()
        new=active.keys()-prior.keys()
        assert len(new)==1
        spec=active[next(iter(new))]
        print(name,spec,flush=True)
        assert "2ch 48000Hz" in spec
    def close():
        d("key",keys="super+w")
        time.sleep(1)
        assert not (streams().keys()-prior.keys())
    prior=streams()
    cmd=["ffmpeg","-nostdin","-loglevel","error","-f","lavfi","-i","anullsrc=r=48000:cl=stereo","-t","35"]
    name="Motion.mp4"
    subprocess.run(cmd[:-2]+["-f","lavfi","-i","testsrc2=size=640x360:rate=24","-c:v","libx264","-preset","ultrafast","-c:a","aac",*cmd[-2:],d.home/"Videos"/name],check=True)
    time.sleep(1.5)
    d.app("player")
    time.sleep(1.5)
    d("key",keys="space")
    time.sleep(.75);d("key",keys="v")
    shot("video",1.6)
    sound()
    d("key",keys="space")
    paused=shot("paused")
    d("click",x=994,y=500)
    both=shot("both",1.1)
    picture=(405,105,1035,403)
    delta=ImageChops.difference(paused,both)
    assert not delta.crop(picture).getbbox() and delta.crop((398,537,624,661)).getbbox()
    d("key",keys="Right")
    seek=shot("seek",1.1)
    assert ImageChops.difference(both,seek).crop(picture).getbbox()
    d("key",keys="space")
    assert ImageChops.difference(seek,shot("resumed")).crop(picture).getbbox()
    sound()
    close()
    name="Silence.mp3"
    subprocess.run(cmd+[d.home/"Music"/name],check=True)
    time.sleep(3.4)
    d.app("player")
    time.sleep(1.5)
    d("key",keys="space")
    audio=shot("audio",1.5)
    sound()
    colors=audio.crop((470,220,1000,455)).resize((53,23)).get_flattened_data()
    assert sum(max(c)>180 and min(c)<55 for c in colors)<300
    close()
    print("Graphite, silent MP4 and MP3, playlist, paused seek, resume and stream cleanup passed.")

# Use a private home and compositor. Production playback starts pacat, which PACIFIC_TEST=1 omits.
with NativeSandbox(Path(sys.argv[2]),width=1440,height=900,dark=False,samples=False,extra={"PACIFIC_TEST":"0"},
                   settings=dict(titleBarTheme="Graphite",dock_hide=1,aiNoWeekly=1,logoStill=1)) as desk:
    check(desk)
