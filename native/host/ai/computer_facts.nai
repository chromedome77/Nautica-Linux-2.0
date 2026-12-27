"""One page of facts about this computer for Pacific AI.

Only numbers, dates, known accounts, addresses and plain program names get onto the page. Every part is read by itself:
what can't be read is left out or called unknown, never guessed. Nothing here can change anything."""
import grp
import ipaddress
import json
import os
from pathlib import Path
import plistlib
import pwd
import re
import socket
import subprocess
import time
from host.core import safety
from host.ai.knowledge import DAY, NAME, ports, unusual

ENV = {"PATH": "/usr/bin", "LANG": "C.UTF-8"}
SERVICES = {22: "SSH, remote terminal", 53: "name lookup", 80: "web page", 139: "Windows file sharing", 443: "secure web page", 445: "Windows file sharing",
            631: "printing", 1900: "device search", 3389: "Windows remote desktop", 5353: "device names (mDNS)", 5355: "device names (LLMNR)",
            5900: "screen sharing", 11434: "Ollama, local AI", 27036: "Steam local play", 27037: "Steam local play", 27060: "Steam"}


def run(*args, timeout=4, check=True, limit=1024*1024):
    return safety.output(list(args), timeout=timeout, env=ENV, check=check, limit=limit).decode("utf-8", "replace")


def read(path, limit=65536):
    # Files of /proc and /sys have no size. They are read, not followed.
    fd = os.open(path, os.O_RDONLY | os.O_CLOEXEC | os.O_NONBLOCK)
    try:
        return os.read(fd, limit).decode("utf-8", "replace")
    finally:
        os.close(fd)


def when(stamp, now):
    if not stamp:
        return "never"
    local = time.localtime(stamp)
    day = "today" if local[:3] == time.localtime(now)[:3] else "yesterday" if local[:3] == time.localtime(now-DAY)[:3] else time.strftime("%a %d %b %Y", local)
    return day+time.strftime(" %H:%M", local)


def many(count, word):
    return f"{count} {word}{'' if count == 1 else 's'}"


def port_name(protocol, port):
    return f"{protocol} {port}"+(f" ({SERVICES[port]})" if port in SERVICES else "")


# -- values, also kept each hour ---------------------------------------------------------------
def measures():
    values = {}
    try:
        memory = dict(re.findall(r"^(\w+):\s+(\d+) kB$", read("/proc/meminfo"), re.M))
        values["memory used GB"] = round((int(memory["MemTotal"])-int(memory["MemAvailable"]))/1048576, 1)
        values["swap used GB"] = round((int(memory["SwapTotal"])-int(memory["SwapFree"]))/1048576, 1)
    except (OSError, KeyError, ValueError):
        pass
    try:
        values["load per processor core %"] = round(float(read("/proc/loadavg").split()[0])*100/os.cpu_count())
    except (OSError, ValueError, IndexError):
        pass
    for folder in sorted(Path("/sys/class/hwmon").glob("hwmon*")):
        try:
            kind = read(folder/"name").strip()
            label = {"coretemp": "processor °C", "k10temp": "processor °C", "nvme": "disk °C"}.get(kind)
            if label:
                values[label] = max(values.get(label, 0), int(read(folder/"temp1_input"))/1000)
        except (OSError, ValueError):
            continue
    try:
        disk = os.statvfs("/")
        values["disk free GB"] = round(disk.f_bavail*disk.f_frsize/1e9)
    except OSError:
        pass
    return values


def graphics():
    rows = []
    if not Path("/proc/driver/nvidia/version").exists():
        return rows
    for line in run("/usr/bin/nvidia-smi", "--query-gpu=name,temperature.gpu,memory.used,memory.total,utilization.gpu,power.draw,driver_version",
                    "--format=csv,noheader,nounits").splitlines()[:4]:
        part = [p.strip() for p in line.split(",")]
        if len(part) == 7 and re.fullmatch(r"[\w .()+-]{1,60}", part[0]):
            rows.append(f"{part[0]}: {part[1]} °C, {part[4]} % busy, {part[2]} of {part[3]} MB graphics memory used, {part[5]} W, driver {part[6]}")
    return rows


