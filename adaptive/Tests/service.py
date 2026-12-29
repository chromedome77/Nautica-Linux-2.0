#!/usr/bin/python3 -I
"""Tests the engine as systemd runs it, in a folder of its own: with the limits of its unit, and with somebody who listens for the watchdog.

    Tests/service.py daily       waits until the computer is calm, proves the free cores, uses them during heavy work, and takes them back (about 90 s)
    Tests/service.py failures    killed at the wrong moment, stopped at the wrong moment, and trials that never end well (about 60 s)

    Tests/service.py compile     many short programs as a compiler starts them (about 40 s)

The computer has to be calm, and the installed engine has to be stopped, because it would help too: the engine only tries something while nobody needs it. The first version was tested without the limits of the
unit. There Foundation could not notice the end of a program, and the engine was ended 16 times by its watchdog."""
import ctypes
import json
import os
from pathlib import Path
import signal
import socket
import statistics
import struct
import subprocess
import sys
import tempfile
import time

HERE = Path(__file__).resolve().parent.parent
PROGRAM = Path(os.environ.get("ENGINE", HERE/"build/pacific-adaptive"))
UNIT = dict(l.split("=", 1) for l in (HERE/"units/pacific-adaptive.service").read_text().splitlines() if "=" in l and l[0] != "#")
CORES = os.sched_getaffinity(0)
FREE = 2 if len(CORES) >= 12 else 1
good = True


def check(what, yes, more=""):
    global good
    good &= bool(yes)
    print(("ok   " if yes else "BAD  ")+what+(f"  ({more})" if more else ""), flush=True)


def limits():
    """What NoNewPrivileges=yes and RestrictAddressFamilies=AF_UNIX do: other sockets fail with EAFNOSUPPORT."""
    libc = ctypes.CDLL(None, use_errno=True)
    libc.prctl(38, 1, 0, 0, 0)
    rules = [(0x20, 0, 0, 4), (0x15, 0, 5, 0xc000003e), (0x20, 0, 0, 0), (0x15, 0, 3, 41), (0x20, 0, 0, 16), (0x15, 1, 0, 1), (0x06, 0, 0, 0x00050000 | 97), (0x06, 0, 0, 0x7fff0000)]
    code = ctypes.create_string_buffer(b"".join(struct.pack("HBBI", *r) for r in rules))

    class Program(ctypes.Structure):
        _fields_ = [("count", ctypes.c_ushort), ("rules", ctypes.c_void_p)]
    if libc.prctl(22, 2, ctypes.byref(Program(len(rules), ctypes.addressof(code))), 0, 0):
        os._exit(99)


class Service:
    def __init__(self, folder, mode="balanced", **files):
        self.home = Path(tempfile.mkdtemp(dir=folder))
        self.mode = mode
        self.choose()
        for name, value in files.items():
            self.write(name, value)
        self.ear = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
        self.ear.bind(str(self.home/"notify"))
        self.ear.setblocking(False)
        env = {k: os.environ[k] for k in ("HOME", "USER", "LANG", "DBUS_SESSION_BUS_ADDRESS") if k in os.environ}
        env.update(PATH="/usr/local/bin:/usr/bin", XDG_RUNTIME_DIR=str(self.home), NOTIFY_SOCKET=str(self.home/"notify"), PACIFIC_ADAPTIVE_HOME=str(self.home))
        self.said = open(self.home/"said", "w")
        self.process = subprocess.Popen([PROGRAM, "run"], env=env, stdin=subprocess.DEVNULL, stdout=self.said, stderr=self.said, preexec_fn=limits)
        self.began = self.last = time.monotonic()
        self.silence, self.ready = 0, False

    def write(self, name, value):
        (self.home/(name+".json")).write_text(json.dumps(value))

    def choose(self, ask=None):
        """As the app does it. What was asked before the start is not repeated, so this asks when the engine runs."""
        self.write("settings", dict(asked=time.time() if ask else 0, ask=ask or "", shaderBudget=2**30, approved=[], mode=self.mode))

    def read(self, name, nothing=None):
        try:
            return json.loads((self.home/(name+".json")).read_text())
        except (OSError, ValueError):
            return nothing

    @property
    def state(self):
        return self.read("live/state", {})

    @property
    def journal(self):
        try:
            return [json.loads(l) for l in (self.home/"journal.jsonl").read_text().splitlines()]
        except OSError:
            return []

    def wait(self, what, seconds):
        """Until something is true. Meanwhile it listens as systemd does."""
        end = time.monotonic()+seconds
        while time.monotonic() < end:
            try:
                while True:
                    text = self.ear.recv(4096).decode()
                    self.ready |= "READY=1" in text
                    self.silence, self.last = max(self.silence, time.monotonic()-self.last), time.monotonic()
            except BlockingIOError:
                pass
            if what():
                return True
            if self.process.poll() is not None:
                return False
            time.sleep(.1)
        self.silence = max(self.silence, time.monotonic()-self.last)
        return False

    def end(self, how=signal.SIGTERM):
        began = time.monotonic()
        self.process.send_signal(how)
        try:
            self.process.wait(20)
        except subprocess.TimeoutExpired:
            self.process.kill()
        return time.monotonic()-began

    def recover(self):
        env = dict(os.environ, PACIFIC_ADAPTIVE_HOME=str(self.home))
        return subprocess.run([PROGRAM.with_name("pacific-adaptive-recover")], env=env, capture_output=True, text=True, timeout=20).stdout


