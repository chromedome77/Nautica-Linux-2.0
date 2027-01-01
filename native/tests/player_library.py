"""Private Player interaction test. Pass Desktop, Native, an evidence folder and optionally scale."""
import plistlib,subprocess,sys,time
from pathlib import Path
from PIL import Image,ImageChops
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3])
out.mkdir(parents=True,exist_ok=True)
scale=int(sys.argv[4]) if len(sys.argv)>4 else 1
settings=dict(titleBarTheme="Standard",dock_hide=1,reduceMotion=1,aiNoWeekly=1,logoStill=1)
with NativeSandbox(Path(sys.argv[2]),width=1120*scale,height=800*scale,scale=scale,dark=scale==1,settings=settings) as d:
    data=d.home/".local/share/pacific-native"
    def shot(name,delay=.45):
        time.sleep(delay)
        path=out/(name+".png")
        d("look",path=str(path),scale=1,cursor=False)
        if name in ("themes","mixer","saved"):
            d("look",area=[220,185,680,460],path=str(out/("player-"+name+".png")),scale=scale,cursor=False)
        return Image.open(path).convert("RGB")
    def key(k):
        d("key",keys=k)
        time.sleep(.18)
    def click(x,y):
        d("click",x=x,y=y)
        time.sleep(.2)
    def saved(name):
        with (data/"Preferences/org.pacific.player.plist").open("rb") as f:
            return plistlib.loads(plistlib.load(f)["values"][name])
    try:
        music=data/"Music"
        music.mkdir(exist_ok=True)
        source=["ffmpeg","-v","error","-nostdin","-f","lavfi","-i","anoisesrc=d=90:r=48000:a=0.55"]
        subprocess.run(source+["-f","lavfi","-i","testsrc2=s=384x216:r=1:d=0.1","-map","0:a","-map","1:v","-c:v","mjpeg",
                               "-disposition:v:0","attached_pic",music/"Tidal Study.mp3"],check=True)
        subprocess.run(source+[music/"Winter Rain.wav"],check=True)
        time.sleep(.8)
        d.app("player")
        shot("open",.8)
        key("space")
        before=shot("playing",.8)
        key("m")
        click(777,474)
        d("move",x=927,y=592)
        mixer=shot("mixer")
        assert 1<=saved("controls")["mix"][1]<=12
        assert ImageChops.difference(before,mixer).crop((245,448,840,600)).getbbox()
        key("t")
        click(390,473)
        click(705,602)
        d("move",x=927,y=592)
        shot("themes")
        controls=saved("controls")
        assert controls["visual"]==2 and controls["palette"][0]==0x642343
        click(269,533)
        shot("picker")
        d("type",text="193652")
        key("Return")
        shot("custom")
        assert saved("controls")["custom"][0]==0x193652
        key("Escape")
        click(839,202)
        picture=shot("cover",.8)
        key("v")
        hidden=shot("hidden",.8)
        def red(image):
            return sum(r>200 and g<60 and b<60 for r,g,b in image.crop((300,98,830,363)).get_flattened_data())
        assert red(picture)>8000 and red(hidden)<250
        key("super+f")
        search=shot("search")
        assert ImageChops.difference(search,hidden).crop((240,415,877,456)).getbbox()
        d("type",text="misty waves")
        typed=shot("query")
        assert ImageChops.difference(typed,search).crop((385,420,570,451)).getbbox()
        key("Escape")
        click(721,426)
        reopened=shot("search-again")
        assert not ImageChops.difference(reopened,search).crop((390,418,590,451)).getbbox()
        key("Escape")
        dismissed=shot("dismissed")
        assert ImageChops.difference(reopened,dismissed).crop((390,418,590,451)).getbbox()
        click(841,426)
        d("type",text="https://youtu.be/abc12345_X-")
        key("Return")
        d("type",text="Winter Light")
        key("Return")
        d("move",x=927,y=592)
        shot("saved")
        song="https://music.youtube.com/watch?v=abc12345_X-"
        queue=saved("playlist")
        assert queue["links"]=={song:"Winter Light"} and queue["order"][-1]==song
        d("click",x=377,y=516,button="right")
        menu=shot("track-menu")
        assert ImageChops.difference(menu,Image.open(out/"saved.png").convert("RGB")).crop((390,530,510,615)).getbbox()
        key("Escape")
        d("drag",x=377,y=516,to_x=377,to_y=455,seconds=.35)
        shot("reordered")
        assert saved("playlist")["order"][0]==song
        key("super+w")
        time.sleep(.5)
        d.app("player")
        shot("reopened",.85)
        assert saved("playlist")["order"][0]==song and saved("controls")["visual"]==2
        print("Player mixer, themes, custom colors, artwork, inline search, context menu, saved link and reordering passed.")
    finally:
        log=d.logs()
        print(log[-500:])
        assert "Traceback" not in log and "Pacific-Native is running." in log
