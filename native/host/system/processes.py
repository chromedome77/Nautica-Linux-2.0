"""Activity Monitor samples. Reads only; process_control.py is the one part that acts on a process.

The words that a process was started with can hold secrets. Only the name of its script or module crosses into the session. The inspector gets the program's file, folder and open files of one process that the person chose.
"""
import os
from pathlib import Path
import pwd
import re
import time

from host.system import process_apps
from host.system import process_control
from host.system import process_devices
from host.core.safety import bounded_file

PROC = Path("/proc")
HZ = os.sysconf("SC_CLK_TCK")
PAGE = os.sysconf("SC_PAGE_SIZE")
LIMIT = 4096
SOON = 0.8      # an earlier request gets the same answer again
KERNEL = 0x00200000


def text(value, most=96):
    """One field of an answer: no control characters and nothing endless."""
    return re.sub(r"[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]", "?", str(value))[:most] or "?"


def process(data):
    # comm can include tabs, spaces, newlines and parentheses.
    name, sep, fields = data.rpartition(b") ")
    if not sep:
        raise ValueError
    label = name.split(b"(", 1)[1]
    name = re.sub(rb"[^ -~]", b"?", label[:48]).decode() or "?"
    v = fields.split()  # state is field 3
    return dict(name=name, state=v[0].decode()[:1], parent=int(v[1]), kernel=bool(int(v[6]) & KERNEL), ticks=int(v[11])+int(v[12]),
                nice=int(v[16]), threads=int(v[17]), start=int(v[19]), rss=max(0, int(v[21]))*PAGE)


def read(path, limit=65536):
    """Kernel files say that they are empty, so the size can only be bounded while reading."""
    return bounded_file(path, limit)


def fields(data, *names):
    """Numbers after words such as b"VmRSS:", or -1."""
    found = dict.fromkeys(names, -1)
    for line in data.splitlines():
        key, _, rest = line.partition(b":")
        if key in found:
            word = rest.split()
            if word and word[0].isdigit():
                found[key] = int(word[0])
    return [found[n] for n in names]


def rate(new, old, seconds):
    return max(0, new-old)/seconds if seconds > 0 else 0


def memory_sample():
    names = b"MemTotal MemAvailable MemFree Shmem SReclaimable AnonPages Buffers Cached Zswap SwapTotal SwapFree".split()
    total, available, free, shared, slab, own, buffers, cached, squeezed, swap, unswapped = (
        max(0, n)*1024 for n in fields(read(PROC/"meminfo"), *names))
    files = cached+buffers+slab-min(shared, cached)
    used = total-min(total, free+files)
    for n in range(8):
        try:
            squeezed += int(Path(f"/sys/block/zram{n}/mm_stat").read_text().split()[2])
        except (OSError, ValueError, IndexError):
            break
    app = min(used-min(used, squeezed), own+shared)
    wired = used-app-min(used-app, squeezed)
    waits = {"some": [0, 0, 0], "full": [0, 0, 0]}
    try:
        for line in read(PROC/"pressure/memory").decode().splitlines():
            word = line.split()
            waits[word[0]] = [float(w.partition("=")[2]) for w in word[1:4]]
    except (OSError, ValueError, KeyError, IndexError):
        pass
    part = available/total if total else 1
    level = 2 if waits["full"][0] >= 5 or part < .04 else 1 if waits["some"][0] >= 5 or part < .1 else 0
    numbers = (total, available, used, files, swap-min(swap, unswapped), swap, app, wired, min(used, squeezed), level,
               *waits["some"], *waits["full"])
    return numbers


