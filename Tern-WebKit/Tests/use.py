"""Hands on a page, and memory against the Chromium Tern. use.py webkit|chromium"""
from pathlib import Path
import subprocess,sys,time
import psutil
sys.path.insert(0,"/usr/lib/pacific-shell")
from pacificpilot.sandbox import Sandbox
root=Path(__file__).resolve().parents[1]; kind=sys.argv[1]; out=root/".build/shots"
web=kind=="webkit"; ident="local.app.TernWebKit" if web else "local.app.Tern"
over=["bwrap","--dev-bind","/","/","--overlay-src",root/".engine/root/usr","--overlay-src","/usr","--ro-overlay","/usr","--"] if web and not Path("/usr/lib/libwebkit2gtk-4.1.so.0").exists() else []
app=root/"Stage/Tern WebKit.app/Contents/Linux/Tern WebKit" if web else Path.home()/"Applications/Tern.app/Contents/Linux/Tern"
def check(name,ok): print(("ok   " if ok else "FAIL ")+name,flush=True)
with Sandbox(width=1280,height=880,software=False,dark=False) as d:
    p=subprocess.Popen([*over,app,*(["http://example.org/"] if web else [])],env=dict(d.env,PACIFICWEB_QUIET="1"),stdout=d.log,stderr=d.log)
    title=lambda:next((w["title"] for w in d("windows")["windows"] if w["app"]==ident),"") or ""
    key=lambda k:d("key",keys=k)
    def until(word,most=15):
        t=time.monotonic()
        while time.monotonic()-t<most and p.poll() is None:
            if word in title(): return True
            time.sleep(.05)
        return False
    def go(u,word,tab=False):
        if tab: key("super+t"); time.sleep(.5)
        key("super+l"); d("type",text=u); key("Return"); return until(word)
    shot=lambda n:d("look",path=str(out/f"{kind}-{n}.png"),cursor=False)
    try:
        check("starts",until("Example Domain" if web else "Tern")); time.sleep(1)
        check("search page",go("en.wikipedia.org/wiki/Special:Search","Search")); time.sleep(3); shot("search")
        d("click",x=440,y=389); time.sleep(.3); d("type",text="Nautilus"); time.sleep(.5); shot("typed"); key("Return"); check("types into the page and searches",until("Nautilus")); time.sleep(2); shot("result")
        check("link page",go("www.iana.org/help/example-domains","Example Domains")); time.sleep(2); shot("iana")
        key("super+a"); time.sleep(.3); key("super+c"); time.sleep(.5)
        clip=subprocess.run(["wl-paste","-n"],env=d.env,capture_output=True,text=True,timeout=5).stdout; check(f"select all and copy ({len(clip)} characters)",len(clip)>200)
        check("long page",go("en.wikipedia.org/wiki/Linux","Linux")); time.sleep(3); shot("before"); d("scroll",x=640,y=500,clicks=10); time.sleep(1.5); shot("after")
        from PIL import Image,ImageChops
        a,b=(Image.open(out/f"{kind}-{n}.png").convert("RGB").crop((130,200,1150,760)) for n in ("before","after")); check("scrolls",ImageChops.difference(a,b).getbbox() is not None)
        for u,w in [("archlinux.org","Arch"),("github.com","GitHub"),("www.youtube.com","YouTube")]: go(u,w,True); time.sleep(2)
        time.sleep(6); mb=0;n=0
        for c in [psutil.Process(p.pid),*psutil.Process(p.pid).children(recursive=True)]:
            try: mb+=c.memory_full_info().pss>>20; n+=1
            except psutil.Error: pass
        print(f"     {kind}: {n} processes, {mb} MB with 4 pages",flush=True)
        shot("gpu"); key("super+q"); check("quits",p.wait(8)==0)
    finally:
        if p.poll() is None: p.terminate()
