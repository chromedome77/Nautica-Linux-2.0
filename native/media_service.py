"""Audio-only adapter for the Swift Player. The decoder gets one read-only descriptor."""
import os
from pathlib import Path
import signal
import stat
import subprocess

from isolation import stop
from registry import executable, REGISTRY

FORMATS = {"mp3","wav","flac","ogg","opus","m4a","aac"}
LIMIT = 512*1024*1024


def track(home, name):
    if (not name.isprintable() or name.startswith(".") or "/" in name or len(name.encode())>220 or
            name.rpartition(".")[2].lower() not in FORMATS):
        raise ValueError
    flags = os.O_RDONLY|os.O_CLOEXEC|os.O_NOFOLLOW
    folder = os.open(home,flags|os.O_DIRECTORY)
    try:
        for component in (".local","share","pacific-native","Music"):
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


def decoder():
    return [executable(REGISTRY["bwrap"]), "--unshare-user","--unshare-net","--unshare-pid",
            "--unshare-ipc","--unshare-uts","--disable-userns","--die-with-parent",
            "--new-session","--clearenv","--cap-drop","ALL","--ro-bind","/usr","/usr",
            "--symlink","usr/lib","/lib","--symlink","usr/lib","/lib64","--proc","/proc",
            "--dev","/dev","--","/usr/bin/ffmpeg","-v","error","-nostdin","-threads","2",
            "-protocol_whitelist","pipe","-i","pipe:0","-map","0:a:0","-vn","-sn","-dn",
            "-ar","48000","-ac","2","-f","s16le","pipe:1"]


class Controller:
    def __init__(self):
        self.source = self.sink = None
        self.paused = False

    def timeout(self):
        return 1 if self.sink else None

    def close(self):
        if self.sink:
            if self.paused and self.sink.poll() is None:
                self.sink.send_signal(signal.SIGCONT)
            stop(self.sink)
        if self.source:
            stop(self.source)
        self.__init__()

    def handle(self, packet, stopped):
        if packet==b"timeout":
            if not self.sink or self.sink.poll() is None:
                return None
            failed = self.sink.returncode or not self.source or self.source.poll()!=0
            self.close()
            return "failed\n" if failed else "ended\n"
        if packet==b"stop":
            self.close()
            return "stopped\n"
        if packet in (b"pause",b"resume") and self.sink and self.sink.poll() is None:
            self.paused = packet==b"pause"
            self.sink.send_signal(signal.SIGSTOP if self.paused else signal.SIGCONT)
            return "paused\n" if self.paused else "playing\n"
        if not packet.startswith(b"play\t") or stopped():
            return "failed\n"
        self.close()
        fd = track(Path.home(),packet[5:].decode())
        try:
            self.source = subprocess.Popen(decoder(),stdin=fd,stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,env={"PATH":"/usr/bin"})
        finally:
            os.close(fd)
        try:
            # No input capture, PulseAudio socket or Wayland display in the decoder.
            runtime = "/run/user/"+str(os.getuid())
            self.sink = subprocess.Popen(["/usr/bin/pacat","--playback","--raw","--rate=48000",
                "--channels=2","--format=s16le","--client-name=Pacific Player","--latency-msec=80"],
                stdin=self.source.stdout,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,
                env={"PATH":"/usr/bin","XDG_RUNTIME_DIR":runtime,"PULSE_SERVER":"unix:"+runtime+"/pulse/native"})
        finally:
            self.source.stdout.close()
        return "playing\n"
