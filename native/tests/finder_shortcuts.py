"""python3 -IB native/tests/finder_shortcuts.py /path/to/Desktop"""
from pathlib import Path
import plistlib
import subprocess
import sys
import time

NATIVE = Path(__file__).resolve().parents[1]
sys.path.insert(0, sys.argv[1])
from pacificpilot.native import NativeSandbox


def check(desk):
    data = desk.home/".local/share/pacific-native"
    settings = data/"Preferences/org.pacific.finder.plist"

    def keys(*names):
        for name in names:
            desk("key", keys=name)

    def bars(path, status):
        until = time.monotonic()+3
        while True:
            values = plistlib.loads(settings.read_bytes())["values"] if settings.exists() else {}
            if (values.get("hidePathBar", False), values.get("hideStatusBar", False)) == (not path, not status):
                return
            assert time.monotonic()<until, values
            time.sleep(.05)

    def folder(name):
        keys("super+shift+n")
        desk("type", text=name)
        keys("Return")

    def body():
        # Below the toolbar, inside the window and away from the clock and free space.
        return subprocess.check_output(["grim", "-t", "ppm", "-g", "340,190 670x355", "-"], env=desk.env)

    desk.app("finder")
    home = body()
    keys("super+shift+d")
    assert body()!=home
    keys("super+shift+h")
    assert body()==home, "Home must not hide Finder"
    keys("super+alt+p")
    bars(False, True)
    keys("super+slash")
    bars(False, False)
    keys("ctrl+alt+p")
    bars(True, False)
    keys("ctrl+slash")
    bars(True, True)
    keys("ctrl+g")
    desk("type", text="Downloads")
    keys("Return")
    folder("First")
    assert (data/"Downloads/First").is_dir()
    keys("F2")
    desk("type", text="Cancel")
    keys("Escape")
    assert (data/"Downloads/First").is_dir()
    keys("F2")
    desk("type", text="Renamed")
    keys("Return")
    assert (data/"Downloads/Renamed").is_dir() and not (data/"Downloads/First").exists()
    keys("super+t", "super+shift+o", "ctrl+shift+Tab")
    folder("Previous")
    assert (data/"Downloads/Previous").is_dir()
    keys("ctrl+Tab")
    keys("super+shift+n", "ctrl+Tab", "super+shift+h")
    desk("type", text="Next")
    keys("Return")
    assert (data/"Documents/Next").is_dir()
    keys("super+shift+h")
    home_with_tabs = body()
    desk("type", text="nomatchhere")
    assert body()!=home_with_tabs
    keys("Escape")
    assert body()==home_with_tabs
    keys("super+h")
    assert body()!=home_with_tabs, "plain Command-H must still hide Finder"
    logs = desk.logs()
    assert "Pacific-Native is running." in logs and "Traceback" not in logs, logs
    print("Finder navigation, bar preferences, folder prompt, rename, tabs, search and Hide passed.")


if __name__=="__main__":
    with NativeSandbox(NATIVE, width=1160, height=760) as desktop:
        check(desktop)
