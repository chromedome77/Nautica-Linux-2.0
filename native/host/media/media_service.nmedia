"""Bounded playback for Swift Player. The media parsers see a single read-only descriptor."""
import array
import json
import math
import threading
import time
import os
from pathlib import Path
import stat
import subprocess

from host.core.isolation import stop
from host.core.settings_channel import framed
from host.core.registry import executable, REGISTRY

FORMATS = {"mp3","wav","flac","ogg","opus","m4a","aac","mp4","m4v","mov","mkv","webm","avi","ogv"}
LIMIT = 8*1024**3


def track(home, name):
    folder_name="Music"
    if name.startswith(("Music/","Videos/")):folder_name,name=name.split("/",1)
    if (not name.isprintable() or name.startswith(".") or "/" in name or len(name.encode())>220 or
            name.rpartition(".")[2].lower() not in FORMATS):
        raise ValueError
    flags = os.O_RDONLY|os.O_CLOEXEC|os.O_NOFOLLOW
    folder = os.open(home,flags|os.O_DIRECTORY)
    try:
        for component in (".local","share","pacific-native",folder_name):
            parent = folder
            folder = os.open(component,flags|os.O_DIRECTORY,dir_fd=parent)
            os.close(parent)
        handle = os.open(name,flags|os.O_NONBLOCK,dir_fd=folder)
    finally:
        os.close(folder)
    info = os.fstat(handle)
    if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or
            info.st_nlink!=1 or not 0<info.st_size<=LIMIT):
        os.close(handle)
        raise ValueError
    return handle


def decoder(probe=False,*,pipe=False):
    return [executable(REGISTRY["bwrap"]), "--unshare-user","--unshare-net","--unshare-pid",
            "--unshare-ipc","--unshare-uts","--disable-userns","--die-with-parent",
            "--new-session","--clearenv","--cap-drop","ALL","--ro-bind","/usr","/usr",
            "--symlink","usr/lib","/lib","--symlink","usr/lib","/lib64","--proc","/proc",
            "--dev","/dev","--","/usr/bin/ffprobe" if probe else "/usr/bin/ffmpeg","-v","error",
            "-protocol_whitelist"]+(["pipe"] if pipe else ["fd","-fd","0"])


SIZE=960*540*3
RATE=24


def probe(home,name):
    fd=track(home,name)
    try:
        data=subprocess.check_output(decoder(True)+["-i","fd:","-show_entries","stream=codec_type:stream_disposition=attached_pic:format=duration","-of","json"],
                                     stdin=fd,stderr=subprocess.DEVNULL,timeout=8,env={"PATH":"/usr/bin"})
    finally:os.close(fd)
    info=json.loads(data)
    streams={s["codec_type"] for s in info["streams"] if not s.get("disposition",{}).get("attached_pic")}
    duration=float(info["format"].get("duration",0))
    if not math.isfinite(duration) or duration<0 or not streams.intersection({"audio","video"}):raise ValueError
    return streams,duration


