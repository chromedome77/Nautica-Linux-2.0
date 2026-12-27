"""Exercise the Firefox application launcher and its Isolated override on a disposable desktop."""
from contextlib import ExitStack
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
from unittest.mock import patch

def until(ready):
    end=time.monotonic()+25
    while not ready():
        if time.monotonic()>end:raise RuntimeError("Firefox did not reach the expected window state")
        time.sleep(.1)

def check(installed,evidence):
    source=Path("/usr/lib/pacific-native") if installed else Path(__file__).resolve().parents[1]
    sys.path[:0]=[str(source),"/usr/lib/pacific-shell"]
    import naut
    from host.apps import app_service,spaces
    from host.core.isolation import stop
    from pacificpilot.sandbox import Hands

    with ExitStack() as stack:
        home=Path(stack.enter_context(tempfile.TemporaryDirectory()))
        env=dict(PATH="/usr/bin",LANG="C.UTF-8",HOME=str(home),XDG_RUNTIME_DIR=str(home),WLR_BACKENDS="headless",
                 WLR_HEADLESS_OUTPUTS="1",WLR_RENDERER="pixman",WLR_XWAYLAND="/usr/bin/false")
        seat=subprocess.Popen(["/usr/bin/labwc","-C",str(home)],env=env,stderr=subprocess.DEVNULL)
        stack.callback(stop,seat)
        until(lambda:(home/"wayland-0").is_socket())
        stack.enter_context(patch.dict(os.environ,HOME=str(home),XDG_RUNTIME_DIR=str(home),WAYLAND_DISPLAY="wayland-0",XDG_DATA_DIRS="/usr/share"))
        stack.enter_context(patch.object(spaces,"rooms",return_value=home/"spaces"))
        service=app_service.Controller()
        stack.callback(service.close)
        service.look()
        fox=next(app for app in service.shared.values() if app.launcher=="firefox")
        assert fox.argv==("/usr/lib/firefox/firefox",)
        for mode,title in (("network","Example Domain"),("isolated","Problem loading page")):
            stamp=service.spec(fox.key,fox)[1]
            if mode=="isolated":
                reply=service.handle(f"access {fox.key}\t{stamp}\tisolated".encode(),lambda:False)
                assert reply.startswith("changed")
            assert service.mode(fox.key,stamp)==mode
            reply=service.handle(("open "+fox.key).encode(),lambda:False)
            assert reply.startswith("started"),reply.splitlines()[0]
            child,folder=service.children[fox.key]
            run=Path(folder.name)
            plan=json.loads((run/"plan.json").read_text())
            assert plan["network"]==(mode=="network") and plan["args"]==list(fox.argv)
            until(lambda:(run/"wayland-0").is_socket())
            # Send keys only to this app's private compositor. Wait out the first-run tab.
            hand=Hands(dict(HOME=str(home),PATH="/usr/bin",XDG_RUNTIME_DIR=str(run),WAYLAND_DISPLAY="wayland-0"),sys.stderr)
            try:
                def shown(prefix):
                    return any(w["app"]=="firefox" and w["title"].startswith(prefix) for w in hand("windows")["windows"])
                until(lambda:shown(""))
                time.sleep(3)
                hand("key",keys="Escape")
                hand("key",keys="ctrl+t")
                hand("wait",seconds=2,quiet=.3)
                hand("key",keys="ctrl+l")
                hand("type",text="https://example.org/")
                hand("key",keys="Return")
                until(lambda:shown(title))
                print("Firefox",mode,title,flush=True)
                if evidence:
                    evidence.mkdir(parents=True,exist_ok=True)
                    hand("look",path=str(evidence/(mode+".png")),cursor=False)
            finally:
                hand.close()
                service.close()

if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--installed",action="store_true")
    parser.add_argument("--evidence",type=Path)
    args=parser.parse_args()
    check(args.installed,args.evidence)