def programs(pause=0.4):
    """The programs that use the most memory and processor time right now, those with the same name together."""
    def look():
        found = {}
        for folder in Path("/proc").iterdir():
            if not folder.name.isdigit():
                continue
            try:
                text = read(folder/"stat", 2048)
                name, rest = text[text.index("(")+1:text.rindex(")")], text[text.rindex(")")+2:].split()
                found[folder.name] = name if NAME.fullmatch(name.replace(" ", "-")) else "a program", int(rest[11])+int(rest[12]), int(rest[21])
            except (OSError, ValueError, IndexError):
                continue
        return found
    before, start = look(), time.monotonic()
    time.sleep(pause)
    after, seconds = look(), time.monotonic()-start
    memory, busy, tick, page = {}, {}, os.sysconf("SC_CLK_TCK"), os.sysconf("SC_PAGE_SIZE")
    for pid, (name, ticks, pages) in after.items():
        memory[name] = memory.get(name, 0)+pages*page
        if pid in before:
            busy[name] = busy.get(name, 0)+(ticks-before[pid][1])/tick/seconds*100
    top = lambda d: sorted(d.items(), key=lambda x: -x[1])[:7]
    return ("most memory: "+", ".join(f"{n} {v/1e9:.1f} GB" for n, v in top(memory) if v > 5e7),
            "most processor time (100 % is one core): "+(", ".join(f"{n} {v:.0f} %" for n, v in top(busy) if v >= 1) or "nothing worth naming"))


# -- protection --------------------------------------------------------------------------------
def firewall():
    settings = {}
    for name in ("/etc/ufw/ufw.conf", "/etc/default/ufw"):
        for line in read(name).splitlines():
            if match := re.fullmatch(r'(ENABLED|DEFAULT_INPUT_POLICY|DEFAULT_FORWARD_POLICY|DEFAULT_OUTPUT_POLICY)="?([A-Za-z]+)"?', line.strip()):
                settings[match[1]] = match[2].lower()
    active = run("/usr/bin/systemctl", "is-active", "ufw.service", check=False).strip() == "active"
    word = {"drop": "blocked without an answer", "reject": "refused", "accept": "allowed"}
    on = active and settings.get("ENABLED") == "yes"
    return (f"firewall (UFW): {'on' if on else 'OFF'}; connections from outside: {word.get(settings.get('DEFAULT_INPUT_POLICY'), 'unknown')} unless a rule allows them; "
            f"connections this computer opens: {word.get(settings.get('DEFAULT_OUTPUT_POLICY'), 'unknown')}")


def rules():
    from host.network import firewall_service
    found, complete = firewall_service.saved_rules("yes")
    if not found:
        return "firewall rules: can only be read by an administrator" if not complete else "firewall rules: no exceptions"
    return "firewall rules: "+many(len(found), "exception")


def posture():
    rows = []
    try:
        secure = list(Path("/sys/firmware/efi/efivars").glob("SecureBoot-*"))
        rows.append("Secure Boot: "+(("on" if safety.bounded_file(secure[0], 16)[-1] == 1 else "off (it is switched on in the computer's firmware, not in System Settings)") if secure else "unknown"))
    except (OSError, ValueError, IndexError):
        rows.append("Secure Boot: unknown")
    try:
        tree = json.loads(run("/usr/bin/lsblk", "-J", "-o", "TYPE,MOUNTPOINTS"))["blockdevices"]

        def coded(items, inside=False):
            return any(("/" in (d.get("mountpoints") or []) and (inside or d["type"] == "crypt")) or
                       coded(d.get("children") or [], inside or d["type"] == "crypt") for d in items)
        rows.append("the disk with the system is "+("encrypted" if coded(tree) else "NOT encrypted (whoever takes the disk can read it; this can only be changed by installing the system again, not in System Settings)"))
    except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError):
        pass
    people = [p.pw_name for p in pwd.getpwall() if 1000 <= p.pw_uid < 60000 and not p.pw_shell.endswith(("nologin", "false"))]
    try:
        admins = [p for p in people if p in grp.getgrnam("wheel").gr_mem]
        rows.append(f"accounts that can sign in: {', '.join(people)}; administrators: {', '.join(admins) or 'none'}")
    except KeyError:
        rows.append("accounts that can sign in: "+", ".join(people))
    rows.append("never checked by this page: viruses, ransomware, stolen data, changed files. Whether there was any of that can't be said from here, neither yes nor no")
    rows.append("virus scanner: "+("ClamAV is installed" if os.path.exists("/usr/bin/clamscan") else "none is installed, and Pacific has none"))
    return rows


