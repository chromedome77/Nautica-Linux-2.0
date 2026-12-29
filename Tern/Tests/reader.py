"""Use real HTTPS, ephemeral profiles and a local, script-free reader."""
from pathlib import Path
import os,sys,time,subprocess
sys.path.insert(0,"/usr/lib/pacific-shell")
from pacificpilot.sandbox import Sandbox

root=Path(__file__).resolve().parents[1]
app=Path(sys.argv[1]).resolve() if len(sys.argv)>1 else root/"Stage/Tern.app"
os.environ["PACIFIC_PILOT_VIEW"]="0"
with Sandbox(width=1060,height=760,software=True,dark=False) as desk:
    def shot(name):
        time.sleep(.3)
        desk("look",path=str(root/f".build/reader-{name}.png"),cursor=False)
    def key(name):desk("key",keys=name)
    def expect(name):
        until=time.monotonic()+20
        while time.monotonic()<until:
            windows=desk("windows")["windows"]
            if any(w["app"]=="local.app.Tern" and w["title"]==name for w in windows):
                print("Verified",name);return
            time.sleep(.12)
        raise AssertionError((name,windows))
    def enter(address):
        key("super+l")
        desk("type",text=address)
        key("Return")
    proc=subprocess.Popen([app/"Contents/Linux/Tern"],env=dict(desk.env,TERN_READER_ONLY="1"),stdout=desk.log,stderr=desk.log)
    try:
        expect("Tern")
        shot("start")
        enter("example.org")
        expect("Example Domain — Tern")
        shot("example")
        enter("www.iana.org/help/example-domains")
        expect("Example Domains — Tern")
        shot("iana")
        desk("click",x=206,y=304)
        expect("Domain Name Services — Tern")
        shot("link")
        key("super+[");expect("Example Domains — Tern")
        key("super+[");expect("Example Domain — Tern")
        key("super+]");expect("Example Domains — Tern")
        key("super+t");expect("Tern")
        enter("swift programming")
        expect("swift programming at DuckDuckGo — Tern")
        shot("search")
        enter("www.iana.org")
        key("super+w");expect("Example Domains — Tern")
        key("super+q")
        assert proc.wait(8)==0
        assert not (desk.home/".local/share/pacific-web").exists()
        logs=desk.logs(200)
        assert all(word not in logs for word in ("Traceback (most recent call last)", "FATAL:", "CRITICAL **"))
        print("Reader, history and tab cleanup passed")
    except:
        shot("failed")
        print(desk.logs(15))
        raise
    finally:
        if proc.poll() is None:proc.terminate()
