#!/usr/bin/python3 -I
"""Asks the desktop around Native to make one app exception's window full screen. Optional: without it the window opens as usual."""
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


if __name__ == "__main__":
    # At once, because the connection to the window server may not be taken down in any order.
    os._exit(fill(sys.argv[1]) if len(sys.argv) == 2 else 2)
