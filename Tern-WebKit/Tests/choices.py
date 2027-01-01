"""Settings, themes, extensions and the move from Tern 1, checked in the app itself: python3 -IB Tests/choices.py TERN.app"""
import json, os, plistlib, subprocess, sys, tempfile
from pathlib import Path
app = Path(sys.argv[1])
with tempfile.TemporaryDirectory() as tmp:
    home = Path(tmp); own = home/".local/share/local.app.TernWebKit"; own.mkdir(parents=True)
    (own/"Settings.plist").write_bytes(plistlib.dumps({"theme": "Rose", "search": "Startpage", "unknown": 3}))
    (own/"library.json").write_text(json.dumps(before := {"bookmarks": [{"url": "https://example.org/", "title": "Old", "date": 0}], "history": [], "mobile": ["example.org"]}))
    for name, extra in {"Good": {}, "No name": {"Name": ""}, "Bad site": {"Sites": ["ex ample"]}, "Escape": {"Script": "../../secret.js"}}.items():
        d = own/"Extensions"/(name + ".ternextension"); d.mkdir(parents=True)
        (d/"Extension.plist").write_bytes(plistlib.dumps({"Name": name, "Identifier": "t." + name.lower().replace(" ", "-"), "Version": "1", "Developer": "T", "Summary": "", "Sites": ["example.org"], "Script": "s.js", **extra}))
        (d/"s.js").write_text("1")
    env = {**os.environ, "HOME": tmp, "XDG_DATA_HOME": str(home/".local/share")}
    r = subprocess.run([str(app/"Contents/Linux/Tern"), "--check"], env=env, capture_output=True, text=True, timeout=60)
    assert r.returncode == 0, r.stderr[-900:]
    out = json.loads(r.stdout.splitlines()[-1])
    assert out["theme"] == "Rose" and out["search"] == "https://www.startpage.com/do/search?q=a%20b%26c", out
    assert sorted(x for x in out["extensions"] if x.startswith("t.")) == ["t.good"], out
    assert {"tern.dark-pages", "tern.quiet-pages", "tern.still-pages"} <= set(out["extensions"]), out
    assert out["contrast"] >= 4.5, out
    assert out["bookmarks"] == ["Old"] and json.loads((own/"library.json").read_text()) == before, out
    assert out["trackers"] > 50, out
print("Settings, themes, extensions and moving from Tern 1 passed")
