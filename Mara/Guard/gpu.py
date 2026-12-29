"""One local reading. No command lines, GPU identifiers or process names are retained."""
from pathlib import Path
import re
import subprocess

_PROC = Path("/proc")
_STEAM = {b"steam", b"steamwebhelper"}
_GRAPHICS = {b"blender", b"resolve", b"kdenlive", b"obs", b"obs-studio", b"krita",
             b"darktable", b"gamescope", b"vrcompositor", b"unrealeditor", b"godot"}
_SMI = ("/usr/bin/nvidia-smi",
        "--query-gpu=name,memory.total,memory.free,utilization.gpu,utilization.memory",
        "--format=csv,noheader,nounits")


def _activity():
    playing = graphics = seen = False
    complete = True
    try:
        for entry in _PROC.iterdir():
            if not entry.name.isdecimal():
                continue
            try:
                name = (entry / "comm").read_bytes().removesuffix(b"\n").lower()
            except (FileNotFoundError, ProcessLookupError):
                continue  # Process exited after enumeration.
            except OSError:
                complete = False
                continue
            seen = True
            playing |= name in _STEAM
            graphics |= name in _GRAPHICS
    except OSError:
        complete = False
    return playing, graphics, seen and complete


def steam() -> bool:
    """Check whether to yield while serving, without starting nvidia-smi."""
    playing, _, known = _activity()
    return playing or not known


def _reading():
    result = subprocess.run(_SMI, stdin=subprocess.DEVNULL, capture_output=True,
                            env={"LC_ALL": "C", "PATH": "/usr/bin"}, timeout=2, check=True)
    if result.stderr or len(result.stdout) > 65536:
        raise ValueError
    rows = [[v.strip() for v in line.split(b",")] for line in result.stdout.splitlines() if line.strip()]
    if len(rows) > 1:
        rows = [row for row in rows if re.fullmatch(
            rb"(?:NVIDIA )?(?:GeForce )?RTX 5080(?: Laptop GPU)?", row[0], re.I)]
    values = []
    for row in rows:
        if len(row) != 5 or not row[0] or not all(field.isdigit() for field in row[1:]):
            raise ValueError
        total, free, core, memory = map(int, row[1:])
        if not 0 <= free <= total or not total or max(core, memory) > 100:
            raise ValueError
        values.append((total, free, max(core, memory)))
    if not values:
        raise ValueError
    # Repeated device rows cannot provide additive capacity. Use conservative bounds.
    return min(v[0] for v in values), min(v[1] for v in values), max(v[2] for v in values)


def sample() -> dict:
    playing, graphics, known = _activity()
    try:
        total, free, util = _reading()
    except (OSError, subprocess.SubprocessError, ValueError):
        total = free = util = 0
        known = False
    return dict(total=total, free=free, util=util, steam=playing, busy=graphics or not known, known=known)
