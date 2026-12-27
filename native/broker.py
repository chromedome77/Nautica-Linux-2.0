"""One private, inherited channel to the packaged UI. No public listener."""
from collections import deque
import os
from pathlib import Path
import selectors
import subprocess
import sys
import time
sys.path.insert(0, str(Path(__file__).resolve().parent))

import naut
from host.core.safety import no_dumps, report
from host.core.isolation import HERE, Workspace, stop
from host.core.registry import REGISTRY, terminal, native_views


def resolve(request):
    if request == "terminal":
        return REGISTRY["terminal"], terminal()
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


class Revival:
    """A crash of the program must not end the session. The window server and the services go on, so it starts again.
    It ends if the program never came up, because then the login tries safe graphics, or if it keeps crashing."""
    SETTLED=10
    def __init__(self):
        self.crashes=deque()
        self.came_up=False

    def allow(self,now,ran):
        self.came_up=self.came_up or ran>=self.SETTLED
        while self.crashes and now-self.crashes[0]>=60:
            self.crashes.popleft()
        self.crashes.append(now)
        return self.came_up and len(self.crashes)<=3


def main():
    no_dumps()
    revival=Revival()
    env = {k: v for k, v in os.environ.items() if k not in ("DISPLAY", "WAYLAND_SOCKET")}
    apps = ["\t".join((a.id, a.name, a.icon)) for a in native_views()]
    docs = ["document:"+p.name for p in sorted((Path.home()/"Documents").glob("*.txt"))]
    while True:
        began=time.monotonic()
        status=session([str(HERE/"PacificNative"), *apps, *docs],env)
        if status in (0,-15): return 0
        report(b"C")
        if not revival.allow(time.monotonic(),time.monotonic()-began): return 1
        env["PACIFIC_RESTARTED"]="1"


def session(command,env):
    """Runs the program until it ends, and gives its status."""
    budget=LaunchBudget()
    ui = subprocess.Popen(command, cwd=HERE, stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=env)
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
            for pipe in (ui.stdin,ui.stdout):
                try: pipe.close()
                except OSError: pass
    return ui.returncode


if __name__ == "__main__":
    sys.exit(main())
