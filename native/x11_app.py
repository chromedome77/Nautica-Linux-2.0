#!/usr/bin/python3 -I
"""Runs one app that needs X11, with an X server of its own and no window around it.

    x11_app.py CONFIG TITLE PROGRAM [ARGUMENT…]

xwayland-satellite shows each of the app's windows as an ordinary window of the desktop. Each app has its own, so no app
can read the keys or the picture of another one, as between Wayland apps. Where it is missing or doesn't start, labwc with
the settings CONFIG goes around the app, as before: one window named TITLE, black where the app draws nothing."""
import os
from pathlib import Path
import shlex
import signal
import socket
import subprocess
import sys
import tempfile
import time

SATELLITE, LABWC = "/usr/bin/xwayland-satellite", "/usr/bin/labwc"
FIRST, LAST = 20, 220       # the display numbers below belong to desktops
PATIENCE = 6                # seconds for the X server to answer


def answers(number):
    with socket.socket(socket.AF_UNIX) as s:
        s.settimeout(1)
        try:
            s.connect(f"/tmp/.X11-unix/X{number}")
            return True
        except OSError:
            return False


def end(child, patience=.8):
    """With all that it started: a Wayland window of the app would outlive its X server. isolation.stop() waits 2 seconds for both."""
    for sign in (signal.SIGTERM, signal.SIGKILL):
        try:
            os.killpg(child.pid, sign)
        except ProcessLookupError:
            break
        try:
            child.wait(patience)
        except subprocess.TimeoutExpired:
            pass


def server():
    """(process, number) of a new X server that answers, or None. Two apps may try the same number, and only one gets it: Xwayland
    says READY through the socket of its own bridge, so an answer from somebody else's server doesn't count."""
    if not os.access(SATELLITE, os.X_OK):
        return None
    limit = time.monotonic()+PATIENCE
    with tempfile.TemporaryDirectory(prefix="x11-", dir=os.environ["XDG_RUNTIME_DIR"]) as place, socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as ready:
        ready.bind(place+"/ready")
        ready.settimeout(.1)
        for number in range(FIRST, LAST):
            if os.path.lexists(f"/tmp/.X11-unix/X{number}") or os.path.lexists(f"/tmp/.X{number}-lock"):
                continue
            child = subprocess.Popen([SATELLITE, f":{number}"], env={**os.environ, "NOTIFY_SOCKET": place+"/ready"}, process_group=0,
                                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            while child.poll() is None and time.monotonic() < limit:
                try:
                    if b"READY=1" in ready.recv(4096) and answers(number):
                        return child, number
                except TimeoutError:
                    pass
            end(child)
            if time.monotonic() >= limit:
                break
    return None


def main(config, title, *argv):
    found = server()
    if not found:
        os.environ["XDG_DATA_DIRS"] = str(Path(config).parent/"share")+":"+os.getenv("XDG_DATA_DIRS","/usr/share")
        os.execv(LABWC, [LABWC, "-C", config, "-t", title, "-S", shlex.join(argv)])
    bridge, number = found
    env = {k: v for k, v in os.environ.items() if not k.startswith("WLR_")}
    app = None

    def stop(*_):
        raise SystemExit(143)
    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGHUP, stop)
    try:
        app = subprocess.Popen(argv, env={**env, "DISPLAY": f":{number}"}, stdin=subprocess.DEVNULL, process_group=0)
        while app.poll() is None:
            if bridge.poll() is not None:       # its windows are gone, so nobody could close it any more
                break
            try:
                app.wait(1)
            except subprocess.TimeoutExpired:
                pass
        return min(abs(app.returncode or 0), 125)
    finally:
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
        if app:
            end(app)
        end(bridge)


if __name__ == "__main__":
    if len(sys.argv) < 4:
        sys.exit(2)
    sys.exit(main(*sys.argv[1:]))
