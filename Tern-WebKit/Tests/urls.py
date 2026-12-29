"""Tern WebKit in a private desktop: real pages, history, WebKit's own sandbox. Until webkit2gtk-4.1 is installed, its unpacked copy is laid over /usr."""
from pathlib import Path
import os,subprocess,sys,time
import psutil
sys.path.insert(0,"/usr/lib/pacific-shell")
from pacificpilot.sandbox import Sandbox
root=Path(__file__).resolve().parents[1]; out=root/".build/shots"; out.mkdir(parents=True,exist_ok=True)
over=[] if Path("/usr/lib/libwebkit2gtk-4.1.so.0").exists() else ["bwrap","--dev-bind","/","/","--overlay-src",root/".engine/root/usr","--overlay-src","/usr","--ro-overlay","/usr","--"]
soft="--gpu" not in sys.argv
urls=[("example.com","Example Domain"),("en.wikipedia.org/wiki/Web_browser","Web browser"),("archlinux.org","Arch Linux"),("github.com","GitHub"),("www.youtube.com","YouTube"),("expired.badssl.com","expired.badssl.com")]
with Sandbox(width=1280,height=880,software=soft,dark=False) as d:
    p=subprocess.Popen([*over,root/"Stage/Tern WebKit.app/Contents/Linux/Tern WebKit"],env=dict(d.env,PACIFICWEB_QUIET="1"),stdout=d.log,stderr=d.log)
    title=lambda:next((w["title"] for w in d("windows")["windows"] if w["app"]=="local.app.TernWebKit"),None)
    def expect(word,most=20):
        t=time.monotonic()
        while time.monotonic()-t<most:
            if p.poll() is not None: raise SystemExit(f"ended with {p.returncode}\n{d.logs(30)}")
            if word in (title() or ""): return time.monotonic()-t
            time.sleep(.05)
        d("look",path=str(out/"failed.png"),cursor=False); raise SystemExit(f"waited for {word!r}, has {title()!r}\n{d.logs(30)}")
    key=lambda k:d("key",keys=k)
    try:
        print("start",f"{expect('Tern'):.2f}s",flush=True); time.sleep(1)
        for u,name in urls:
            key("super+t"); time.sleep(.5); key("super+l"); d("type",text=u); key("Return")
            took=expect(name); time.sleep(4); d("look",path=str(out/(u.split("/")[0]+".png")),cursor=False)
            print(f"{u}: title after {took:.2f}s → {title()}",flush=True)
        kids=[]
        for c in psutil.Process(p.pid).children(recursive=True):
            try:
                if "WebKit" in c.name() and c.name()!="Tern WebKit":
                    st=dict(l.split(":",1) for l in Path(f"/proc/{c.pid}/status").read_text().splitlines())
                    kids.append((c.name(),len(st["NSpid"].split()),st["Seccomp"].strip(),st["NoNewPrivs"].strip(),c.memory_full_info().pss>>20))
            except (psutil.Error,OSError): pass
        print("process, pid namespaces, seccomp, no new privileges, MB:"); [print(" ",k) for k in kids]
        key("super+w"); time.sleep(.5); print("after closing a tab:",title())
        key("super+l"); d("type",text="example.com"); key("Return"); print("next page",f"{expect('Example Domain'):.2f}s"); key("super+["); expect("YouTube"); key("super+]"); expect("Example Domain"); print("back and forward work")
        key("super+q"); print("quit",p.wait(8))
    finally:
        if p.poll() is None: p.terminate()
    print(d.logs(12))
