"""Run only on a disposable Pacific test desktop. Never launches Steam or reads its data."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import shlex

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import app_service
import isolation

if len(sys.argv)==2 and sys.argv[1]=="probe":
    assert Path(os.environ["XDG_RUNTIME_DIR"]).resolve()==Path.cwd()
    assert Path(os.environ["WAYLAND_DISPLAY"]).parent == Path(".")
    assert Path(os.environ["WAYLAND_DISPLAY"]).is_socket()
    assert os.environ.get("DISPLAY","").startswith(":")
    assert not os.getenv("LD_PRELOAD")
    subprocess.run(["/usr/bin/wayland-info"],stdout=subprocess.DEVNULL,check=True,timeout=8)
    import ctypes
    xlib=ctypes.CDLL("libX11.so.6")
    xlib.XOpenDisplay.restype=ctypes.c_void_p
    session=xlib.XOpenDisplay(None)
    assert session
    xlib.XCloseDisplay(ctypes.c_void_p(session))
    Path("passed").touch()
    sys.exit()

assert os.environ.get("PACIFIC_TEST")=="1"
with tempfile.TemporaryDirectory(dir=os.environ["XDG_RUNTIME_DIR"]) as tmp:
    runtime=Path(tmp)
    command,env=app_service.command("steam",Path("/usr/bin/steam"),runtime,runtime)
    args=shlex.split(command[-1])
    assert args.pop()=="/usr/bin/steam"
    command[-1]=shlex.join([*args,"/usr/bin/python3","-IB",str(Path(__file__).resolve()),"probe"])
    env["WLR_RENDERER"]="pixman"
    child=subprocess.Popen(command,env=env,cwd=runtime,stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL)
    try:
        assert child.wait(timeout=18)==0 and (runtime/"passed").is_file()
    finally:
        isolation.stop(child)
print("Private labwc, Wayland and Xwayland environment passed.",file=sys.stderr)
