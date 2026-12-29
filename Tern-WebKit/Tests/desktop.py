"""Use private Pacific sessions only. Online checks load public pages without signing in."""
from pathlib import Path
import os, subprocess, sys, time, plistlib
sys.path.insert(0,"/usr/lib/pacific-shell")
from pacificpilot.sandbox import Sandbox

root = Path(__file__).resolve().parents[1]
app = Path(sys.argv[1]).resolve() if len(sys.argv)>1 else root/"Stage/Tern.app"
info = plistlib.loads((app/"Contents/Info.plist").read_bytes())
for key, expected in plistlib.loads((root/"App/Info.plist").read_bytes()).items():
    assert info.get(key)==expected, key
assert (app/"Contents/Resources/AppIcon.png").read_bytes()==(root/"App/Resources/AppIcon.png").read_bytes()
os.environ["PACIFIC_PILOT_VIEW"]="0"

def sandboxed(pid):
    import psutil
    renderers=0
    for child in psutil.Process(pid).children(recursive=True):
        try:
            words=child.cmdline()
            if "--type=renderer" not in words:continue
            assert not set(words).intersection(["--no-sandbox","--disable-seccomp-filter-sandbox"])
            rows=dict(s.split(":",1) for s in Path(f"/proc/{child.pid}/status").read_text().splitlines())
            assert rows["NoNewPrivs"].strip()=="1" and rows["Seccomp"].strip()=="2"
            assert len(rows["NSpid"].split())>1
            renderers+=1
        except (psutil.NoSuchProcess,FileNotFoundError):pass
    assert renderers>0
    print(f"{renderers} Chromium renderer(s) with nested PID namespace, NoNewPrivs and seccomp filtering")

def check(dark):
    label="dark" if dark else "light"
    with Sandbox(width=860 if dark else 1280,height=660 if dark else 880,software=True,dark=dark) as desk:
        def snap(name): desk("look",path=str(root/f".build/{name}.png"),cursor=False)
        def key(keys): desk("key",keys=keys)
        def enter(text):
            key("super+l")
            desk("type",text=text)
            key("Return")
        def expect(title):
            until=time.monotonic()+14
            while time.monotonic()<until:
                windows=desk("windows")["windows"]
                if any(w["app"]=="local.app.Tern" and w["title"]==title for w in windows):
                    print("Verified", title)
                    return
                time.sleep(.12)
            raise AssertionError((title,windows))
        env=dict(desk.env,PACIFICWEB_QUIET="1")
        proc=subprocess.Popen([app/"Contents/Linux/Tern"],env=env,stdout=desk.log,stderr=desk.log)
        try:
            expect("Tern")
            time.sleep(.45)
            snap(label)
            enter("http://example.org")
            expect("Tern")
            assert not (desk.home/".local/share/pacific-web").exists()
            key("Escape")
            if dark:
                for _ in range(7):key("super+t")
                snap("overflow")
                for _ in range(7):key("super+w")
                expect("Tern")
            else:
                enter("example.org")
                expect("Example Domain — Tern")
                enter("www.google.com")
                expect("Google — Tern")
                key("super+[")
                expect("Example Domain — Tern")
                key("super+]")
                expect("Google — Tern")
                key("super+t")
                expect("Tern")
                enter("swift programming")
                expect("swift programming - Google Search — Tern")
                time.sleep(.7)
                snap("results")
                sandboxed(proc.pid)
                key("super+w")
                expect("Google — Tern")
                key("super+shift+t")
                expect("swift programming - Google Search — Tern")
                key("super+w")
                expect("Google — Tern")
                key("super+t")
                enter("tern-test.invalid")
                expect("tern-test.invalid — Tern")
                time.sleep(.8)
                snap("offline")
                enter("example.org")
                expect("Example Domain — Tern")
                key("super+w")
                expect("Google — Tern")
            key("super+q")
            assert proc.wait(8)==0
            logs=desk.logs(200)
            assert not any(word in logs for word in ("Traceback (most recent call last)", "FATAL:", "pages didn't end","Pages can't be shown","CRITICAL **"))
            print("Passed",label)
        except:
            snap("failed")
            print(desk.logs(15))
            raise
        finally:
            if proc.poll() is None: proc.terminate()
for dark in [True,False]:check(dark)
