"""Exercise the installed Native guest boundary without changing a real desktop or any app grants."""
import os,sys,subprocess as sp,tempfile,time,shutil,zipfile
from pathlib import Path
sys.path.insert(0,"/usr/lib/pacific-native")
import naut
from host.apps import app_sandbox

apps,proof=map(lambda f:Path(f).resolve(),sys.argv[1:3])
for name in ("Roller","Pacific Installer","Sample App"):
    with tempfile.TemporaryDirectory() as folder:
        home=Path(folder);run=home/"run";run.mkdir(mode=0o700)
        bundle=home/"Applications"/(name+".app")
        bundle.parent.mkdir()
        sp.run(["cp","-a","--reflink=auto",(proof if name=="Sample App" else apps)/bundle.name,bundle],check=True)
        display=str(Path(os.environ["XDG_RUNTIME_DIR"])/os.environ["WAYLAND_DISPLAY"])
        target=None
        if name=="Roller":
            with zipfile.ZipFile(home/"Field Notes.zip","w") as z:z.writestr("Demo.txt","Hello!")
            target=home/"Field Notes.zip"
        if name=="Pacific Installer":
            shutil.copy(proof/"sample.deb",home/"Sample.deb")
            target=home/"Sample.deb"
        cmd,env=app_sandbox.prepare(home,"sample",name,["/usr/bin/pacific","open",str(bundle)],"isolated",run,display,target)
        proc=sp.Popen(cmd,env=env,cwd=run)
        try:
            for i in range(45):
                time.sleep(.2)
                assert proc.poll() is None,name
                if i>18 and (socket:=next((p for p in run.glob("wayland-*") if p.is_socket()),None)):break
            else:raise AssertionError("Guest compositor missing")
            sp.run(["grim","-s","0.60",str(proof/("native-"+name+".png"))],env=dict(env,WAYLAND_DISPLAY=socket.name),check=True)
            print("Captured",name,flush=True)
        finally:
            proc.terminate();proc.wait(8)
