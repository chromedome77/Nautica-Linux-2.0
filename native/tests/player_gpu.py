"""Run a single isolated Native desktop with an NVIDIA GPU. Pass Desktop, extracted Native directory, evidence directory."""
from pathlib import Path
import sys,time,subprocess
from PIL import Image,ImageChops
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox
out=Path(sys.argv[3])
out.mkdir(parents=True,exist_ok=True)
def sessions():return set(Path("/dev/shm").glob("pacific-player-*"))
known=sessions()
settings=dict(titleBarTheme="Standard",dock_hide=1,reduceMotion=0,aiNoWeekly=1,logoStill=1)
with NativeSandbox(Path(sys.argv[2]),software=False,width=1120,height=800,scale=1,dark=True,settings=settings,samples=False) as d:
    try:
        data=d.home/".local/share/pacific-native/Videos"
        data.mkdir(exist_ok=True)
        subprocess.run(["ffmpeg","-v","error","-nostdin","-f","lavfi","-i","testsrc2=s=3840x2160:r=30:d=7",
                        "-f","lavfi","-i","anullsrc=r=48000:d=7","-pix_fmt","yuv420p","-c:v","libx264","-colorspace","bt709",
                        "-threads","6","-preset","ultrafast","-g","30","-c:a","aac",data/"High.mp4"],check=True)
        root,=sessions()-known
        assert (root/"surfaces").is_socket(),"NVIDIA hardware test requires GPU surface support"
        def read():
            if not (root/"status").is_file():return []
            row=(root/"status").read_text().strip().split("\t")
            return row[:4]+row[-1:]
        def shot(name):
            image=out/(name+".png")
            d("look",path=str(image),scale=1,cursor=False)
            return Image.open(image).convert("RGB").crop((275,122,825,368))
        def video(im):
            pixels=list(im.resize((66,29)).get_flattened_data())
            for channel in range(3):assert sum(c[channel]>180 and min(c)<55 for c in pixels)>360
        d.app("player");time.sleep(.72)
        shot("open")
        t=time.monotonic(); d("key",keys="space")
        time.sleep(.45);d("key",keys="v")
        frames=set();last=None
        while time.monotonic()-t<2.4:
            row=read()
            if row and row[-1]!=last:
                print(round((time.monotonic()-t)*1000,1),"ms",row)
                last=row[-1]
            if row and row[-1]=="surface":frames.add(row[3])
            time.sleep(.007)
        print("tickets",len(frames),read())
        a=shot("play");time.sleep(.23);b=shot("advance")
        video(a);video(b)
        assert ImageChops.difference(a,b).getbbox()
        d("key",keys="space");time.sleep(.32)
        a=shot("pause");time.sleep(.25);b=shot("hold")
        print("pause",read());assert read()[0]=="paused"
        assert not ImageChops.difference(a,b).getbbox()
        d("drag",x=562,y=420,to_x=430,to_y=420,seconds=.3);time.sleep(.5)
        b=shot("seek");video(b)
        print("seek",read());assert read()[0]=="paused" and ImageChops.difference(a,b).getbbox()
        d("key",keys="space");time.sleep(1.2)
        video(shot("resumed"));print("resume",read())
        assert len(frames)>14 and read()[-1]=="surface"
        print("GPU Player, moving color pattern, pause, hold, scrub and GPU resume passed")
    finally:print(d.logs()[-600:])
