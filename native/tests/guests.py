"""Smoke test the isolated shell on a disposable Wayland desktop."""
import sys
import time
import subprocess
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import naut
from host.core.registry import terminal, REGISTRY
from host.core.isolation import Workspace, guest_command


def check(item):
    print("Testing", item.id, flush=True)
    command = terminal()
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
        workspace.client=subprocess.Popen(guest_command(str(sock),command,interactive=True),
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
    check(REGISTRY["terminal"])
