"""python3 -IB tests/widget_playback.py Desktop /extracted/usr/lib/pacific-native evidence [scale]"""
import json, shutil, subprocess, sys, tempfile, time
from pathlib import Path
from PIL import Image, ImageChops

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)
scale=int(sys.argv[4]) if len(sys.argv)>4 else 1
large=scale==2
size=",L" if large else ""
y=430 if large else 220
prefs=dict(desktopWidgets=f"Weather,30,46{size}|Now Playing,30,{y}{size}|Display,1140,46",desktop_icons=0,
           dock_hide=1,reduceMotion=1,logoStill=1,aiNoWeekly=1,titleBarTheme="Standard")

# Hold the second open between the request and its reply, even with a fast local decoder.
fixture=r'''
assert os.environ["PACIFIC_TEST"]=="1"
process_request=Controller.process
def observed(self,packet,stopped):
    home=Path.home()
    if packet==b"play\tMusic/Two.mp3":
        (home/"opening").touch()
        until=time.monotonic()+5
        while not (home/"continue").exists() and time.monotonic()<until:time.sleep(.01)
    result=process_request(self,packet,stopped)
    if result and packet!=b"timeout":
        with (home/"replies").open("a") as stream:
            print(packet.split(b"\t")[0].decode(),*result.split()[:3],file=stream)
    return result
Controller.process=observed
'''

def check(d):
    music=d.home/".local/share/pacific-native/Music"
    music.mkdir(exist_ok=True)
    subprocess.run(["ffmpeg","-loglevel","error","-nostdin","-f","lavfi","-i","anullsrc=d=60",music/"One.mp3"],check=True)
    shutil.copyfile(music/"One.mp3",music/"Two.mp3")
    def click(x,y):d("click",x=x,y=y)
    def key(keys):d("key",keys=keys)
    def shot(name):
        path=out/(name+".png")
        d("look",path=str(path),scale=1,cursor=False)
        return Image.open(path).convert("RGB")
    def expect(predicate):
        end=time.monotonic()+3
        while not predicate():
            assert time.monotonic()<end,(state(),replies())
            time.sleep(.04)
    def state():return json.loads((d.run/"pacific-pilot/navigation").read_bytes())
    def replies():
        path=d.home/"replies"
        return path.read_text().splitlines() if path.exists() else []
    def reply(command,status,ms=None):
        def match():
            row=replies()[-1].split() if replies() else []
            return row[:2]==[command,status] and (ms is None or abs(int(row[2])-ms)<400)
        expect(match)
    def widget(dx,dy):
        zoom=1.25 if large else 1
        return 30+round(dx*zoom),y+round(dy*zoom)
    def buttons(im):return im.crop((*widget(75,108),*widget(226,147)))
    expect(lambda:buttons(shot("idle")).getbbox())
    d("wait")
    idle=buttons(shot("idle"))
    click(*widget(55,136))
    expect(lambda:state()["app"]=="player")
    key("space")
    reply("play","playing")
    d("move",x=405,y=64)
    live=buttons(shot("playing"))
    assert ImageChops.difference(live,idle).getbbox()
    click(*widget(203,128))
    expect((d.home/"opening").exists)
    try:
        d("move",x=405,y=64)
        waiting=buttons(shot("opening"))
        assert not ImageChops.difference(live,waiting).getbbox(),"Transport disappeared during Next"
    finally:(d.home/"continue").touch()
    expect(lambda:sum(line.startswith("play playing") for line in replies())==2)
    click(*widget(150,128))
    reply("pause","paused")
    click(*widget(236,78))
    reply("seek","paused",45000)
    a,b=widget(236,78)
    x,_=widget(136,78)
    before=replies()
    d("drag",x=a,y=b,to_x=x,to_y=b,drop=False)
    try:
        shot("drag")
        assert replies()==before
    finally:d("release")
    reply("seek","paused",15000)
    assert len(replies())==len(before)+1
    # The same audio timeline in the Player window.
    click(938,343)
    reply("seek","paused",48000)
    d("drag",x=938,y=343,to_x=602,to_y=343)
    reply("seek","paused",12000)
    key("super+m")
    expect(lambda:state()["app"]=="desktop")
    click(*widget(150,128))
    reply("resume","playing")
    click(*widget(186,78))
    reply("seek","playing",30000)
    click(*widget(97,128))
    expect(lambda:sum(line.startswith("play playing") for line in replies())==3)
    click(62,y+10)
    expect(lambda:state()["app"]=="player")
    key("super+w")
    reply("stop","stopped")
    expect(lambda:state()["app"]=="desktop")
    assert not ImageChops.difference(buttons(shot("stopped")),idle).getbbox()
    for x,h in [(60,55),(92,123)]:
        click(x,h)
        expect(lambda:state()["app"]=="weather" and state()["overlay"]=="none")
        shot(f"weather-{h}")
        key("super+w")
        expect(lambda:state()["app"]=="desktop" and state()["overlay"]=="none")
    click(1170,55)
    expect(lambda:state()==dict(app="settings",pane="displays",overlay="none"))
    key("super+w")
    expect(lambda:state()["app"]=="desktop")
    d("drag",x=60,y=55,to_x=550,to_y=55)
    click(567,130)
    expect(lambda:state()["app"]=="weather" and state()["overlay"]=="none")
    print("Weather header, body and relocation, delayed Next, pause, single scrub, minimized seek, Previous and Stop passed.")

with tempfile.TemporaryDirectory(dir=out) as folder:
    root=Path(folder)/"desktop"
    shutil.copytree(sys.argv[2],root,symlinks=True)
    with (root/"host/media/media_service.nmedia").open("a") as f:f.write(fixture)
    with NativeSandbox(root,1540*scale,800*scale,scale=scale,dark=not large,settings=prefs) as desk:
        try:check(desk)
        finally:
            log=desk.logs()
            assert "Traceback" not in log and "Pacific-Native is running." in log,log
