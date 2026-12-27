"""Play Pacific's interface sounds. The desktop sends a name and a volume, never a file.

They go to the output that is chosen in Sound settings, so its volume and Mute apply to them."""
import os
from pathlib import Path
import subprocess
import time

from host.core.isolation import HERE

NAMES = frozenset(("pebble", "marimba", "lagoon", "crystal", "harbor", "cricket",
                   "trash", "shutter", "poof", "drop", "done", "notice", "volume"))
TOGETHER = 4          # more at once would only be noise
APART = 0.06          # the same sound again, at the earliest


def folder():
    built = HERE/"sounds"
    return built if built.is_dir() else HERE.parent/"Packages/native-build/sounds"


def play(name, level):
    runtime = "/run/user/"+str(os.getuid())
    return subprocess.Popen(["/usr/bin/paplay", "--client-name=Pacific", "--stream-name=Interface sound",
                             "--property=media.role=event", "--latency-msec=30", "--volume="+str(65536*level//100),
                             str(folder()/(name+".wav"))],
                            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                            env={"PATH": "/usr/bin", "XDG_RUNTIME_DIR": runtime, "PULSE_SERVER": "unix:"+runtime+"/pulse/native"})


def note(name, level):
    """Hidden tests stay silent and write down what would have been heard."""
    if os.environ.get("PACIFIC_SOUND_LOG"):
        with Path(os.environ["PACIFIC_SOUND_LOG"]).open("a") as log:
            log.write(f"{name} {level}\n")


class Controller:
    def __init__(self, player=None):
        silent = os.environ.get("PACIFIC_TEST") == "1" and os.environ.get("PACIFIC_SOUNDS") != "1"
        self.player = player or (note if silent else play)
        self.running = []
        self.last = {}

    def timeout(self):
        return 1 if self.running else None

    def close(self):
        for process in self.running:
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(1)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()
        self.running = []

    def handle(self, packet, stopped):
        """Never answers, so the next sound doesn't have to wait for the pause after a reply."""
        self.running = [p for p in self.running if p.poll() is None]
        if packet == b"timeout" or stopped():
            return None
        # Two quick requests can arrive as one packet.
        for request in packet.split(b";")[:8]:
            name, _, level = request.decode("ascii", "replace").partition("\t")
            if name not in NAMES or not (level.isascii() and level.isdecimal() and len(level) < 4 and 0 < int(level) <= 100):
                continue
            now = time.monotonic()
            if len(self.running) >= TOGETHER or now-self.last.get(name, -1) < APART:
                continue
            self.last[name] = now
            try:
                process = self.player(name, int(level))
            except OSError:
                continue
            if process:
                self.running.append(process)
        return None
