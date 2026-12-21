"""Smoke test each installed guest on a disposable Wayland desktop."""
import sys
import os
import time
import subprocess
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from registry import guests, authorize_guest, terminal, REGISTRY
from isolation import Workspace, guest_command


def check(item):
    print("Testing", item.id, flush=True)
    interactive = item is REGISTRY["terminal"]
    command = terminal() if interactive else authorize_guest(item.id)
    workspace = Workspace(item, command)
    try:
        runtime=Path(workspace.folder.name)
        deadline=time.monotonic()+10
        while time.monotonic()<deadline:
            sock=next((s for s in runtime.glob("wayland-*") if s.is_socket()), None)
            if sock:
                break
            time.sleep(.05)
        assert sock, "Compositor unavailable"
        workspace.client=subprocess.Popen(guest_command(str(sock),command,interactive=interactive),
                    env={"PATH":"/usr/bin"}, stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL)
        end=time.monotonic()+10
        drawn=False
        while time.monotonic()<end and workspace.client.poll() is None:
            frame=subprocess.run(["/usr/bin/grim","-s","0.1","-t","ppm","-"],
                    env={"XDG_RUNTIME_DIR":str(runtime),"WAYLAND_DISPLAY":sock.name},
                    capture_output=True,timeout=3)
            if not frame.returncode and len(set(frame.stdout.split(b"\n",3)[-1]))>5:
                drawn=True
                break
            time.sleep(.2)
        time.sleep(.5)
        assert drawn and workspace.client.poll() is None, item.id+" failed to render"
        print("PASS",item.id,flush=True)
    finally:
        workspace.close()
        assert not runtime.exists() and workspace.server.poll() is not None

if __name__=="__main__":
    for app in [*guests(), REGISTRY["terminal"]]:
        if len(sys.argv)==1 or app.id in sys.argv[1:]:
            check(app)