class Work:
    """Heavy work without a window, in a group of its own as a shell does it."""
    STEADY = [PROGRAM, "work", str(len(CORES)*2)]
    SHORT = ["/bin/sh", "-c", f"yes | head -1000000 | xargs -P {len(CORES)*2} -I{{}} /bin/sh -c 'i=0; while [ $i -lt 30000 ]; do i=$((i+1)); done'"]

    def __init__(self, words=STEADY):
        self.process = subprocess.Popen(words, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)

    @property
    def programs(self):
        """The cores of every program of the group that runs at the moment."""
        found = []
        for p in subprocess.run(["/usr/bin/pgrep", "-g", str(self.process.pid)], capture_output=True, text=True).stdout.split():
            try:
                found.append(len(os.sched_getaffinity(int(p))))
            except OSError:
                pass
        return found

    @property
    def cores(self):
        return [os.sched_getaffinity(int(t)) for t in os.listdir(f"/proc/{self.process.pid}/task")]

    def end(self):
        os.killpg(self.process.pid, signal.SIGTERM)
        self.process.wait(10)


def proved(system):
    return [dict(policy="reserve", date=0, system=system, unit="ms", what="", without=[2]*9, **{"with": [1]*9}, gain=.5, low=.4, high=.6, cost=.03, needed=.03, verdict="proved", conditions="")]


