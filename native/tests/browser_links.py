"""Run in a private test session. Optionally pass the extracted Browser package root."""
import os,sys,subprocess,tempfile,time
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.apps import app_sandbox

def launch(program,target):
    with tempfile.TemporaryDirectory() as tmp:
        place=Path(tmp)
        root=place/"run"
        root.mkdir(mode=0o700)
        home=place/"home"
        home.mkdir()
        store=Path(app_sandbox.private(home,"web"))
        (store/"page.html").write_text('<!doctype html><style>body{margin:0;background:#129d72}div{height:45vh;background:#673dd3}</style><div></div>')
        app_sandbox.prepare(home,"web","Browser",[program],"isolated",root,"unused",target)
        env=dict(PATH="/usr/bin",LANG="C.UTF-8",HOME=str(home),XDG_RUNTIME_DIR=str(root),
                 WLR_BACKENDS="headless",WLR_HEADLESS_OUTPUTS="1",WLR_RENDERER="pixman",WLR_XWAYLAND="/usr/bin/false")
        seat=subprocess.Popen(["labwc","-C",str(root)],env=env)
        try:
            for _ in range(100):
                if (root/"wayland-0").is_socket():break
                time.sleep(.05)
            import json
            args=app_sandbox.command(root,json.loads((root/"plan.json").read_text()),"wayland-0","")
            if len(sys.argv)>1 and "pacific-browser" in program:
                dest="/usr/lib/pacific-browser"
                source=Path(sys.argv[1]).resolve()/dest[1:]
                at=args.index("--")
                args[at:at]=["--ro-bind",str(source),dest]
            assert "--share-net" not in args and "--no-sandbox" not in args
            child=subprocess.Popen(args,env={"PATH":"/usr/bin"})
            try:
                env.update(WAYLAND_DISPLAY="wayland-0")
                for i in range(60):
                    time.sleep(.2)
                    assert child.poll() is None, "Browser closed"
                    frame=subprocess.run(["grim","-s","0.5","-t","ppm","-"],env=env,capture_output=True,timeout=3,check=True).stdout
                    if target.startswith("https:"):
                        if i>=15 and max(frame[64::127])>150:break
                    elif all(frame.count(bytes(rgb))>8000 for rgb in [(18,157,114),(103,61,211)]):break
                else:raise AssertionError("Missing page")
                print(program, target.split(":")[0], "passed",flush=True)
            finally:
                child.terminate()
                child.wait(5)
        finally:
            seat.terminate()
            seat.wait(5)

if __name__=="__main__":
    if os.getenv("PACIFIC_TEST")!="1":raise SystemExit("Private desktop only")
    for program in ("/usr/bin/chromium","/usr/bin/pacific-browser"):
        for target in ("https://example.invalid/","file:///home/app/page.html"):
            launch(program,target)