def doors():
    outside = sorted({(p.upper(), n) for p, n, out in ports() if out})
    inside = sorted({n for p, n, out in ports() if not out and p == "tcp"})
    # High numbers are given out by chance and change all the time. A list of them only looks alarming.
    named = [n for n in inside if n < 32768]
    waiting = ", ".join(port_name(p, n) for p, n in outside[:16]) or "none"
    try:
        closed = "on; connections from outside: blocked" in firewall() and rules() == "firewall rules: no exceptions"
    except (OSError, ValueError):
        closed = False
    return ("ports that other devices can reach right now: "+(f"NONE, the firewall blocks all of them. Without the firewall it would be: {waiting}" if closed
                                                                     else f"{waiting}, unless the firewall blocks them"),
            f"programs that only talk to each other inside this computer, which no other device can reach: {', '.join(port_name('TCP', n) for n in named[:12]) or 'none'}")


def network():
    routes = json.loads(run("/usr/bin/ip", "-j", "route", "show", "default"))
    if not routes:
        return "network: not connected"
    route = min(routes, key=lambda r: r.get("metric", 0))
    device = str(route.get("dev", ""))
    kind = "Wi-Fi" if Path("/sys/class/net", device, "wireless").exists() else "VPN" if device.startswith(("tun", "wg")) else "cable"
    own, gate = ipaddress.ip_address(route.get("prefsrc", "0.0.0.0")), ipaddress.ip_address(route.get("gateway", "0.0.0.0"))
    return f"network: {kind}, own address {own}, router {gate}"


