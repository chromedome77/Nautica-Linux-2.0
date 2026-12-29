"""The app inside Nautica's own app sandbox, in a private desktop, without and with the "Page sandbox" permission.
native.py BUILT_NAUTICA_FOLDER"""
from pathlib import Path
import os,subprocess,sys,tempfile,time
import psutil
sys.path.insert(0,"/usr/lib/pacific-shell")
from pacificpilot.sandbox import Sandbox
nautica=Path(sys.argv[1]).resolve(); sys.path.insert(0,str(nautica)); import naut
from host.apps import app_sandbox
root=Path(__file__).resolve().parents[1]; out=root/".build/shots"
out.mkdir(parents=True,exist_ok=True)
with Sandbox(width=1280,height=880,software=True,dark=False) as d:
    for pages in (False,True):
        with tempfile.TemporaryDirectory(prefix="tern-native-") as tmp:
            home=Path(tmp); path=home/"Applications/Tern WebKit.app"; path.parent.mkdir()
            subprocess.run(["cp","-a","--reflink=auto",root/"Stage/Tern WebKit.app",path],check=True)
            run=home/"run"; run.mkdir(mode=0o700)
            os.environ["XDG_RUNTIME_DIR"]=d.env["XDG_RUNTIME_DIR"]
            cmd,env=app_sandbox.prepare(home,"tern","Tern WebKit",["/usr/bin/pacific","open",str(path)],"network",run,str(Path(d.env["XDG_RUNTIME_DIR"])/d.env["WAYLAND_DISPLAY"]),"http://en.wikipedia.org/wiki/Web_browser",pages=pages)
            p=subprocess.Popen(cmd,env=env,cwd=run,stdout=d.log,stderr=d.log)
            try:
                time.sleep(12); assert p.poll() is None,d.logs(30)
                d("look",path=str(out/f"native-{pages}.png"),cursor=False)
                web=[]
                for c in psutil.Process(p.pid).children(recursive=True):
                    try:
                        if c.name().startswith("WebKitWebProces"):
                            st=dict(l.split(":",1) for l in Path(f"/proc/{c.pid}/status").read_text().splitlines()); web.append((len(st["NSpid"].split()),st["Seccomp"].strip(),st["NoNewPrivs"].strip()))
                            seen=os.listdir(f"/proc/{c.pid}/root/home") if os.access(f"/proc/{c.pid}/root/home",os.R_OK) else "not readable"
                            print("   a page's process sees in /home:",seen)
                    except (psutil.Error,OSError): pass
                print("page sandbox",pages,"→ page processes (pid namespaces, seccomp, no new privileges):",web,flush=True)
                assert bool(web)==pages and all(n>=3 and s=="2" and p=="1" for n,s,p in web)
            finally: p.terminate(); p.wait(8)
    print(d.logs(8))
