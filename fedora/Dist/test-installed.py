#!/usr/bin/python3 -IB
"""Use a new Wayland display with no host session or input."""
from pathlib import Path
from tempfile import TemporaryDirectory
from contextlib import ExitStack
import os, time, subprocess, sys, shlex
from PIL import Image

base = Path.home()
desktop = base / ".local/share/applications/local.nautica.Desktop.desktop"
install = base / ".local/opt/nautica-linux-2.0"
cmd = shlex.split(next(line[5:] for line in desktop.read_text().splitlines() if line.startswith("Exec=")))
assert cmd == [str(base/".local/bin/nautica"),"window","--software"]
subprocess.run(["desktop-file-validate",desktop],check=True)
subprocess.run([cmd[0],"check"],check=True)
def end(p):
    if p.poll() is None:
        p.terminate()
        try: p.wait(timeout=3)
        except subprocess.TimeoutExpired: p.kill(); p.wait()
with TemporaryDirectory(prefix="nautica-test-") as d, ExitStack() as stack:
    test=Path(d)
    (test/".local/opt").mkdir(parents=True)
    (test/".local/opt"/install.name).symlink_to(install,target_is_directory=True)
    env=dict(PATH="/usr/bin",HOME=d,LANG="C.UTF-8",XDG_RUNTIME_DIR=d,XDG_SESSION_TYPE="wayland",
             XDG_CONFIG_HOME=d,XDG_DATA_HOME=d,XDG_CACHE_HOME=d,XDG_CONFIG_DIRS=d)
    log=stack.enter_context((test/"seat.log").open("w"))
    seat=subprocess.Popen(["/usr/bin/labwc","-C",install/"usr/lib/pacific-native/labwc"],
            env=dict(env,WLR_BACKENDS="headless",WLR_HEADLESS_OUTPUTS="1",WLR_RENDERER="pixman",
                     WLR_XWAYLAND="/usr/bin/false",LABWC_UPDATE_ACTIVATION_ENV="0"),stderr=log,stdout=log)
    stack.callback(end,seat)
    for _ in range(100):
        sockets = [f for f in test.glob("wayland-*") if f.is_socket()]
        if sockets: break
        time.sleep(.05)
    if not sockets: sys.exit("Private display unavailable.")
    env["WAYLAND_DISPLAY"]=sockets[0].name
    desktop_proc=subprocess.Popen(cmd,env=env,stdin=subprocess.DEVNULL)
    stack.callback(end,desktop_proc)
    frame=test/"frame.png"
    for _ in range(20):
        time.sleep(.5)
        if desktop_proc.poll() is not None: sys.exit("Nautica exited before the test completed.")
        subprocess.run(["/usr/bin/grim",frame],env=env,check=True)
        with Image.open(frame) as im:
            if len(set(im.convert("RGB").resize((120,75)).get_flattened_data()))>300:
                print("Installed Nautica desktop rendered on a private %d × %d Wayland display."%im.size)
                if len(sys.argv)==2: im.save(sys.argv[1])
                break
    else: sys.exit("The desktop did not draw a recognizable frame.")
    time.sleep(2)
    assert desktop_proc.poll() is None
    end(seat)
    print("Nautica stayed open. Private seat stopped.")
