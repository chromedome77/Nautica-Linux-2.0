"""Local system information shared by the window and the terminal."""
from dataclasses import dataclass, replace
import json
import os
from pathlib import Path
import platform
import pwd
import re
import shutil
import subprocess


@dataclass(frozen=True)
class Row:
    name: str
    value: str
    fraction: float | None = None


@dataclass(frozen=True)
class Snapshot:
    user: str
    host: str
    system: tuple[Row, ...]
    hardware: tuple[Row, ...]
    usage: tuple[Row, ...]

    @property
    def groups(self):
        return self.system, self.hardware, self.usage

    @property
    def title(self):
        return f"{self.user}@{self.host}"


def read(path):
    try:
        return Path(path).read_text(errors="replace").strip()
    except OSError:
        return ""


def uptime():
    raw = read("/proc/uptime").split()
    if not raw:
        return "Unavailable"
    minutes, seconds = divmod(int(float(raw[0])), 60)
    hours, minutes = divmod(minutes, 60)
    days, hours = divmod(hours, 24)
    if days:
        return f"{days}d {hours}h {minutes}m {seconds}s"
    if hours:
        return f"{hours}h {minutes}m {seconds}s"
    return f"{minutes}m {seconds}s" if minutes else f"{seconds}s"


def capacity(name, used, total):
    if not total:
        return Row(name, "Unavailable")
    used = min(max(0, used), total)
    unit, size = ("TiB", 2**40) if total >= 2**40 else ("GiB", 2**30)
    digits = 0 if total / size >= 100 else 1
    value = f"{used/size:.{digits}f} / {total/size:.{digits}f} {unit}"
    return Row(name, value, used / total)


def usage():
    mem = dict(re.findall(r"^(MemTotal|MemAvailable):\s+(\d+)", read("/proc/meminfo"), re.M))
    if len(mem) == 2:
        total = int(mem["MemTotal"]) * 1024
        ram = capacity("Memory", total - int(mem["MemAvailable"]) * 1024, total)
    else:
        ram = Row("Memory", "Unavailable")
    try:
        disk = shutil.disk_usage("/")
        root = capacity("Disk (/)", disk.used, disk.total)
    except OSError:
        root = Row("Disk (/)", "Unavailable")
    return ram, root


def update(snapshot):
    """Only sample the counters between full refreshes."""
    system = tuple(Row("Uptime", uptime()) if r.name == "Uptime" else r for r in snapshot.system)
    return replace(snapshot, system=system, usage=usage())


def probe():
    # Ignore user Fastfetch layouts, including any custom command modules.
    try:
        raw = subprocess.check_output(
            ["/usr/bin/fastfetch", "--config", "none", "--format", "json",
             "-s", "packages:display:cpu:gpu"],
            stderr=subprocess.DEVNULL, timeout=4,
        )
        entries = json.loads(raw)
        return {entry["type"]: entry["result"] for entry in entries if entry.get("result")}
    except (OSError, subprocess.SubprocessError, ValueError, KeyError, TypeError, AttributeError):
        return {}


def board_name():
    folder = Path("/sys/class/dmi/id")
    name = read(folder / "board_name") or read(folder / "product_name")
    if name.lower() in ("", "default string", "to be filled by o.e.m."):
        return ""
    if read(folder / "board_vendor").startswith("Micro-Star"):
        name = "MSI " + re.sub(r" \(MS-[^)]+\)$", "", name)
    return name


def processor(cpu):
    model = cpu.get("cpu")
    if not model:
        field = re.search(r"^model name\s*:\s*(.+)", read("/proc/cpuinfo"), re.M)
        model = field[1] if field else platform.machine()
    model = re.sub(r"\((R|TM)\)", "", model, flags=re.I)
    count = cpu.get("cores", {}).get("logical") or os.cpu_count()
    return f"{model} ({count})" if count else model


def display_text(display):
    mode = display.get("output", {})
    if not (mode.get("width") and mode.get("height")):
        return display.get("name", "")
    hz = mode.get("refreshRate") or 0
    rate = f" @ {round(hz)} Hz" if hz > 0 else ""
    return f"{mode['width']} × {mode['height']}{rate}"


def packages(data):
    if data.get("pacman"):
        return f"{data['pacman']:,} (pacman)"
    try:
        count = sum(item.is_dir() for item in Path("/var/lib/pacman/local").iterdir())
        return f"{count:,} (pacman)"
    except OSError:
        return str(data.get("all", ""))


def shell_name(login_shell):
    # A fetch launched from the GUI sees Python as its parent, even inside a terminal.
    name = Path(os.getenv("SHELL") or login_shell).name
    if name in {"bash", "zsh", "fish", "dash", "tcsh"}:
        try:
            version = subprocess.check_output(
                ["/usr/bin/pacman", "-Q", name], text=True, stderr=subprocess.DEVNULL, timeout=2
            ).split()[1].rsplit("-", 1)[0]
            return f"{name} {version}"
        except (OSError, subprocess.SubprocessError, IndexError):
            pass
    return name


def desktop():
    name = os.getenv("XDG_CURRENT_DESKTOP", "").split(":")[0] or os.getenv("XDG_SESSION_DESKTOP", "")
    kind = os.getenv("XDG_SESSION_TYPE") or ("wayland" if os.getenv("WAYLAND_DISPLAY") else "")
    return " · ".join(v for v in (name, kind.capitalize()) if v)


def numbered(name, values):
    values = [v for v in values if v]
    return [Row(f"{name} {n}" if len(values) > 1 else name, v) for n, v in enumerate(values, 1)]


def snapshot():
    details = probe()
    user = pwd.getpwuid(os.getuid())
    try:
        distro = platform.freedesktop_os_release()["PRETTY_NAME"]
    except (OSError, KeyError):
        distro = platform.system()
    system = [
        Row("OS", f"{distro} {platform.machine()}"),
        Row("Kernel", f"{platform.system()} {platform.release()}"),
        Row("Uptime", uptime()),
        Row("Packages", packages(details.get("Packages", {}))),
        Row("Shell", shell_name(user.pw_shell)),
        Row("Desktop", desktop()),
        *numbered("Display", [display_text(d) for d in details.get("Display", [])]),
    ]
    gpu_names = []
    for gpu in details.get("GPU", []):
        vendor = gpu.get("vendor") or ""
        model = gpu.get("name") or ""
        gpu_names.append(model if model.startswith(vendor) else f"{vendor} {model}".strip())
    hardware = [
        Row("Board", board_name()),
        Row("CPU", processor(details.get("CPU", {}))),
        *numbered("GPU", gpu_names),
    ]
    return Snapshot(user.pw_name, platform.node(), tuple(r for r in system if r.value),
                    tuple(r for r in hardware if r.value), usage())


def row_text(row):
    percent = f" ({row.fraction:.0%})" if row.fraction is not None else ""
    return row.value + percent
