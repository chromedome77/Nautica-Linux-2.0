"""Offline tab geometry and input on the software-rendered Pacific test desktop."""
import os, plistlib, subprocess, sys
from pathlib import Path
from PIL import Image

sys.path.insert(0, "/usr/lib/pacific-shell")
from pacificpilot.native import NativeSandbox

os.environ["PACIFIC_PILOT_VIEW"] = "0"
root = Path(__file__).resolve().parents[1]
app = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else root / "Stage/Tern.app"
ident = "local.app.TernWebKit"
mail = "mail.example.org — Tern"

def check(narrow):
    width, height, left = (680, 670, 20) if narrow else (1220, 850, 70)
    with NativeSandbox("/usr/lib/pacific-native", width=width, height=height, dark=narrow) as desk:
        folder = desk.home / ".local/share" / ident
        folder.mkdir(parents=True)
        (folder / "Settings.plist").write_bytes(plistlib.dumps({"mode": "dark" if narrow else "light", "squareTabs": narrow}))
        proc = subprocess.Popen([app / "Contents/Linux/Tern"], env=dict(desk.env, TERN_READER_ONLY="1"),
                                stdout=desk.log, stderr=desk.log)
        def expect(title):
            rows = desk("windows")["windows"]
            assert any(w["app"] == ident and w["title"] == title and w.get("active") for w in rows), rows
        def key(k):
            desk("key", keys="ctrl+" + k)
        def click(x, y=121):
            desk("click", x=left+x, y=y)
        def strip():
            path = desk.home / "strip.png"
            desk("look", area=[left, 97, width - 2*left, 48], path=str(path), cursor=False)
            with Image.open(path) as image:
                return image.convert("RGB")
        try:
            desk("wait", window=ident)
            expect("Tern")
            click(256)
            desk("type", text="mail.example.org")
            desk("key", keys="Return")
            expect(mail)
            # The second tab starts at x=234. Both edges must meet the toolbar.
            row = strip()
            bar, bed = row.getpixel((400, 44)), row.getpixel((400, 2))
            assert bed != bar
            assert all(row.getpixel((x, 40)) == bar for x in (235, 456))
            assert (row.getpixel((235, 7)) == bed) != narrow
            if narrow:
                desk("key", keys="ctrl+t", times=6)
                key("2")
                expect(mail)
                desk("drag", x=left+159, y=121, to_x=left+270, to_y=121)
                key("3")
                expect(mail)
                key("1")
                desk("move", x=left+325, y=121)
                click(325)
                key("3")
                expect("Tern")
            else:
                click(231, 138)
                expect("Tern")
                click(238)
                expect(mail)
                click(480)
                expect("Tern")
                assert strip().getpixel((695, 24)) == bed, "hover moved with the plus button"
                click(662)
                expect(mail)
                key("w")
                expect("Tern")
            key("q")
            assert proc.wait(6) == 0
            logs = desk.logs(150)
            assert "Traceback" not in logs and "FATAL:" not in logs, logs
        finally:
            if proc.poll() is None:
                proc.terminate()
                proc.wait(6)
        print("Narrow square tabs and reordering passed" if narrow else "Joined tab edges, hover and selection passed")

check(False)
check(True)
