"""python3 -IB native/tests/finder_columns.py /path/to/Desktop [Native tree] [evidence folder]

Drags the border between the files and the preview, in both kinds of window frames."""
from pathlib import Path
import plistlib
import subprocess
import sys
import time

sys.path.insert(0, sys.argv[1])
from pacificpilot.native import NativeSandbox
NATIVE = Path(sys.argv[2]) if len(sys.argv)>2 else Path(__file__).resolve().parents[1]
EVIDENCE = Path(sys.argv[3]) if len(sys.argv)>3 else None


def check(desk, name):
    data = desk.home/".local/share/pacific-native"
    saved = data/"Preferences/org.pacific.finder.plist"

    def picture(area, pointer=False):
        time.sleep(.3)
        return subprocess.check_output(["grim", "-t", "ppm", *(["-c"] if pointer else []), "-g", area, "-"], env=desk.env)

    def keep(what):
        if EVIDENCE:
            subprocess.run(["grim", "-c", str(EVIDENCE/f"{name}-{what}.png")], env=desk.env, check=True)

    def line():
        """Between two empty columns the border is the only line of one colour from top to bottom."""
        head, _, pixels = picture("790,300 400x100").partition(b"\n255\n")
        assert head.endswith(b"400 100"), head
        rows = [pixels[y*1200:(y+1)*1200] for y in range(100)]
        def pixel(x): return rows[0][x*3:x*3+3]
        found = [x for x in range(1, 399) if len({r[x*3:x*3+3] for r in rows})==1 and pixel(x) not in (pixel(x-1), pixel(x+1))]
        assert len(found)==1, found
        return 790+found[0]

    def width(expected=None):
        until = time.monotonic()+4
        value = None
        while time.monotonic()<until:
            value = plistlib.loads(saved.read_bytes())["values"].get("lastColumn") if saved.exists() else None
            if value and expected in (None, value): return value
            time.sleep(.1)
        raise AssertionError(value)

    desk.app("finder")
    desk("key", keys="ctrl+3")
    desk("key", keys="super+shift+d")
    desk("move", x=1100, y=250)
    start = line()
    keep("before")
    area = f"{start-40},380 80x40"
    plain = picture(area, pointer=True)
    desk("move", x=start+3, y=400)
    assert picture(area, pointer=True)!=plain
    keep("pointer")
    desk("drag", x=start+3, y=400, to_x=start-97, to_y=430)
    desk("move", x=1100, y=250)
    assert line()==start-100, (start, line())
    keep("after")
    first = width()
    desk("drag", x=start-100, y=400, to_x=start+20, to_y=400)
    desk("move", x=1100, y=250)
    assert line()==start+20
    width(first-120)
    logs = desk.logs()
    assert "Pacific-Native is running." in logs and "Traceback" not in logs, logs
    print(name, "column divider, pointer and saved width passed.")


if __name__=="__main__":
    compact = {"titleBarTheme": "GrayAcrylic", "windowControls": "Monochrome", "frame.GrayAcrylic.color": "#3699F5", "frame.GrayAcrylic.transparency": "-15"}
    for name, settings in (("standard", {}), ("compact", compact)):
        with NativeSandbox(NATIVE, width=1400, height=860, dark=False, settings=settings) as desktop:
            check(desktop, name)
