#!/usr/bin/python3 -I
"""Asks the desktop around Native to make one app exception's window full screen, or to bring an app to the front.
Optional: without it the window opens as usual.

    fullscreen.py TITLE             full screen
    fullscreen.py raise NAME...     to the front: the windows of the app with one of these names
"""
import os
from pathlib import Path
import sys
import time

SHELL = Path("/usr/lib/pacific-shell")
PATIENCE = 15       # seconds until the window has to be there


def fill(title):
    sys.path.insert(0, str(SHELL))
    from gi.repository import GLib
    from pacificshell.windows import Windows
    windows = Windows()
    end, asked = time.monotonic()+PATIENCE, 0
    while time.monotonic() < end:
        while GLib.MainContext.default().iteration(False):
            pass
        window = next((w for w in windows.windows if w.title == title and w.app == "labwc"), None)
        if window and window.fullscreen:
            return 0
        if window and time.monotonic()-asked > .5:
            asked = time.monotonic()
            window._send("set_fullscreen", None)    # its full() leaves out the display, which the protocol needs
        time.sleep(.05)
    return 1


def bring(names):
    """An app's window says its name in its own way, so the closest one counts. With no match, all windows beside Native come."""
    sys.path.insert(0, str(SHELL))
    from gi.repository import GLib
    from pacificshell.windows import Windows
    windows = Windows()
    end = time.monotonic()+.4
    while time.monotonic() < end:
        while GLib.MainContext.default().iteration(False):
            pass
        time.sleep(.02)
    others = [w for w in windows.windows if w.title != "Pacific-Native"]
    names = {n.lower() for n in names}
    last = {n.rsplit(".",1)[-1] for n in names}
    found = ([w for w in others if w.app.lower() in names or w.title.lower() in names]
             or [w for w in others if w.app.lower().rsplit(".",1)[-1] in last]
             or [w for w in others if any(n in w.title.lower() for n in last)] or others)
    for window in found:
        window.activate()
    windows.display.roundtrip()
    return 0 if found else 1


if __name__ == "__main__":
    if sys.argv[1:2] == ["raise"] and len(sys.argv) > 2:
        os._exit(bring(sys.argv[2:]))
    # At once, because the connection to the window server may not be taken down in any order.
    os._exit(fill(sys.argv[1]) if len(sys.argv) == 2 else 2)