class Controller:
    def __init__(self):
        self.stamp = 0
        self.known, self.labels = {}, {}
        self.last, self.asked = "", None
        self.ticks = []
        self.traffic = None
        self.users = {}
        self.sockets, self.closed = {}, {}
        self.apps = self.card = self.guard = None
        self.awake = (-100, set())
        self.drives = (-100, [])
        self.notice = ""
        self.serial = 0
        self.small = set()

    def prepare(self):
        """Only when somebody opens Activity Monitor."""
        self.apps, self.card, self.guard = process_apps.Apps(), process_devices.Card(), process_control.Guard()
        base = Path("/sys/block")
        self.disks = {n.encode() for n in os.listdir(base) if (base/n/"device").exists()}
        base = Path("/sys/class/net")
        self.wires = {n.encode() for n in os.listdir(base) if (base/n/"device").exists()}
        try:
            for part in Path("/sys/devices/cpu_atom/cpus").read_text().strip().split(","):
                first, _, final = part.partition("-")
                self.small.update(range(int(first), int(final or first)+1))
        except (OSError, ValueError):
            pass

    def handle(self, packet, stopped):
        answer = "error\n"
        for request in packet.split(b";")[:8]:  # two quick requests can arrive as one packet
            words = request.decode("ascii").split("\t")
            if words[0] == "sample" and len(words) == 3:
                answer = self.sample(int(words[1]), int(words[2]), stopped)
            elif words[0] == "drives" and len(words) == 1:
                self.drives = (time.monotonic(), process_devices.drives())
                self.asked = None
                answer = self.last or "error\n"
            elif words[0] in process_control.ACTIONS and len(words) == 2:
                targets = []
                for target in words[1].split(","):
                    pid, start = target.split(":")
                    if not (pid.isdecimal() and start.isdecimal()):
                        raise ValueError
                    targets.append((int(pid), int(start)))
                if not self.guard:
                    self.prepare()
                done, trouble = process_control.act(words[0], targets, self.guard)
                self.serial += 1
                self.notice = f"act\t{self.serial}\t{words[0]}\t{done}\t{trouble or '-'}\n"
                self.asked = None
                answer = self.last or "error\n"
                if self.last:                   # the result now, the new list with the next sample
                    answer = self.last = "".join(r for r in self.last.splitlines(True) if not r.startswith("act\t"))+self.notice
            elif request:
                return "error\n"
        return answer

    # ---- the computer as a whole
    def processors(self, seconds):
        rows, now = [], []
        for line in read(PROC/"stat", 1 << 20).splitlines():
            if not line.startswith(b"cpu"):
                break
            now.append([int(n) for n in line.split()[1:9]])
        for i, new in enumerate(now):
            old = self.ticks[i] if len(self.ticks) == len(now) else new
            d = [max(0, a-b) for a, b in zip(new, old)]
            total = sum(d)
            user, system = (100*(d[0]+d[1])/total, 100*(d[2]+d[5]+d[6]+d[7])/total) if total else (0, 0)
            rows.append(f"{user:.1f}\t{system:.1f}")
        self.ticks = now
        load = read(PROC/"loadavg").split()[:3]
        up = float(read(PROC/"uptime").split()[0])
        out = f"cpu\t{rows[0]}\t"+"\t".join(x.decode() for x in load)+f"\t{up:.0f}\t{process_devices.heat()}\n"
        return out+"".join(f"core\t{r}\t{int(i in self.small)}\n" for i, r in enumerate(rows[1:]))

    def memory(self):
        return "mem\t"+"\t".join(map(str, memory_sample()))+"\n"

    def flows(self, seconds):
        disk, net = [0]*4, [0]*4                # count in, count out, bytes in, bytes out
        for line in read(PROC/"diskstats", 1 << 20).splitlines():
            w = line.split()
            if len(w) > 10 and w[2] in self.disks:
                for i, n in enumerate((int(w[3]), int(w[7]), int(w[5])*512, int(w[9])*512)):
                    disk[i] += n
        for line in read(PROC/"net/dev", 1 << 20).splitlines():
            name, _, rest = line.partition(b":")
            w = rest.split()
            if name.strip() in self.wires and len(w) > 9:
                for i, n in enumerate((w[1], w[9], w[0], w[8])):
                    net[i] += int(n)
        old = self.traffic or (disk, net)
        self.traffic = disk, net
        out = ""
        for kind, new, was in (("disk", disk, old[0]), ("net", net, old[1])):
            out += kind+"\t"+"\t".join(map(str, new))+"\t"+"\t".join(f"{rate(a, b, seconds):.0f}" for a, b in zip(new, was))+"\n"
        return out

    # ---- processes
    def user(self, uid):
        if uid not in self.users:
            try:
                self.users[uid] = text(pwd.getpwuid(uid).pw_name, 32)
            except KeyError:
                self.users[uid] = str(uid)
        return self.users[uid]

    def label(self, pid, start, comm):
        key = pid, start
        found = self.labels.get(key)
        if found and found[2] == comm:          # a process can become another program
            return found
        words, path = [], ""
        try:
            words = [w.decode(errors="replace") for w in read(PROC/str(pid)/"cmdline", 1 << 22).split(b"\0")][:64]
        except (OSError, ValueError):
            pass
        try:
            path = os.readlink(PROC/str(pid)/"exe")
        except OSError:
            path = words[0] if words and words[0].startswith("/") else ""
        self.labels[key] = (*self.apps.describe(comm, [w for w in words if w], path), comm)
        return self.labels[key]

    def talk(self, rows):
        """The kernel counts for each open connection. Closed ones keep what was seen last."""
        open_now = process_devices.connections()
        now = {i: (self.sockets[i][0], v) for i, v in open_now.items() if i in self.sockets}
        if len(now) < len(open_now):            # find whose the new ones are; only the person's own can be asked
            for p in rows:
                if not p["mine"]:
                    continue
                folder = f"/proc/{p['pid']}/fd"
                try:
                    for fd in os.listdir(folder):
                        try:
                            target = os.readlink(folder+"/"+fd)
                        except OSError:
                            continue
                        if target.startswith("socket:["):
                            inode = int(target[8:-1])
                            if inode in open_now and inode not in now:
                                now[inode] = ((p["pid"], p["start"]), open_now[inode])
                except OSError:
                    continue
        for i, (key, last) in self.sockets.items():
            if i not in now:
                self.closed[key] = [a+b for a, b in zip(self.closed.get(key, (0,)*4), last)]
        self.sockets = now
        totals = {k: list(v) for k, v in self.closed.items()}
        for key, last in now.values():
            totals[key] = [a+b for a, b in zip(totals.get(key, (0,)*4), last)]
        alive = set()
        for p in rows:
            if p["mine"]:
                key = p["pid"], p["start"]
                alive.add(key)
                p["talk"] = totals.get(key, (0,)*4)
        self.closed = {k: v for k, v in self.closed.items() if k in alive}

    def processes(self, seconds, stopped):
        me, rows, fresh, kernel, truncated = os.getuid(), [], {}, None, False
        pids = [int(n) for n in os.listdir(PROC) if n.isdecimal()]
        if len(pids) > LIMIT:
            pids, truncated = sorted(pids)[:LIMIT], True
        kernel = dict(pid=0, parent=0, start=0, name="kernel_task", app="", user="root", kind="system", mine=False, state="S",
                      threads=0, cpu=0, time=0, wakes=0, memory=-1, files=-1, read=-1, written=-1, rr=0, wr=0, nice=0)
        parents = {}
        # What began after the last sample had used nothing by then.
        started, since = (0, 0, 0, 0, 0), float(read(PROC/"uptime").split()[0])-seconds if seconds > 0 else float("inf")
        for pid in pids:
            if stopped():
                return [], False
            base = f"/proc/{pid}/"
            try:
                p = process(read(base+"stat", 8192))
                old = self.known.get((pid, p["start"])) or (started if p["start"]/HZ >= since else None)
                cpu = 100*(p["ticks"]-old[0])/HZ/seconds if old and seconds > 0 else 0
                parents[pid] = p["parent"]
                if p["kernel"]:
                    fresh[pid, p["start"]] = p["ticks"], 0, 0, 0, 0
                    kernel["threads"] += 1
                    kernel["cpu"] += cpu
                    kernel["time"] += p["ticks"]/HZ
                    continue
                uid, own, swapped, wakes = fields(read(base+"status"), b"Uid", b"RssAnon", b"VmSwap", b"voluntary_ctxt_switches")
            except (IndexError, OSError, ValueError):
                continue                        # exited between enumeration and sampling
            p.update(pid=pid, mine=uid == me, user=self.user(uid), kind="mine" if uid == me else "system" if uid < 1000 else "other",
                     cpu=max(0, cpu), time=p["ticks"]/HZ, memory=(max(0, own)+max(0, swapped))*1024)
            if p["threads"] > 1:
                wakes = 0                       # each thread counts for itself
                try:
                    for thread in os.listdir(base+"task"):
                        data = read(f"{base}task/{thread}/status")
                        at = data.rfind(b"\nvoluntary_ctxt_switches:")
                        wakes += int(data[at+25:].split(None, 1)[0]) if at >= 0 else 0
                except (OSError, ValueError, IndexError):
                    pass
            p["wakes"] = max(0, wakes-old[1]) if old else 0
            p["files"] = p["read"] = p["written"] = -1
            if p["mine"]:
                try:
                    p["files"] = os.stat(base+"fd").st_size
                    p["read"], p["written"] = fields(read(base+"io"), b"read_bytes", b"write_bytes")
                except (OSError, ValueError):
                    pass
            p["rr"] = rate(p["read"], old[2], seconds) if old and p["read"] >= 0 <= old[2] else 0
            p["wr"] = rate(p["written"], old[3], seconds) if old and p["written"] >= 0 <= old[3] else 0
            fresh[pid, p["start"]] = p["ticks"], wakes, p["read"], p["written"], old[4] if old else 0
            p["comm"] = p["name"]
            p["name"], p["app"], _ = self.label(pid, p["start"], p["name"])
            rows.append(p)
        self.talk(rows)
        load = self.card.processes()
        now = time.monotonic()
        if now-self.awake[0] > 10:
            self.awake = now, process_devices.awake()
        by = {p["pid"]: p for p in rows}
        for p in rows:
            busy, p["gpumemory"] = load.get(p["pid"], (0, -1))
            p["gpu"] = busy
            key = p["pid"], p["start"]
            v = fresh[key]
            p["gputime"] = v[4]+busy/100*max(0, seconds)
            fresh[key] = (*v[:4], p["gputime"])
            p["group"] = 0                      # the topmost process of the app that it belongs to
            at, seen = p, set()
            while at and at["pid"] not in seen:
                seen.add(at["pid"])
                if at["app"]:
                    p["group"] = at["pid"]
                    name = at["app"]
                    above = by.get(at["parent"])
                    while above and above["app"] == name and above["pid"] not in seen:
                        seen.add(above["pid"])
                        p["group"], above = above["pid"], by.get(above["parent"])
                    break
                at = by.get(at["parent"])
            if p["app"] and p["name"] == p["app"] and p["group"] != p["pid"]:
                p["name"] += " Helper"
        self.known = fresh
        self.labels = {k: v for k, v in self.labels.items() if k in fresh}
        up = float(read(PROC/"uptime").split()[0])
        for p in rows:
            life = up-p["start"]/HZ
            p["energy"] = p["cpu"]+p["gpu"]+(p["wakes"]/seconds/50 if seconds > 0 else 0)
            p["average"] = 100*p["time"]/life if life > 1 else 0
            p["awake"] = p["pid"] in self.awake[1]
            p["control"] = p["mine"] and not self.guard.protects(p["pid"], parents, p["comm"])
        kernel.update(gpu=0, gputime=0, gpumemory=-1, group=0, awake=False, control=False, energy=kernel["cpu"],
                      average=100*kernel["time"]/up if up else 0)
        return rows+[kernel], truncated

    def detail(self, pid, start):
        """What only the inspector shows."""
        base = f"/proc/{pid}/"
        try:
            stat = read(base+"stat", 8192)
            if process(stat)["start"] != start:
                raise ValueError
            v = stat.rpartition(b") ")[2].split()
            resident, own, files, shared, swapped, virtual, wanted, forced = fields(read(base+"status"), b"VmRSS", b"RssAnon", b"RssFile",
                b"RssShmem", b"VmSwap", b"VmSize", b"voluntary_ctxt_switches", b"nonvoluntary_ctxt_switches")
        except (OSError, ValueError, IndexError):
            return f"gone\t{pid}\t{start}\n"

        def link(name):
            try:
                return text(os.readlink(base+name), 512)
            except OSError:
                return "-"
        try:
            part = fields(read(base+"smaps_rollup"), b"Pss")[0]
        except (OSError, ValueError):
            part = -1
        kb = [n*1024 if n >= 0 else -1 for n in (resident, virtual, max(0, files)+max(0, shared), own, part, swapped)]
        began = time.time()-float(read(PROC/"uptime").split()[0])+start/HZ
        out = "detail\t"+"\t".join(map(str, (pid, start, int(v[2]), int(v[3]), int(began), link("exe"), link("cwd"), *kb,
                                              int(v[7]), int(v[9]), max(0, wanted)+max(0, forced))))+"\n"
        try:
            for fd in sorted(os.listdir(base+"fd"), key=int)[:512]:
                out += f"open\t{fd}\t{link('fd/'+fd)}\n"
        except OSError:
            out += "open\t-1\t-\n"
        return out

    def sample(self, pid, start, stopped):
        now = time.monotonic()
        since = now-self.stamp if self.stamp else 0
        if self.last and since < SOON and self.asked == (pid, start):
            return self.last
        if not self.apps:
            self.prepare()
        seconds = since if 0 < since < 30 else 0
        out = self.processors(seconds)+self.memory()+self.flows(seconds)
        card = self.card.read()
        if card:
            out += "gpu\t"+text(card[0])+"\t"+"\t".join(f"{n:.1f}" if isinstance(n, float) else str(n) for n in card[1:])+"\n"
        rows, truncated = self.processes(seconds, stopped)
        if stopped():
            return ""
        self.stamp, self.asked = now, (pid, start)
        for p in rows:
            talk = p.get("talk", (-1,)*4)
            out += "p\t"+"\t".join(map(str, (
                p["pid"], p["start"], p["parent"], p["group"], text(p["name"], 80), text(p["app"], 80) if p["app"] else "-", p["user"], p["kind"],
                p["state"], int(p["control"]), int(p["awake"]), p["nice"], p["threads"], f"{p['cpu']:.1f}", f"{p['time']:.2f}", p["wakes"],
                p["memory"], p["files"], f"{p['energy']:.1f}", f"{p['average']:.2f}", p["read"], p["written"], f"{p['rr']:.0f}", f"{p['wr']:.0f}",
                *talk, p["gpu"], f"{p['gputime']:.2f}", p["gpumemory"])))+"\n"
        if pid > 0:
            out += self.detail(pid, start)
        for d in self.drives[1]:
            out += "drive\t"+text(d["model"] or "Drive")+"\t"+"\t".join(str(d[k]) for k in (
                "kind", "size", "life", "spare", "heat", "written", "read", "hours", "starts", "unsafe", "errors", "bad", "failing"))+"\n"
        self.last = f"sample\t{time.time():.0f}\t{seconds:.2f}\t{int(truncated)}\t{int(process_control.allowed())}\t{int(process_control.reversible())}\n"+out+self.notice
        return self.last