def opened(times):
    """How long a small program with a toolkit takes to start, in ms: on average, and the slowest."""
    found = []
    for _ in range(times):
        began = time.perf_counter()
        subprocess.run(["/usr/bin/python3", "-I", "-c", "import gi; gi.require_version('Gtk','4.0'); from gi.repository import Gtk"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        found.append((time.perf_counter()-began)*1000)
    return statistics.mean(found), max(found)


def daily(folder):
    s = Service(folder)
    check("it says that it is ready", s.wait(lambda: s.ready, 10))
    check("it tries the free cores by itself when the computer is calm", s.wait(lambda: s.read("trials"), 90), f"after {time.monotonic()-s.began:.0f} s")
    trial = (s.read("trials") or [{}])[0]
    check("the gain is proved", trial.get("verdict") == "proved", "gain {:.0f} %, cost {:.1f} %".format(100*trial.get("gain", 0), 100*trial.get("cost", 0)))
    check("the watchdog never had to wait long", s.silence < float(UNIT["WatchdogSec"])/4, f"{s.silence:.0f} of {UNIT['WatchdogSec']} s")
    check("nothing is counted as broken off", not any((s.read("begun") or {}).values()))
    s.wait(lambda: False, 3)            # calm again after the trial, so that it sleeps
    work, began = Work(), time.monotonic()
    check("during heavy work it frees cores", s.wait(lambda: s.state.get("changes"), 15), (s.state.get("changes") or [{}])[0].get("detail", ""))
    took = time.monotonic()-began
    check("soon after the work began", took < 7, f"{took:.1f} s")
    check("the work has left them", all(len(c) == len(CORES)-FREE for c in work.cores))
    freed = opened(24)
    s.wait(lambda: any(e["what"] in ("checked", "regression") for e in s.journal), 8)
    looked = [e for e in s.journal if e["what"] in ("checked", "regression")]
    check("it looks whether the change really helps, and it does", looked and looked[0]["what"] == "checked", "small steps {before:.2f} → {after:.2f} ms".format(**looked[0]) if looked else "it did not look")
    work.end()
    check("afterwards it takes the change back", s.wait(lambda: not s.state.get("changes") and not os.listdir(s.home/"open"), 12))
    took = s.end()
    check("it stops when it is told to", s.process.returncode == 0 and took < 3, f"{took:.1f} s")
    time.sleep(3)
    calm = opened(16)
    # How much is gained differs: a steady calculation is sometimes handled well by the scheduler alone. The gain is compared in "compile".
    check("meanwhile a small app opened as on a calm computer", freed[0] < calm[0]*1.15, f"on average {freed[0]:.0f} ms, calm {calm[0]:.0f} ms")


def system_of(folder):
    s = Service(folder, mode="observe")
    s.wait(lambda: s.state.get("system"), 10)
    s.end()
    return s.state.get("system") or s.journal[0]["detail"]


def compile(folder):
    s = Service(folder, trials=proved(system_of(folder)))
    s.wait(lambda: False, 5)
    for turn in (1, 2):
        work, began = Work(Work.SHORT), time.monotonic()
        yes = s.wait(lambda: s.state.get("changes"), 15)
        took = time.monotonic()-began
        check(f"it notices many short programs, time {turn}", yes and took < 7, f"{took:.1f} s")
        time.sleep(1)
        cores = work.programs
        check("those that start later leave the cores, too", len(cores) > len(CORES) and set(cores) == {len(CORES)-FREE}, f"{len(cores)} programs")
        freed = opened(24)
        work.end()
        check("afterwards it takes the change back", s.wait(lambda: not s.state.get("changes") and not os.listdir(s.home/"open"), 12))
    s.end()
    work = Work(Work.SHORT)             # the same without the engine
    time.sleep(4)
    without = opened(24)
    work.end()
    check("with the engine a small app opened faster", freed[0] < without[0]*.85, f"on average {without[0]:.0f} → {freed[0]:.0f} ms, the slowest {without[1]:.0f} → {freed[1]:.0f} ms")


def failures(folder):
    system = system_of(folder)
    key = "reserve "+system
    # trials that broke off twice are not tried a third time
    s = Service(folder, begun={key: 2})
    check("a trial that broke off twice is not repeated", not s.wait(lambda: s.state.get("doing"), 27) and s.process.poll() is None)
    check("and it says so", any(f["id"] == "trial-reserve" for f in s.state.get("findings", [])))
    s.end()
    # the engine dies in the middle of a trial
    s = Service(folder)
    s.wait(lambda: s.ready, 10)
    s.choose("trial reserve")
    check("a trial that the user asks for begins at once", s.wait(lambda: s.state.get("doing"), 8))
    time.sleep(3)
    s.end(signal.SIGKILL)
    check("a trial that ends the engine is counted", s.read("begun") == {key: 1}, str(list((s.read("begun") or {}).values())))
    time.sleep(.5)
    check("its heavy work ends with it", not subprocess.run(["/usr/bin/pgrep", "-f", f"{PROGRAM} work"], capture_output=True).stdout)
    # it is stopped in the middle of a trial
    s = Service(folder)
    s.wait(lambda: s.ready, 10)
    s.choose("trial reserve")
    s.wait(lambda: s.state.get("doing"), 8)
    time.sleep(3)
    took = s.end()
    check("it can be stopped during a trial, and that counts as no failure", s.process.returncode == 0 and took < 10 and not any((s.read("begun") or {}).values()), f"{took:.1f} s")
    # it dies while cores are kept free
    s = Service(folder, trials=proved(system))
    work = Work()
    check("cores are freed", s.wait(lambda: s.state.get("changes"), 15))
    s.end(signal.SIGKILL)
    check("after a crash the work still lacks them", all(len(c) == len(CORES)-FREE for c in work.cores))
    said = s.recover()
    check("the recovery program gives them back", all(c == CORES for c in work.cores) and not os.listdir(s.home/"open"), said.strip().splitlines()[-1] if said.strip() else "")
    work.end()


if __name__ == "__main__":
    what = sys.argv[1] if len(sys.argv) > 1 else ""
    if what not in ("daily", "compile", "failures"):
        sys.exit(__doc__)
    if not PROGRAM.exists():
        sys.exit("Build it first: ./build.py engine")
    if UNIT.get("RestrictAddressFamilies") != "AF_UNIX":
        sys.exit("The unit has other limits than this test. Change limits() with it.")
    with tempfile.TemporaryDirectory(prefix="adaptive-") as folder:
        globals()[what](folder)
    print("All of it works" if good else "Something is wrong")
    sys.exit(not good)
