"""Test the packaged Wine helper and extension export offline in a disposable Native app home."""
from pathlib import Path
import json, os, plistlib, shutil, subprocess, sys, time
from PIL import Image
sys.path[:0] = ["/usr/lib/pacific-shell", "/usr/lib/pacific-native"]
import naut
from host.apps import app_sandbox, app_permissions
from pacificpilot.native import NativeSandbox

os.environ["PACIFIC_PILOT_VIEW"] = "0"
root = Path(__file__).resolve().parents[1]
source = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else root/"Stage/Tern.app"
with NativeSandbox("/usr/lib/pacific-native", width=1300, height=880, dark=False) as d:
    app = d.home/"Applications/Tern.app"
    shutil.copytree(source, app)
    assert app_permissions.digest(source) == app_permissions.digest(app)
    runtime = d.home/"run"
    runtime.mkdir(mode=0o700, exist_ok=True)
    os.environ["XDG_RUNTIME_DIR"] = d.env["XDG_RUNTIME_DIR"]
    cmd, env = app_sandbox.prepare(d.home, "tern", "Tern", ["/usr/bin/pacific", "open", str(app)], "isolated",
        runtime, str(d.run/d.env["WAYLAND_DISPLAY"]), pages=True, folder="saves")
    home = Path(json.loads((runtime/"plan.json").read_text())["store"])
    downloads = d.home/".local/share/pacific-native/Downloads/Tern"
    state = home/".local/share/local.app.TernWebKit"
    proc = subprocess.Popen(cmd, env=env, cwd=runtime, stdout=d.log, stderr=d.log)
    def key(keys): d("key", keys=keys)
    def click(x, y): d("click", x=x, y=y)
    def wait(seconds=.35): d("wait", seconds=seconds)
    def capture(name):
        d("move", x=190, y=765)
        wait()
        d("look", area=[10, 94, 1280, 720], cursor=False, path=str(d.home/name))
    def badge(start=965, width=126):
        d("look", area=[start, 148, width, 21], cursor=False, path=str(d.home/"badge.png"))
        with Image.open(d.home/"badge.png") as image:
            return sum(b-r > 100 for r, g, b in image.convert("RGB").get_flattened_data()) > 25
    try:
        wait(3)
        click(210, 158)
        key("ctrl+shift+n")
        wait()
        assert badge(1105, 72) and not badge(), "Private badge missing"
        key("ctrl+shift+u")
        deadline = time.monotonic() + 35
        while not badge():
            assert time.monotonic() < deadline, d.logs(15)
            wait()
        capture("private.png")
        key("ctrl+shift+u")
        wait()
        assert not badge()
        click(1200, 158)
        capture("extensions.png")
        click(1025, 283)
        wait()
        key("Escape")
        assert not (downloads/"Tern Extensions").exists()
        click(1025, 283)
        wait()
        key("Return")
        wait()
        first = downloads/"Tern Extensions"
        assert len(list(first.glob("*.ternextension"))) == 3
        faq = "Developer FAQ.md"
        assert (first/faq).read_bytes() == (root/"Resources/Extensions"/faq).read_bytes()
        (first/faq).write_text("Keep this edit")
        custom = state/"Extensions"/"Sample.ternextension"
        custom.mkdir(parents=True)
        (custom/"Extension.plist").write_bytes(plistlib.dumps({"Name":"Sample", "Identifier":"test.sample",
            "Sites":["example.org"], "Script":"original.js", "Block":["test.example.org"]}))
        (custom/"original.js").write_text("1 + 1")
        (custom/"unlisted.txt").write_text("local notes")
        click(1258, 199)
        wait()
        click(724, 591)
        wait()
        click(1025, 283)
        wait()
        key("Return")
        wait()
        second = downloads/"Tern Extensions 2"
        assert (first/faq).read_text() == "Keep this edit"
        assert len(list(second.glob("*.ternextension"))) == 4
        copy = second/"test.sample.ternextension"
        assert sorted(x.name for x in copy.iterdir()) == ["Extension.plist","Script.js"]
        assert (copy/"Script.js").read_text() == "1 + 1"
        assert plistlib.loads((copy/"Extension.plist").read_bytes())["Block"] == ["test.example.org"]
        key("ctrl+q")
        proc.wait(10)
        assert "Traceback" not in d.logs(160), d.logs(20)
        print("Wine activation and reset, cancel, repeat export, FAQ, custom manifest and file selection passed")
    finally:
        if proc.poll() is None: proc.terminate(); proc.wait(8)
