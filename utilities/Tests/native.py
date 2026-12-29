"""Inspect installed launch behavior in Native's disposable outer sandbox under Pilot."""
from pathlib import Path
import os,sys,subprocess,tempfile,time,plistlib
sys.path.insert(0,"/usr/lib/pacific-native")
import naut
from host.apps import app_sandbox
stage=Path(__file__).resolve().parents[1]/".build"
assert os.getenv("PACIFIC_TEST")=="1" and Path.home().parent.name.startswith("pacific-pilot-")
for app in map(Path,sys.argv[1:]):
    with tempfile.TemporaryDirectory() as d:
        home=Path(d)
        name=app.stem
        info=plistlib.loads((app/"Contents/Info.plist").read_bytes())
        ident=info["CFBundleIdentifier"]
        path=home/"Applications"/app.name
        path.parent.mkdir()
        subprocess.run(["cp","-a","--reflink=auto",app,path],check=True)
        run=home/"run"
        run.mkdir(mode=0o700)
        display=str(Path(os.environ["XDG_RUNTIME_DIR"])/os.environ["WAYLAND_DISPLAY"])
        cmd,env=app_sandbox.prepare(home,ident,name,["/usr/bin/pacific","open",str(path)],"isolated",run,display)
        with open(stage/(ident+".log"),"wb") as out:
            p=subprocess.Popen(cmd,env=env,cwd=run,stdout=out,stderr=out)
            try:
                time.sleep(3)
                assert p.poll() is None,(ident,p.returncode)
                sock=next(p for p in run.glob("wayland-*") if p.is_socket())
                subprocess.run(["grim","-s","0.65",str(stage/(ident+".png"))],check=True,env=dict(env,WAYLAND_DISPLAY=sock.name))
                print(ident,"checked",flush=True)
            finally:
                p.terminate()
                p.wait(8)
