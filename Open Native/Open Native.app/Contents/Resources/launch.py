"""Starts Pacific-Native. Kept apart from the window, so that it can be tested alone."""
import os
from pathlib import Path
import subprocess
import sys
import time

COPY = Path("/usr/lib/pacific-native/start.py")
LOG = Path.home()/".local/state/open-native.log"
TITLE = "Pacific-Native"
SHELL = "/usr/lib/pacific-shell"
NAME, PATH = "local.PacificShell", "/local/PacificShell"


def command():
    # No --software: that draws on the processor.
    return ["/usr/bin/python3", "-I", str(COPY), "window"]


def start(full):
    """Start the newest copy. Returns the problem, or an empty text. Blocks for a few seconds, so call it in the background."""
    if not COPY.is_file():
        return f"The Native copy is missing: {COPY}"
    before = titled() if full else 0
    LOG.parent.mkdir(parents=True, exist_ok=True)
    with LOG.open("w") as log:
        native = subprocess.Popen(command(), stdin=subprocess.DEVNULL, stdout=log, stderr=log,
                                  cwd=Path.home(), start_new_session=True)
    small = ""
    if full:
        # Its own process: the connection to the window server must not live in the app.
        done = subprocess.run(["/usr/bin/python3", "-I", __file__, "full", str(before)], capture_output=True, timeout=30)
        if done.returncode:
            small = "Native is open, but not full screen. Press ⌃⌘F in it."
    try:
        native.wait(2)
    except subprocess.TimeoutExpired:
        return small
    return f"Native closed again at once. Details are in {LOG}"


def log_out():
    """Pacific's own question, which can be cancelled."""
    done = subprocess.run(["gdbus", "call", "--session", "--dest", NAME, "--object-path", PATH,
                           "--method", NAME+".Do", "logout"], capture_output=True, text=True, timeout=10)
    return "" if done.returncode == 0 else "Pacific did not answer. Use the Pacific menu > Log Out…"


def titled():
    out = subprocess.run(["/usr/bin/python3", "-I", __file__, "count"], capture_output=True, text=True, timeout=10).stdout
    return int(out.strip() or 0)


def main(arguments):
    sys.path.insert(0, SHELL)
    from gi.repository import GLib
    from pacificshell.windows import Windows
    windows = Windows()
    mine = lambda: [w for w in windows.windows if w.title == TITLE]
    windows.display.roundtrip()
    if arguments[0] == "count":
        print(len(mine()), flush=True)    # os._exit would drop it
        return 0
    before, end = int(arguments[1]), time.monotonic()+20
    while time.monotonic() < end:
        while GLib.MainContext.default().iteration(False):
            pass
        found = mine()
        if len(found) > before:
            if not found[-1].fullscreen:
                # Not full(): it leaves out the display that the protocol asks for.
                found[-1]._send("set_fullscreen", None)
            windows.display.roundtrip()
            if found[-1].fullscreen:
                return 0
        time.sleep(.1)
    return 1


if __name__ == "__main__":
    os._exit(main(sys.argv[1:]))
