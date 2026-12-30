"""Isolated Pacific menu service, launchers and virtual keyboard. No real seat access."""
from pathlib import Path
from contextlib import ExitStack
from tempfile import TemporaryDirectory
import json, os, shutil, socket, struct, subprocess, sys, time

dist = Path(__file__).resolve().parents[1]/"Dist"
tools = shutil.which("wtype")
if not tools:
    sys.exit("Use wtype from the signed Fedora package on PATH.")
with TemporaryDirectory() as d, ExitStack() as stack:
    home = Path(d)
    env = dict(PATH="/usr/bin", HOME=d, XDG_RUNTIME_DIR=d, LANG="C.UTF-8", XDG_CONFIG_HOME=d,
               GDK_BACKEND="wayland", SDL_VIDEO_DRIVER="wayland", XDG_SESSION_TYPE="wayland",
               XDG_CURRENT_DESKTOP="PacificNative", GSK_RENDERER="cairo", LIBGL_ALWAYS_SOFTWARE="1")
    def launch(args, **changes):
        p = subprocess.Popen(args, cwd=dist, env=env|changes,stdin=subprocess.DEVNULL,stdout=subprocess.PIPE)
        def end():
            if p.poll() is None:
                p.terminate()
                try: p.wait(timeout=3)
                except subprocess.TimeoutExpired: p.kill(); p.wait()
        stack.callback(end)
        return p
    seat = launch(["labwc","-C",d], WLR_BACKENDS="headless",WLR_RENDERER="pixman",
                  WLR_HEADLESS_OUTPUTS="1",WLR_XWAYLAND="/usr/bin/false",LABWC_UPDATE_ACTIVATION_ENV="0")
    for _ in range(100):
        paths = [p for p in home.glob("wayland-*") if p.is_socket()]
        if paths:
            break
        time.sleep(.05)
    env["WAYLAND_DISPLAY"]=paths[0].name
    menu = stack.enter_context(socket.socket(socket.AF_UNIX,socket.SOCK_SEQPACKET))
    menu.bind(str(home/("pacific-menu-"+paths[0].name)))
    menu.listen(6)
    menu.settimeout(6)
    def connect():
        channel = stack.enter_context(menu.accept()[0])
        channel.settimeout(5)
        msg = json.loads(channel.recv(16384))
        assert msg["application"]=="Nautica Setup"
        return channel,msg
    def key(name):
        subprocess.run([tools,"-k",name],env=env,check=True)
        time.sleep(.2)
    def named(p):
        return p.communicate(timeout=4)[0].strip()
    def send(c,n):
        c.send(struct.pack("=i",n))
        time.sleep(.15)
    keyboard = launch([tools,"-k","Shift_L","-s","42000"])
    time.sleep(.2)
    first = launch(["./nautica_setup.sh"])
    time.sleep(1.3)
    c,one = connect()
    assert one["rows"][1]["checked"]
    time.sleep(.25)
    if len(sys.argv)==2:
        subprocess.run(["grim",sys.argv[1]],env=env,check=True)
    second = launch(["./nautica-welcome","Fedora","CPU","GPU","RAM","existing"])
    c2,two = connect()
    assert not two["rows"][2]["enabled"] and c.recv(1024)==b""
    send(c2,two["revision"]*100+3)
    assert second.poll() is None
    key("Down")
    selected=json.loads(c2.recv(16384))
    assert selected["rows"][3]["checked"]
    send(c2,selected["revision"]*100+1)
    assert named(second)==b"check" and first.poll() is None
    c3,three = connect()
    assert three["rows"][1]["checked"]
    key("F10")
    assert struct.unpack("=i",c3.recv(4))[0]==0
    send(c3,-1)
    key("Right")
    assert struct.unpack("=i",c3.recv(4))[0]>0
    send(c3,-2)
    key("Escape")
    first.wait(timeout=4)
    assert c3.recv(1024)==b"" and first.returncode==0
    print("Pacific menu focus, two windows, disabled action, navigation and release passed.")
    for desktop in ("GNOME","X-Cinnamon","KDE"):
        p=launch(["./nautica_setup.sh"], XDG_CURRENT_DESKTOP=desktop)
        time.sleep(1.1)
        assert p.poll() is None,desktop
        key("Escape")
        p.wait(timeout=5)
        assert p.returncode==0
        print(desktop,"dialog opened and cancelled.")

    direct = ["/usr/bin/python3","-IB","-c",
              "import runpy; f=runpy.run_path('setup.py'); print(f['choose'](f['specs']()))"]
    for desktop,path in (("GNOME","/nonexistent"),("KDE",os.environ["PATH"])):
        if desktop=="KDE" and not shutil.which("kdialog"):
            continue
        p=launch(direct,XDG_CURRENT_DESKTOP=desktop,PATH=path,QT_QPA_PLATFORM="wayland")
        time.sleep(1.2)
        assert p.poll() is None,desktop
        key("Escape")
        assert named(p)==b"None"
        print(desktop, "native dialog cancelled without an action.")