def samples(data,volume):
    pcm=array.array("h",data)
    if volume!=100:
        pcm=array.array("h",(int(v*volume/100) for v in pcm))
    steps=max(1,len(pcm)//48)
    levels=[max(abs(x) for x in pcm[i:i+steps])//327 for i in range(0,len(pcm),steps)][:48]
    return pcm.tobytes(),levels


class Playback:
    def __init__(self,home,name,volume,offset=0,paused=False):
        self.name=name
        self.cancel=threading.Event()
        self.children=[]
        self.workers=[]
        self.frames=0
        self.levels=[]
        self.image=None
        self.failed=False
        self.volume=volume
        self.start=time.monotonic()
        self.pause=None
        self.streams,self.duration=probe(home,name)
        self.offset=min(offset,max(0,self.duration-.05))
        try:
            if "audio" in self.streams:
                source=self.decode(home,["-map","0:a:0","-vn","-ar","48000","-ac","2","-f","s16le"])
                sink=None
                if os.getenv("PACIFIC_TEST")!="1":
                    runtime="/run/user/"+str(os.getuid())
                    sink=subprocess.Popen(["/usr/bin/pacat","--playback","--raw","--rate=48000","--channels=2","--format=s16le",
                        "--client-name=Pacific Player","--latency-msec=80"],stdin=subprocess.PIPE,stderr=subprocess.DEVNULL,
                        env={"PATH":"/usr/bin","XDG_RUNTIME_DIR":runtime,"PULSE_SERVER":"unix:"+runtime+"/pulse/native"})
                    self.children.append(sink)
                self.workers.append(threading.Thread(target=self.pump,args=(source,False,sink),daemon=True))
            if "video" in self.streams:
                source=self.decode(home,["-map","0:V:0","-an","-vf",f"fps={RATE},scale=960:540:force_original_aspect_ratio=decrease,pad=960:540:(ow-iw)/2:(oh-ih)/2","-pix_fmt","rgb24","-f","rawvideo"])
                self.workers.append(threading.Thread(target=self.pump,args=(source,True,None),daemon=True))
            self.start=time.monotonic()
            if paused:self.pause=self.start
            for worker in self.workers:worker.start()
        except BaseException:
            self.close()
            raise

    def decode(self,home,opts):
        fd=track(home,self.name)
        try:
            proc=subprocess.Popen(decoder()+["-nostdin","-threads","2","-ss",str(self.offset),"-i","fd:","-sn","-dn",*opts,"pipe:1"],
                stdin=fd,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,env={"PATH":"/usr/bin"})
            self.children.append(proc)
            return proc
        finally:os.close(fd)

    def elapsed(self):
        return max(0,(self.pause or time.monotonic())-self.start)

    def pump(self,source,video,sink):
        pos=0.
        try:
            while not self.cancel.is_set():
                block=source.stdout.read(SIZE if video else 3840)
                if not block:break
                while self.pause or pos>self.elapsed():
                    if self.cancel.wait(.02 if self.pause else min(.01,max(0,pos-self.elapsed()))):return
                if video:
                    if len(block)!=SIZE:raise ValueError
                    if self.elapsed()-pos<.12 or self.image is None:
                        self.frames+=1
                        self.image=(self.frames,block)
                    pos+=1/RATE
                else:
                    pcm,self.levels=samples(block,self.volume)
                    if sink:sink.stdin.write(pcm)
                    pos+=len(block)/192000
            if source.wait(timeout=3) or not pos:self.failed=True
            if sink:
                sink.stdin.close()
                if sink.wait(timeout=3):self.failed=True
        except (OSError,ValueError,subprocess.SubprocessError):self.failed=True

    def close(self):
        self.cancel.set()
        for proc in self.children:stop(proc)
        for worker in self.workers:
            if worker.ident:worker.join(2)
        for proc in self.children:
            for f in (proc.stdout,proc.stdin):
                if f:
                    try:f.close()
                    except OSError:pass


class Controller:
    realtime=True
    def __init__(self):
        self.playing=None
        self.volume=80
        self.folder=None
        self.published=0
        self.incoming=None

    def open(self,folder):
        self.folder=folder

    def timeout(self):
        if self.playing and not self.playing.pause:return .03 if "video" in self.playing.streams else .065
        return .5 if self.incoming else None

    def close(self):
        if self.playing:
            self.playing.close()
            self.playing=None
        self.published=0
        if self.folder:
            for index in range(3):(self.folder/f"video{index}").unlink(missing_ok=True)
        if self.incoming:
            self.incoming.close()
            self.incoming=None

    @framed
    def handle(self,packet,stopped):
        try:return self.process(packet,stopped)
        except (OSError,ValueError,KeyError,IndexError,subprocess.SubprocessError):
            self.close()
            return "failed\n"

    def process(self,packet,stopped):
        cmd,_,arg=packet.decode().partition("\t")
        p=self.playing
        if cmd=="stop" or stopped():
            self.close()
            return "stopped\n"
        if cmd=="import":
            from host.media.media_import import Download,TOOL
            if not os.access(TOOL,os.X_OK):return "missingDownloader\n"
            self.close()
            self.incoming=Download(arg)
            return "importing\n"
        if cmd=="timeout" and self.incoming:
            return self.incoming.poll(self)
        if cmd=="volume":
            self.volume=max(0,min(100,int(arg)))
            if not p:return None
            p.volume=self.volume
        elif cmd=="play":
            self.close()
            self.playing=p=Playback(Path.home(),arg,self.volume)
        elif not p:return None
        elif cmd=="seek" and p.duration>0:
            offset=max(0,int(arg))/1000
            self.close()
            self.playing=p=Playback(Path.home(),p.name,self.volume,offset,bool(p.pause))
        elif cmd=="pause" and not p.pause:p.pause=time.monotonic()
        elif cmd=="resume" and p.pause:
            p.start+=time.monotonic()-p.pause
            p.pause=None
        if p.failed or not any(w.is_alive() for w in p.workers):
            self.close()
            return "failed\n" if p.failed else "ended\n"
        if p.image and self.folder:
            frame,data=p.image
            if self.published!=frame:
                (self.folder/f"video{frame%3}").write_bytes(data)
                self.published=frame
        state="paused" if p.pause else "playing"
        return "\t".join(map(str,[state,int((p.offset+p.elapsed())*1000),int(p.duration*1000),self.published,*p.levels]))+"\n"
