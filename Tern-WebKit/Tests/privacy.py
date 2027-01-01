"""Offline checks on a private Nautica desktop. Pass a staged Tern.app to test that copy."""
import os, plistlib, subprocess, sys
from pathlib import Path
sys.path.insert(0, "/usr/lib/pacific-shell")
from pacificpilot.native import NativeSandbox

root = Path(__file__).resolve().parents[1]
app = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else root / "Stage/Tern.app"
client = app / "Contents/Frameworks"
resources = app / "Contents/Resources"
os.environ["PACIFIC_PILOT_VIEW"] = "0"
with NativeSandbox("/usr/lib/pacific-native", width=1220, height=850, dark=False) as desk:
    test = desk.home / "privacy"
    flags = subprocess.check_output(["pkg-config", "--cflags", "--libs", "glib-2.0"], text=True).split()
    subprocess.run(["cc", "-Wall", "-Wextra", "-Werror", "-I", root, root/"Tests/privacy.c", "-o", test,
                    "-L", client, "-lpacificweb", f"-Wl,-rpath,{client}", *flags], check=True)
    subprocess.run([test, desk.home/"engine", resources/"Windows.js"], env=desk.env, timeout=40, check=True)
    folder = desk.home / ".local/share/local.app.TernWebKit"
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "Settings.plist").write_bytes(plistlib.dumps({"startup": "private"}))
    previous = plistlib.dumps({"pages": ["https://example.com/"], "active": 0})
    (folder / "Session.plist").write_bytes(previous)
    proc = subprocess.Popen([app / "Contents/Linux/Tern"], env=desk.env, stdout=desk.log, stderr=desk.log)
    def expect(title):
        rows = desk("windows")["windows"]
        assert any(w["title"] == title and w.get("active") for w in rows), rows
    def key(keys):
        desk("key", keys="ctrl+" + keys)
    try:
        desk("wait", window="local.app.TernWebKit")
        expect("Private — Tern")
        key("t")
        expect("Private — Tern")
        key("n")
        expect("Tern")
        key("w")
        expect("Private — Tern")
        key("w")
        key("shift+n")
        expect("Private — Tern")
        key("q")
        assert proc.wait(8) == 0
        assert (folder/"Session.plist").read_bytes() == previous
        assert not (folder/"Library.plist").exists()
        assert "Traceback" not in desk.logs(120)
        print("Private startup, inherited tabs, explicit regular tab and preserved prior session passed")
    finally:
        if proc.poll() is None: proc.terminate(); proc.wait(8)
