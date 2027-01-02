"""The only part of Activity Monitor that changes anything. It acts on the person's own processes, never as administrator."""
import os
from pathlib import Path
import resource
import signal
import socket
import struct

PROC = Path("/proc")
SIGNALS = {"quit": signal.SIGTERM, "force": signal.SIGKILL, "pause": signal.SIGSTOP, "resume": signal.SIGCONT}
ACTIONS = frozenset((*SIGNALS, "lower", "normal"))
LOWER = 10
MOST = 64


def allowed():
    """Test sessions show real processes, so they may not touch them unless a trial asks for it."""
    return os.environ.get("PACIFIC_TEST") != "1" or os.environ.get("PACIFIC_CONTROL") == "1"


def identity(pid):
    """(start, parent) from the kernel. Two processes with the same number differ in the start."""
    fields = (PROC/str(pid)/"stat").read_bytes().rpartition(b") ")[2].split()
    return int(fields[19]), int(fields[1])


def compositor():
    """The program behind the Wayland socket. Without it, nothing could be seen or undone."""
    try:
        path = Path(os.environ["XDG_RUNTIME_DIR"])/os.environ["WAYLAND_DISPLAY"]
        with socket.socket(socket.AF_UNIX) as s:
            s.settimeout(1)
            s.connect(str(path))
            return struct.unpack("3i", s.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, 12))[0]
    except (KeyError, OSError):
        return 0


def ancestors(pid):
    found = set()
    while pid > 1 and pid not in found:
        found.add(pid)
        try:
            pid = identity(pid)[1]
        except (OSError, ValueError, IndexError):
            break
    return found


class Guard:
    """What stays out of reach: Pacific-Native itself, what started it, the desktop around it and the account's manager."""
    def __init__(self):
        self.fixed = {1, *ancestors(os.getpid()), *ancestors(compositor())}
        self.shell = compositor()

    def around(self, pid, parents):
        """The panels, Dock and Finder service of the desktop that Native runs in: run.py under its compositor."""
        parent = parents.get(pid, 0)
        if not self.shell or self.shell not in (parent, parents.get(parent, 0)):
            return False
        try:
            words = (PROC/str(pid)/"cmdline").read_bytes()[:4096].split(b"\0")
        except OSError:
            return False
        return any(w.endswith((b"/pacific-shell/run.py", b"/broker.py")) for w in words)

    def protects(self, pid, parents, name=""):
        if pid in self.fixed or name in ("systemd", "(sd-pam)", "dbus-broker", "dbus-broker-lau", "dbus-daemon"):
            return True
        if self.around(pid, parents):
            return True
        seen = set()
        while pid > 1 and pid not in seen:      # Native's own children
            if pid == os.getpid():
                return True
            seen.add(pid)
            pid = parents.get(pid, 0)
        return False


def reversible():
    return resource.getrlimit(resource.RLIMIT_NICE)[0] >= 20


def act(action, targets, guard):
    """Returns how many it reached and why others were left alone."""
    if action not in ACTIONS or not 0 < len(targets) <= MOST:
        raise ValueError
    if not allowed():
        return 0, "This trial can’t change processes."
    parents = {}
    for name in os.listdir(PROC):
        if name.isdecimal():
            try:
                parents[int(name)] = identity(name)[1]
            except (OSError, ValueError, IndexError):
                pass
    done, trouble = 0, ""
    for pid, start in targets:
        try:
            handle = os.pidfd_open(pid)         # from here on, the number can't come to mean another process
        except OSError:
            trouble = trouble or "The process has already ended."
            continue
        try:
            folder = PROC/str(pid)
            if identity(pid)[0] != start:
                trouble = trouble or "The process has already ended."
            elif folder.stat().st_uid != os.getuid():
                trouble = "Only processes of your own account can be changed."
            elif guard.protects(pid, parents, (folder/"comm").read_text(errors="replace").strip()):
                trouble = "This process keeps the desktop running."
            elif action in SIGNALS:
                signal.pidfd_send_signal(handle, SIGNALS[action])
                done += 1
            else:
                for thread in os.listdir(folder/"task"):    # Linux keeps a priority for each thread
                    os.setpriority(os.PRIO_PROCESS, int(thread), LOWER if action == "lower" else 0)
                done += 1
        except PermissionError:
            trouble = "The system didn’t allow this change."
        except (OSError, ValueError, IndexError):
            trouble = trouble or "The process has already ended."
        finally:
            os.close(handle)
    return done, trouble