def attempts(store, now, hours=24):
    since, found = now-hours*3600, store.attempts(now-hours*3600)
    with store.open() as db:
        rows = db.execute("SELECT source,reach,protocol,port,sum(count) FROM blocked WHERE hour>=? GROUP BY 1,2,3,4", (since//3600,)).fetchall()
    calm = sum(r[4] for r in rows if not unusual(r[1], r[2], r[3]))
    lines = [f"last {hours} hours: {many(calm, 'packet')} of ordinary network chatter blocked (announcements to all devices and late answers, harmless)"]
    if not found:
        lines.append(f"last {hours} hours: no real connection attempt from another device or from the internet")
    for source, (kind, count, doors_, first, last) in sorted(found.items(), key=lambda x: -x[1][1])[:8]:
        names = ", ".join(port_name(p, n) for p, n in sorted(doors_)[:6])+(f" and {len(doors_)-6} more ports" if len(doors_) > 6 else "")
        lines.append(f"last {hours} hours: BLOCKED {many(count, 'connection attempt')} from {source} ({'a device in the home network' if kind == 'network' else 'the internet'}) to {names}, "
                     f"between {when(first, now)} and {when(last+3600, now)}; why is unknown")
    return lines


def entries(store, now, kinds, days, most):
    with store.open() as db:
        return db.execute(f"SELECT time,title,body FROM entries WHERE kind IN ({','.join('?'*len(kinds))}) AND time>=? ORDER BY time DESC LIMIT ?",
                          (*kinds, now-days*DAY, most)).fetchall()


def grouped(rows, now, most=8):
    """Entries that say the same are told once, with their number and the last time."""
    groups = {}
    for at, title, body in rows:
        item = groups.setdefault((title, body), [0, at])
        item[0] += 1
    return [f"{title}{' ('+body+')' if body else ''}: {many(n, 'time')}, last {when(at, now)}" for (title, body), (n, at) in list(groups.items())[:most]]


def days(store, now, count=10):
    """A small table of the last days, so that something can be compared."""
    zone = time.localtime(now).tm_gmtoff
    first = (now+zone)//DAY-count+1
    table = {first+i: [0, 0, 0, 0, 0] for i in range(count)}
    with store.open() as db:
        for hour, kind, protocol, port, n in db.execute("SELECT hour,reach,protocol,port,sum(count) FROM blocked WHERE hour>=? GROUP BY 1,2,3,4", ((first*DAY-zone)//3600,)):
            day = (hour*3600+zone)//DAY
            if day in table:
                table[day][0 if unusual(kind, protocol, port) else 1] += n
        for at, kind in db.execute("SELECT time,kind FROM entries WHERE time>=? AND kind IN ('sign-in-failed','admin-failed','admin','crash')", (first*DAY-zone,)):
            day = (at+zone)//DAY
            if day in table:
                table[day][{"admin": 3, "crash": 4}.get(kind, 2)] += 1
        warm = dict(db.execute("SELECT (hour*3600+?)/?,max(most) FROM measures WHERE name='processor °C' GROUP BY 1", (zone, DAY)))
    return ["day: connection attempts blocked / harmless packets blocked / wrong passwords / administrator uses / program crashes / hottest processor"] + [
        time.strftime("%a %d %b", time.gmtime(day*DAY))+": "+" / ".join(map(str, row))+f" / {f'{warm[day]:.0f} °C' if day in warm else 'not measured'}" for day, row in table.items()]


def system(now):
    names = dict(re.findall(r'^(PRETTY_NAME)="([\w ./()-]{1,60})"$', read("/etc/os-release"), re.M))
    cpu = re.search(r"model name\s*:\s*([\w ()@.-]{1,80})", read("/proc/cpuinfo"))
    up = int(float(read("/proc/uptime").split()[0]))
    yield f"{names.get('PRETTY_NAME', 'Linux')}, kernel {os.uname().release}, computer name {socket.gethostname()}"
    yield f"processor {cpu[1].strip() if cpu else 'unknown'}, {os.cpu_count()} cores; started {when(now-up, now)}"


def services():
    bad = []
    for scope in ([], ["--user"]):
        env = dict(ENV, XDG_RUNTIME_DIR=os.environ.get("XDG_RUNTIME_DIR", ""))
        text = safety.output(["/usr/bin/systemctl", *scope, "--failed", "--no-legend", "--plain"], timeout=3, env=env, check=False).decode("ascii", "replace")
        bad += [unit for line in text.splitlines() if (unit := line.split()[0] if line.split() else "") and re.fullmatch(r"[\w@.\\-]{1,64}", unit)]
    return "background services that failed: "+(", ".join(bad[:8]) or "none")


def updates(home, now, latest=0):
    data = plistlib.loads(safety.bounded_file(home/".local/state/pacific-native/patch-review/Review.plist", 262144))
    checked, total, risky = data["checked"], data["total"], data["security"]
    if not all(type(v) is int for v in (checked, total, risky)):
        raise ValueError
    return (f"last check for updates {when(checked, now)}: {total} waiting, {risky} of them close known security holes"
            + ("; software was installed after that check, so fewer may be waiting now" if latest > checked else ""))


def sheet(store, home=None, now=None):
    """The page, in parts. Each part is a title and its lines."""
    now, home = int(now or time.time()), home or Path.home()

    def lines(*calls):
        found = []
        for call in calls:
            try:
                value = call()
                found += [value] if isinstance(value, str) else list(value)
            except Exception:       # a part that can't be read must not take the others with it
                continue
        return found
    failed = ("sign-in-failed", "admin-failed", "account-locked")

    def values():
        got = measures()
        return ["now: "+", ".join(f"{name} {value:g}" for name, value in got.items())]

    def disk():
        info = os.statvfs("/")
        return f"disk: {info.f_bavail*info.f_frsize/1e9:.0f} GB free of {info.f_blocks*info.f_frsize/1e9:.0f} GB"

    def sign_ins():
        rows = grouped(entries(store, now, failed, 14, 200), now)
        yield "wrong passwords, last 14 days: "+("; ".join(rows)+". Who typed them is unknown: ask the owner whether it was them" if rows else "none")
        yield "signed in, last 7 days: "+("; ".join(grouped(entries(store, now, ("sign-in",), 7, 200), now, 5)) or "nobody")
        yield "administrator rights, last 7 days: "+("; ".join(grouped(entries(store, now, ("admin",), 7, 400), now, 5)) or "not used")
    latest = max((row[0] for row in entries(store, now, ("update",), 60, 1)), default=0)
    parts = [("This computer", lines(lambda: system(now), network)),
             ("Protection", lines(firewall, rules, doors, posture)),
             ("Connection attempts from outside", lines(lambda: attempts(store, now), lambda: attempts(store, now, 7*24)[1:])),
             ("Signing in", lines(sign_ins)),
             ("Updates", lines(lambda: updates(home, now, latest), lambda: ["installed: "+f"{title} {when(at, now)}: {body[:300]}" for at, title, body in entries(store, now, ("update",), 30, 3)])),
             ("Health", lines(values, disk, graphics, programs, services,
                              lambda: "programs that crashed, last 7 days: "+("; ".join(grouped(entries(store, now, ("crash",), 7, 2000), now)) or "none"))),
             ("Changes", lines(lambda: ["last 14 days: "+row for row in grouped(entries(store, now, ("port",), 14, 40), now)])),
             ("Day by day", lines(lambda: days(store, now)))]
    return [(title, rows) for title, rows in parts if rows]


def text(parts, most=9000):
    page = "\n".join("## "+title+"\n"+"\n".join("- "+row for row in rows) for title, rows in parts)
    return page if len(page) <= most else page[:page.rfind("\n", 0, most)]


# -- questions to an online model ----------------------------------------------------------------
class Mask:
    """Names of accounts, the computer's name, folders and addresses don't leave the computer. The answer gets them back."""
    def __init__(self):
        self.names, self.addresses = {}, {}
        people = [p for p in pwd.getpwall() if 1000 <= p.pw_uid < 60000]
        for i, person in enumerate(people, 1):
            self.names[person.pw_name] = f"account-{i}"
            full = person.pw_gecos.split(",")[0].strip()
            if len(full) >= 3 and full.lower() != person.pw_name.lower():
                self.names[full] = f"person-{i}"
        host = socket.gethostname().split(".")[0]
        if host and host not in self.names:
            self.names[host] = "this-computer"
        self.words = re.compile("|".join(rf"(?<![A-Za-z0-9]){re.escape(n)}(?![A-Za-z0-9])" for n in sorted(self.names, key=len, reverse=True)) or r"(?!)", re.I)
        self.lower = {n.lower(): v for n, v in self.names.items()}

    def hide(self, value):
        def address(match):
            try:
                ip = ipaddress.ip_address(match[0])
            except ValueError:
                return match[0]
            if ip.is_loopback or ip.is_unspecified:
                return match[0]
            return self.addresses.setdefault(str(ip), f"{'internet' if ip.is_global else 'network'}-address-{len(self.addresses)+1}")
        value = re.sub(r"(?<![\w.:])(?:\d{1,3}(?:\.\d{1,3}){3}|[0-9a-fA-F]{0,4}(?::[0-9a-fA-F]{0,4}){2,7})(?![\w:]|\.\d)", address, value)
        return self.words.sub(lambda m: self.lower[m[0].lower()], value)

    def show(self, value):
        back = {v: k for d in (self.addresses, self.names) for k, v in d.items()}
        return re.sub("|".join(re.escape(v)+r"(?!\d)" for v in sorted(back, key=len, reverse=True)) or r"(?!)", lambda m: back[m[0]], value)
