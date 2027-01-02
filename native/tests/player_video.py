"""Request to first complete frame in the real Player channel, including a paused seek."""
import os,statistics,subprocess,sys,tempfile,threading,time
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,sys.argv[1])
import naut
from host.core.settings_channel import serve
from host.media import media_service as media

with tempfile.TemporaryDirectory(dir="/dev/shm") as tmp,patch.dict(os.environ,HOME=tmp,PACIFIC_TEST="1"):
    root=Path(tmp)
    movies=root/".local/share/pacific-native/Videos"
    movies.mkdir(parents=True)
    subprocess.run(["ffmpeg","-v","error","-nostdin","-f","lavfi","-i","testsrc2=s=1920x1080:r=24:d=3",
        "-f","lavfi","-i","anullsrc=r=48000:d=3","-c:v","libx264","-preset","ultrafast","-g","24",
        "-c:a","aac",movies/"Study.mp4"],check=True)
    player=media.Controller()
    player.open(root)
    pipe,send=os.pipe()
    stop=threading.Event()
    service=threading.Thread(target=serve,args=(root,pipe,stop,player))
    service.start()
    def wait(cmd,check):
        start=time.perf_counter()
        os.write(send,cmd+b"\x1e")
        while time.perf_counter()-start<2:
            try:line=(root/"status").read_text().strip().split("\t")
            except FileNotFoundError:line=[]
            if check(line):return (time.perf_counter()-start)*1000
            time.sleep(.0005)
        raise AssertionError((cmd,line))
    def visible(fields):
        return len(fields)>3 and int(fields[3]) and (root/("video"+str(int(fields[3])%3))).stat().st_size==media.SIZE
    times,seek=[],[]
    try:
        for _ in range(int(sys.argv[2]) if len(sys.argv)>2 else 10):
            times.append(wait(b"play\tVideos/Study.mp4",visible))
            wait(b"pause",lambda f:f and f[0]=="paused")
            seek.append(wait(b"seek\t1350",lambda f:f[:2]==["paused","1350"] and visible(f)))
            wait(b"stop",lambda f:f==["stopped"])
        for action,v in (("video",times),("seek",seek)):
            print(action,len(v),"median / p90 ms",round(statistics.median(v),2),
                round(statistics.quantiles(v,n=10,method="inclusive")[8],2),[round(t,2) for t in v])
    finally:
        stop.set()
        os.write(send,b"quit")
        service.join()
        os.close(send)
        os.close(pipe)
