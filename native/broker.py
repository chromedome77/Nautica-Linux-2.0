"""One private, inherited channel to the packaged UI. No public listener."""
from collections import deque
import os
from pathlib import Path
import selectors
import subprocess
import sys
import time
sys.path.insert(0, str(Path(__file__).resolve().parent))

from safety import no_dumps, report
from isolation import HERE, Workspace, stop
from registry import REGISTRY, authorize_guest, terminal, native_views, guests


def resolve(request):
    if request == "terminal":
        return REGISTRY["terminal"], terminal()
    if request.startswith("portal "):
        identifier = request.removeprefix("portal ")
        program = authorize_guest(identifier)
        return REGISTRY[identifier], program
    raise PermissionError("Launch denied")


class LaunchBudget:
    def __init__(self):
        self.times=deque()

    def allow(self,now):
        while self.times and now-self.times[0]>=10:
            self.times.popleft()
        if len(self.times)>=5:
            return False
        self.times.append(now)
        return True


def main():
    no_dumps()
    budget=LaunchBudget()
    env = {k: v for k, v in os.environ.items() if k not in ("DISPLAY", "WAYLAND_SOCKET")}
    apps = ["\t".join((a.id, a.name, a.icon, a.toolkit)) for a in (*native_views(), *guests())]
    docs = ["document:"+p.name for p in sorted((Path.home()/"Documents").glob("*.txt"))]
    ui = subprocess.Popen([str(HERE/"PacificNative"), *apps, *docs], cwd=HERE,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=env)
    report(b"S")
    active = None
    with selectors.DefaultSelector() as events:
        events.register(ui.stdout, selectors.EVENT_READ)
        try:
            while ui.poll() is None:
                incoming = events.select(0.1 if active else None)
                if incoming:
                    message = ui.stdout.readline(81)
                    if not message or not message.endswith(b"\n"):
                        if message: report(b"D")
                        break
                    try:
                        command = message[:-1].decode("ascii")
                        if command == "close" and active:
                            active.close()
                            active = None
                        elif not budget.allow(time.monotonic()):
                            report(b"R")
                            raise PermissionError
                        elif not active:
                            entry, program = resolve(command)
                            active = Workspace(entry, program)
                            report(b"A")
                            deadline = time.monotonic() + 8
                    except (OSError, ValueError):
                        report(b"D")
                        ui.stdin.write(b"denied\n")
                        ui.stdin.flush()
                if active:
                    try:
                        status = active.poll()
                        if active.client is None and time.monotonic() > deadline:
                            status = 1
                    except OSError:
                        status = 1
                    if status is not None:
                        active.close()
                        active = None
                        if status: report(b"F")
                        ui.stdin.write(b"failed\n" if status else b"done\n")
                        ui.stdin.flush()
        except BrokenPipeError:
            pass
        finally:
            if active:
                active.close()
            stop(ui)
    if ui.returncode not in (0,-15): report(b"C")
    return 0 if ui.returncode in (0, -15) else 1


if __name__ == "__main__":
    sys.exit(main())
