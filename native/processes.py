"""Read-only Activity Monitor samples. Never inspect command lines, paths or environments."""
import itertools
import os
from pathlib import Path
import re
import time

from safety import bounded_file

PROC = Path("/proc")
HZ = os.sysconf("SC_CLK_TCK")
PAGE = os.sysconf("SC_PAGE_SIZE")
LIMIT = 4096


def process(data):
    # comm can include tabs, spaces, newlines and parentheses.
    name, sep, fields = data.rpartition(b") ")
    if not sep:
        raise ValueError
    label = name.split(b"(", 1)[1]
    name = re.sub(rb"[^ -~]", b"?", label[:48]).decode() or "?"
    values = fields.split()  # state is field 3
    return (name, int(values[19]), int(values[11])+int(values[12]),
            max(0, int(values[21]))*PAGE, int(values[17]))


class Controller:
    def __init__(self):
        self.stamp = 0
        self.previous = {}
        self.last = ""
        self.cpu = None

    def handle(self, packet, stopped):
        if packet != b"sample":
            return "error\n"
        now = time.monotonic()
        elapsed = now-self.stamp
        if self.last and elapsed < 1:
            return self.last
        memory = {}
        for line in bounded_file(PROC/"meminfo", 16384).splitlines():
            if line.startswith((b"MemTotal:", b"MemAvailable:")):
                memory[line.split(b":")[0]] = int(line.split()[1])*1024
        with (PROC/"stat").open("rb") as file:
            ticks = list(map(int, file.readline(2048).split()[1:9]))
        total, idle = sum(ticks), ticks[3]+ticks[4]
        load = -1
        if self.cpu and total > self.cpu[0]:
            load = min(100, max(0, round(100*(1-(idle-self.cpu[1])/(total-self.cpu[0])))))
        seen, rows = {}, []
        truncated = False
        with os.scandir(PROC) as entries:
            for entry in itertools.islice((e for e in entries if e.name.isdecimal()), LIMIT+1):
                if stopped():
                    return ""
                if len(seen) >= LIMIT:
                    truncated = True
                    break
                try:
                    uid = entry.stat(follow_symlinks=False).st_uid
                    name, start, used, rss, threads = process(bounded_file(Path(entry.path)/"stat", 8192))
                except (IndexError, OSError, ValueError):
                    continue  # exited between enumeration and sampling
                key = (entry.name, start)
                seen[key] = used
                percent = -1
                if key in self.previous and elapsed < 10:
                    percent = round(1000*max(0, used-self.previous[key])/(HZ*elapsed))
                owner = "Me" if uid == os.getuid() else "System" if uid == 0 else str(uid)
                rows.append(f"{entry.name}\t{name}\t{owner}\t{percent}\t{rss}\t{threads}\n")
        self.previous, self.stamp, self.cpu = seen, now, (total, idle)
        self.last = f"{load}\t{memory[b'MemTotal']}\t{memory[b'MemAvailable']}\t{int(truncated)}\n"+"".join(rows)
        return self.last
