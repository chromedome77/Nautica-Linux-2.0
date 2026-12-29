"""WebKit, optional Reader and local library in disposable Pacific homes."""
import json,os,subprocess,sys,time
from pathlib import Path
sys.path.insert(0,"/usr/lib/pacific-shell")
from pacificpilot.sandbox import Sandbox

root=Path(__file__).resolve().parents[1]
app=Path(sys.argv[1]).resolve() if len(sys.argv)>1 else root/"Stage/Tern WebKit.app"
exe=app/"Contents/Linux/Tern WebKit"
os.environ["PACIFIC_PILOT_VIEW"]="0"

for blocked in (False,True):
    with Sandbox(width=1000 if blocked else 1320,height=780 if blocked else 880,software=True,dark=blocked,samples=False) as d:
        env=d.env.copy()
        if blocked:env["TERN_READER_ONLY"]="1"
        file=d.home/".local/share/local.app.TernWebKit/library.json"
        def library():return json.loads(file.read_bytes())
        def key(keys):d("key",keys=keys);time.sleep(.25)
        def expect(name):
            end=time.monotonic()+20
            while time.monotonic()<end:
                windows=d("windows")["windows"]
                if any(w["app"]=="local.app.TernWebKit" and w["title"]==name for w in windows):return
                assert proc.poll() is None,d.logs(15)
                time.sleep(.1)
            raise AssertionError((name,windows,d.logs(10)))
        def start():
            return subprocess.Popen([exe,"https://example.org/"],env=env,stdout=d.log,stderr=d.log)
        proc=start()
        try:
            normal="example.org — Tern" if blocked else "Example Domain — Tern"
            expect(normal);time.sleep(.9)
            assert file.exists() != blocked
            key("super+shift+r");expect("Example Domain — Reader — Tern")
            key("super+t");expect("Tern");key("super+1");expect("Example Domain — Reader — Tern")
            key("Escape");expect(normal)
            if not blocked:
                key("super+d");key("super+b");expect("Bookmarks — Tern")
                assert library()["bookmarks"][0]["url"]=="https://example.org/"
                key("Escape");expect(normal)
                d("click",x=1178,y=90);time.sleep(.5)
                d("click",x=1088,y=369);time.sleep(1)
                assert library()["mobile"]==["example.org"],library()
                key("super+y");expect("History — Tern")
                assert len(library()["history"])==1
                d("type",text="example");key("Return");expect(normal)
                key("super+q");assert proc.wait(8)==0
                proc=start();expect(normal);time.sleep(.9)
                assert library()["mobile"]==["example.org"] and len(library()["bookmarks"])==1
                key("super+d");assert not library()["bookmarks"]
                key("super+y");expect("History — Tern")
                d("click",x=919,y=198);time.sleep(.4)
                assert library()["history"]
                d("click",x=913,y=198);time.sleep(.4)
                assert not library()["history"]
            key("super+q");assert proc.wait(8)==0
            assert "Traceback" not in d.logs(60)
            print("Reader, cancellation and tab isolation passed", "without page permission" if blocked else "with WebKit, mobile preference, bookmark persistence and history clearing")
        except:
            d("look",path=str(root/".build/reader-failure.png"),cursor=False)
            raise
        finally:
            if proc.poll() is None:proc.terminate()
