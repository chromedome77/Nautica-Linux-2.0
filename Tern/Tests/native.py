"""Exercise Nautica's installed app launcher with a disposable home and outer sandbox."""
from pathlib import Path
import os,subprocess,sys,tempfile,time
sys.path.insert(0,"/usr/lib/pacific-native")
import naut
from host.apps import app_sandbox
root = Path(__file__).resolve().parents[1]
app = Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory(prefix="tern-native-") as tmp:
    home = Path(tmp)
    path = home/"Applications/Tern.app"
    path.parent.mkdir()
    subprocess.run(["cp","-a","--reflink=auto",app,path],check=True)
    run = home/"run"
    run.mkdir(mode=0o700)
    display = str(Path(os.environ["XDG_RUNTIME_DIR"])/os.environ["WAYLAND_DISPLAY"])
    cmd,env = app_sandbox.prepare(home, "tern", "Tern", ["/usr/bin/pacific","open",str(path)], "network",run,display,"https://example.org/")
    process = subprocess.Popen(cmd,env=env,cwd=run)
    try:
        for _ in range(45):
            time.sleep(.2)
            if process.poll()!=None: raise RuntimeError("Nautica guest closed early")
            if _>24 and (socket:=next((p for p in run.glob("wayland-*") if p.is_socket()),None)):break
        else: raise RuntimeError("Missing guest compositor")
        subprocess.run(["grim","-s","0.8",str(root/".build/native.png")],check=True,env=dict(env,WAYLAND_DISPLAY=socket.name))
        print("Captured Native guest")
    finally:
        process.terminate()
        process.wait(6)
