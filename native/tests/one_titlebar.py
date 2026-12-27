"""python3 -IB native/tests/one_titlebar.py evidence-folder [folder that holds pacifickit] program...

Opens each program as an isolated app on a hidden display and photographs what is inside the system's frame."""
import json,os,subprocess,sys,tempfile,time
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.apps import app_sandbox

def photograph(argv,out,kit=None):
    with tempfile.TemporaryDirectory() as tmp:
        root,home=Path(tmp)/"run",Path(tmp)/"home"
        root.mkdir(mode=0o700)
        home.mkdir()
        # The launcher checks that a bundle is the person's own.
        account=Path.home() if any(w.startswith(str(Path.home())) for w in argv) else home
        real,app_sandbox.private=app_sandbox.private,lambda _,key:real(home,key)
        try:app_sandbox.prepare(account,"one","Sample",argv,"isolated",root,"unused")
        finally:app_sandbox.private=real
        env=dict(PATH="/usr/bin",LANG="C.UTF-8",HOME=str(home),XDG_RUNTIME_DIR=str(root),
                 WLR_BACKENDS="headless",WLR_HEADLESS_OUTPUTS="1",WLR_RENDERER="pixman",WLR_XWAYLAND="/usr/bin/false")
        seat=subprocess.Popen(["labwc","-C",str(root)],env=env,stderr=subprocess.DEVNULL)
        try:
            until=time.monotonic()+5
            while not (root/"wayland-0").is_socket():
                assert time.monotonic()<until
                time.sleep(.05)
            args=app_sandbox.command(root,json.loads((root/"plan.json").read_text()),"wayland-0","")
            if kit:
                at=args.index("--")
                args[at:at]=["--ro-bind",str(Path(kit).resolve()),"/usr/lib/pacific-shell/pacifickit"]
            child=subprocess.Popen(args,env={"PATH":"/usr/bin"})
            time.sleep(5)
            assert child.poll() is None,argv
            subprocess.run(["grim","-s","0.6",str(out)],env=env|{"WAYLAND_DISPLAY":"wayland-0"},check=True)
            child.terminate()
            child.wait(5)
        finally:
            seat.terminate()
            seat.wait(5)

if __name__=="__main__":
    folder,*rest=sys.argv[1:]
    kit=rest.pop(0) if Path(rest[0],"titlebar.py").is_file() else None
    for program in rest:
        argv=["/usr/bin/pacific","open",program] if program.endswith(".app") else [program]
        photograph(argv,Path(folder)/(Path(program).stem+".png"),kit)
        print(program,"opened")
