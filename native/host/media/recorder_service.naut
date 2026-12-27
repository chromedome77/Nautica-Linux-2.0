"""A session-only audio editor. Only Save creates a persistent recording."""
import asyncio
from array import array
import math
import os
from pathlib import Path
import secrets
import subprocess
import tempfile
import threading
import time

from host.media import audio_clip as clip
from host.media import audio_devices as devices
from host.core.isolation import stop


def peaks(data):
    if not data:
        return []
    step=max(4,((len(data)+959)//960)*4)
    view=memoryview(data)
    result=[]
    for at in range(0,len(view)-3,step):
        samples=view[at:at+step].cast("h")
        # At most 128 samples per bar, including on long recordings.
        amplitude=max(map(abs,samples[::max(1,len(samples)//128)]),default=0)
        result.append(min(100,int(100*math.sqrt(amplitude/32768))))
    return result


def save(home,data):
    base=home/".local/share/pacific-native"
    if base.resolve()!=base:raise ValueError
    base.mkdir(parents=True,exist_ok=True,mode=0o700)
    (base/"Music").mkdir(exist_ok=True,mode=0o700)
    fd=os.open(base/"Music",os.O_DIRECTORY|os.O_NOFOLLOW)
    name=time.strftime("Recording %Y-%m-%d %H.%M.%S ")+secrets.token_hex(2)+".wav"
    try:
        out=os.open(name,os.O_CREAT|os.O_EXCL|os.O_WRONLY|os.O_NOFOLLOW,0o600,dir_fd=fd)
        try:
            with os.fdopen(out,"wb") as file:
                file.write(clip.wav(data))
        except OSError:
            os.unlink(name,dir_fd=fd)
            raise
    finally:
        os.close(fd)
    return name


class Controller:
    realtime=True
    def __init__(self,board,home=None,simulation=None):
        self.board=board
        self.home=home or Path.home()
        self.simulation=os.getenv("PACIFIC_TEST")=="1" if simulation is None else simulation
        self.settings=self.home/".config/pacific-native/recording"
        self.allowed=set()
        try:
            self.allowed=set(self.settings.read_text().split()).intersection(devices.SOURCES)
        except (OSError,ValueError):
            pass
        self.monitor=self.process=self.worker=self.until=None
        self.state,self.source,self.note="idle","mic",""
        self.revision=0
        self.edited=False
        self.clip=b""
        self.undo=None
        self.bars=[]

    def open(self,path):
        if not self.simulation:
            self.monitor=devices.Monitor(path)

    def permission(self,source,value):
        if source not in devices.SOURCES or value not in ("on","off"):
            raise ValueError
        if value=="off" and self.state=="recording" and self.source==source:
            self.halt()
        allowed=self.allowed|{source} if value=="on" else self.allowed-{source}
        self.settings.parent.mkdir(mode=0o700,parents=True,exist_ok=True)
        with tempfile.NamedTemporaryFile(dir=self.settings.parent,mode="w",delete_on_close=False) as out:
            out.write(" ".join(sorted(allowed)))
            out.close()
            os.replace(out.name,self.settings)
        self.allowed=allowed

    def timeout(self):
        return None if self.state=="idle" else 0.09

    def replace(self,data,edited=True):
        self.clip=data
        self.bars=peaks(data)
        self.edited=edited
        self.revision+=1

    def begin(self,source):
        if source not in self.allowed:
            self.note="Allow recording in Privacy & Security."
            return
        if not self.simulation:
            self.process=devices.stream(source,"Voice Recorder")
        self.source=source
        self.pending=bytearray()
        self.lock=threading.Lock()
        self.started=time.monotonic()
        self.state="recording"
        if self.simulation:
            self.sample=array("h",(int(9500*math.sin(i*math.pi/47)*(1+math.sin(i/1800))) for i in range(24000) for _ in range(2))).tobytes()
        else:
            pipe=self.process.stdout
            def read():
                try:
                    while len(self.pending)<clip.LIMIT:
                        block=pipe.read1(min(32768,clip.LIMIT-len(self.pending)))
                        if not block:break
                        with self.lock:self.pending.extend(block)
                except (ValueError,OSError):
                    pass
            self.worker=threading.Thread(target=read,daemon=True)
            self.worker.start()

    def play(self,data):
        if self.simulation:
            self.until=time.monotonic()+len(data)/192000
        else:
            self.process=devices.stream("sound","Voice Recorder")
            pipe=self.process.stdin
            def write():
                try:
                    with pipe:pipe.write(data)
                except (OSError,ValueError):
                    pass
            self.worker=threading.Thread(target=write,daemon=True)
            self.worker.start()
        self.state="playing"

    def halt(self):
        if self.process:
            stop(self.process)
            if self.worker:self.worker.join(1)
            if self.process.stdout:self.process.stdout.close()
            self.process=self.worker=None
        if self.state=="recording":
            n=len(self.pending)//clip.MS*clip.MS
            if n:
                self.undo=None
                self.replace(bytes(self.pending[:n]))
            else:
                self.revision+=1
                self.note="No samples received. Check your input in Sound."
            self.pending=None
        self.state="idle"

    def tick(self):
        if self.state=="recording":
            elapsed=time.monotonic()-self.started
            if self.simulation:
                target=min(clip.LIMIT,int(1000*elapsed)*clip.MS)
                while len(self.pending)<target:
                    self.pending.extend(self.sample[:target-len(self.pending)])
            if len(self.pending)>=clip.LIMIT or elapsed>=300:
                self.halt()
                self.note="Five-minute limit reached. Save to Music to keep this clip."
                return
            if not self.pending and elapsed>5:
                self.halt()
                return
        if self.process and self.process.poll() is not None:
            failed=self.process.returncode!=0 or self.state=="recording"
            self.halt()
            if failed:self.note="Audio device unavailable. Check Sound settings."
        elif self.state=="playing" and self.simulation and time.monotonic()>=self.until:
            self.halt()

    def close(self):
        self.halt()

    def finish(self):
        self.halt()
        if self.monitor:self.monitor.finish()

    def transfer(self,coro):
        future=asyncio.run_coroutine_threadsafe(coro,self.board.loop)
        try:
            return future.result(6)
        finally:
            future.cancel()

    def command(self,words):
        self.note=""
        match words:
            case ["status"]:pass
            case ["permission",source,value]:self.permission(source,value)
            case ["stop"]:self.halt()
            case _ if self.state!="idle":return
            case [verb,source] if verb in ("allow-record","record"):
                if verb=="allow-record":self.permission(source,"on")
                self.begin(source)
            case ["paste"]:
                mime,data=self.transfer(self.board.paste_audio())
                pcm=clip.decode(mime,data)
                self.replace(pcm)
                self.undo=None
            case ["save"] if self.clip:
                self.note="Saved "+save(self.home,self.clip)+" in Music"
                self.edited=False
            case ["undo"] if self.undo:
                self.replace(*self.undo)
                self.undo=None
            case [verb,left,right] if verb in ("play","copy","trim"):
                a,b=int(left)*clip.MS,int(right)*clip.MS
                if not 0<=a<b<=len(self.clip):raise ValueError
                data=self.clip[a:b]
                if verb=="play":self.play(data)
                elif verb=="trim":
                    self.undo=self.clip,self.edited
                    self.replace(data)
                else:
                    self.transfer(self.board.copy_audio(clip.wav(data)))
                    self.note="Audio copied"
            case _:raise ValueError

    def handle(self,packet,stopped):
        try:
            if packet==b"timeout":
                self.tick()
            else:
                for command in packet.decode("ascii").rstrip(";").split(";"):
                    if not stopped():self.command(command.split())
        except (ValueError,OSError,subprocess.SubprocessError,RuntimeError,asyncio.CancelledError):
            self.note="Audio unavailable. Check the device or clip and try again."
        live=self.state=="recording"
        size=len(self.pending if live else self.clip)//clip.MS
        fields=[self.state,self.source,*(int(s in self.allowed) for s in devices.SOURCES),size,self.revision,
                int(self.edited),int(self.simulation),self.note,int(self.undo is not None)]
        if live:
            # Keep the UI snapshot small even at the five-minute limit.
            with self.lock:
                view=memoryview(self.pending)[:size*clip.MS].cast("I")
                samples=view[::max(1,len(view)//24000)].tobytes()
                view.release()
            bars=peaks(samples)
        else:
            bars=self.bars
        return "\t".join(map(str,fields))+"\n"+"\t".join(map(str,bars))+"\n"
