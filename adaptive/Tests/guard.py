#!/usr/bin/python3 -I
"""Tests the watchdog with programs that really take memory (about 40 s). It gets figures of a computer with 8 GB that only exists on paper,
and sees nothing but the programs of this test, so nothing else on this computer can be paused or ended.

    Tests/guard.py            all cases, several at a time
"""
import concurrent.futures
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import tempfile
import threading
import time

HERE = Path(__file__).resolve().parent.parent
TOTAL, FREE = 8000, 1600        # MB, on paper


def reading(pid):
    try:
        s = dict(l.split(":", 1) for l in Path(f"/proc/{pid}/status").read_text().splitlines())
        return (int(s["RssAnon"].split()[0])+int(s["VmSwap"].split()[0]))/1024, s["State"].split()[0]
    except (OSError, KeyError, ValueError):
        return 0, "gone"


class Computer:
    def __init__(self, folder, **programs):
        self.home = Path(tempfile.mkdtemp(dir=folder))
        shutil.copy(HERE/"build/pacific-adaptive-guard", self.home/"guard")
        (self.home/"pacific-adaptive-tell").write_text(f'#!/bin/sh\necho "$@" >> "{self.home}/told"\n')
        (self.home/"pacific-adaptive-tell").chmod(0o755)
        self.leader = subprocess.Popen(["/usr/bin/sleep","90"], process_group=0)
        self.programs, self.least, self.over = {}, FREE, False
        self.figures()
        threading.Thread(target=self.watch, daemon=True).start()
        self.guard = subprocess.Popen([str(self.home/"guard")], stdout=subprocess.DEVNULL, env={"PACIFIC_ADAPTIVE_HOME":str(self.home), "PACIFIC_GUARD_ONLY":str(self.leader.pid), "PACIFIC_GUARD_MEMORY":str(self.home/"meminfo")})
        for name, (start, speed, most) in programs.items():
            self.start(name, start, speed, most)

    def start(self, name, start, speed, most):
        file = self.home/name.rstrip("0123456789")
        if not file.exists():
            shutil.copy(HERE/"build/runaway", file)
        self.programs[name] = subprocess.Popen([str(file),str(start),str(speed),str(most)], process_group=self.leader.pid)

    def figures(self):
        left = FREE-sum(reading(p.pid)[0] for p in list(self.programs.values()))
        self.least = min(self.least, left)
        (self.home/"new").write_text(f"MemTotal: {TOTAL*1024} kB\nMemAvailable: {max(0, int(left*1024))} kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\n")
        os.replace(self.home/"new", self.home/"meminfo")

    def watch(self):
        while not self.over:
            self.figures()
            time.sleep(0.004)

    def state(self, name):
        p = self.programs[name]
        return "ended" if p.poll() is not None else "paused" if reading(p.pid)[1] == "T" else "runs"

    def wait(self, name, state, seconds=12):
        end = time.time()+seconds
        while time.time() < end:
            if self.state(name) == state:
                return True
            time.sleep(0.02)
        return False

    def told(self):
        f = self.home/"told"
        return [l.split() for l in f.read_text().splitlines()] if f.exists() else []

    def close(self):
        self.over = True
        for p in (self.guard, *self.programs.values(), self.leader):
            if p.poll() is None:
                p.send_signal(signal.SIGCONT); p.kill()
            p.wait()


def quiet(c):
    c.start("worker", 300, 100, 500)
    time.sleep(7)
    return c.state("worker") == "runs" and not c.told(), f"at least {c.least:.0f} MB were left"

def runaway(c):
    c.start("runaway", 10, 500, 3000)
    a = c.wait("runaway","paused")
    left = c.least
    time.sleep(2)
    return a and c.state("runaway") == "paused" and [t[:2] for t in c.told()][-1] == ["paused","runaway"] and left > 0.03*TOTAL, f"paused with {left:.0f} MB left"

def fast(c):
    c.start("runaway", 10, 20000, 3000)
    a = c.wait("runaway","paused",4) or c.state("runaway") == "ended"
    return a and c.least > 0, f"{c.state('runaway')} with {c.least:.0f} MB left"

def innocent(c):
    c.start("steady", 900, 0, 900)
    time.sleep(6)
    c.start("runaway", 10, 200, 3000)
    a = c.wait("runaway","paused")
    return a and c.state("steady") == "runs", "the larger one kept running"

def again(c):
    c.start("runaway", 10, 400, 3000)
    a = c.wait("runaway","paused")
    c.programs["runaway"].send_signal(signal.SIGCONT)
    b = c.wait("runaway","ended")
    return a and b and c.least > 0 and [t[0] for t in c.told()][-1] == "ended", f"continued, then ended with {c.least:.0f} MB left"

def many(c):
    for n in range(8):
        c.start(f"compiler{n}", 5, 45, 1000)
    a = all(c.wait(f"compiler{n}","paused") for n in range(8))
    return a, f"all eight paused, one notification: {sum(t[0] == 'paused' for t in c.told())}"

def desktop(c):
    c.start("labwc", 10, 400, 2500)
    time.sleep(7)
    return c.state("labwc") == "runs" and not any(t[0] in ("paused","ended") for t in c.told()), f"with {c.least:.0f} MB left it was still not touched"

def beside(c):
    c.start("steady", 500, 0, 500)
    time.sleep(5)
    c.start("labwc", 10, 400, 2500)
    a = c.wait("steady","ended",8)
    return a and c.state("labwc") == "runs", "the largest ordinary program was ended instead of the desktop"

def journal(c):
    c.start("runaway", 10, 500, 3000)
    c.wait("runaway","paused")
    time.sleep(1.5)
    lines = [json.loads(l) for l in (c.home/"journal.jsonl").read_text().splitlines()]
    now = json.loads((c.home/"live/guard.json").read_text())
    return any(l["what"] == "paused" for l in lines) and now["paused"] == ["runaway"], "journal and state can be read"


if __name__ == "__main__":
    subprocess.run(["cc","-O2","-o",str(HERE/"build/runaway"),str(HERE/"Tests/runaway.c")], check=True)
    good = True
    with tempfile.TemporaryDirectory(prefix="guard-", dir=os.environ.get("TMPDIR")) as folder:
        def one(case):
            c = Computer(folder)
            try:
                return case.__name__, *case(c)
            finally:
                c.close()
        with concurrent.futures.ThreadPoolExecutor(3) as pool:
            for name, yes, more in pool.map(one, (quiet, runaway, fast, innocent, again, many, desktop, beside, journal)):
                good &= bool(yes)
                print(("ok   " if yes else "BAD  ")+f"{name:9} {more}", flush=True)
    raise SystemExit(not good)
