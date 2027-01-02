"""Private integration check. Run with Desktop and optional extracted native directory.
Requires Chromium, GNOME Text Editor, wl-clipboard and the bundled window server.
"""
from contextlib import contextmanager, ExitStack
import os
from pathlib import Path
import subprocess as sp
import sys
import tempfile
import time

native = Path(sys.argv[2]).resolve() if len(sys.argv)>2 else Path(__file__).resolve().parents[1]
sys.path[:0] = [str(native),sys.argv[1]]
import naut
from host.apps import app_sandbox
from pacificpilot.hand import Hand


def wait(check, timeout=5):
    stop=time.monotonic()+timeout
    while time.monotonic()<stop:
        if check():return
        time.sleep(.07)
    raise AssertionError("Clipboard or app state did not settle")


def read(env,kind="text/plain"):
    result=sp.run(["wl-paste","--no-newline","-t",kind],env=env,capture_output=True,timeout=5)
    return result.stdout if not result.returncode else None


def copy(env,value,kind="text/plain"):
    sp.run(["wl-copy","-t",kind],env=env,input=value,stdout=sp.DEVNULL,stderr=sp.DEVNULL,timeout=5,check=True)
    wait(lambda:read(env,kind)==value)


@contextmanager
def window(args,env,folder):
    child=sp.Popen(args,env=env,cwd=folder,start_new_session=True,stdin=sp.DEVNULL,stdout=sp.DEVNULL,stderr=sp.DEVNULL)
    try:
        wait(lambda:(folder/"wayland-0").is_socket() or child.poll() is not None)
        assert child.poll() is None
        yield dict(env,WAYLAND_DISPLAY="wayland-0")
        assert child.poll() is None
    finally:
        if child.poll() is None:
            child.terminate()
            try:child.wait(5)
            except sp.TimeoutExpired:child.kill();child.wait()
            assert child.returncode in (0,-15),child.returncode


def check(t,run):
    home=t/"home";home.mkdir(mode=0o700)
    outer=t/"host";outer.mkdir(mode=0o700)
    env=dict(PATH="/usr/bin",HOME=str(home),LANG="C.UTF-8",XDG_RUNTIME_DIR=str(outer),
             WLR_BACKENDS="headless",WLR_RENDERER="pixman",WLR_HEADLESS_OUTPUTS="1")
    host=run.enter_context(window(["/usr/bin/labwc","-C",str(native/"labwc-windows")],env,outer))
    os.environ.update(host)
    os.environ.pop("DBUS_SESSION_BUS_ADDRESS",None)
    hand=Hand()
    key=hand.do_key
    place=t/"clipboard";place.mkdir()
    # Production has the service and Pilot on separate Wayland connections in
    # different processes. PyWayland proxies must not cross the two runtimes.
    helper = sp.Popen([sys.executable,"-IB","-c","""
import sys
from pathlib import Path
sys.path.insert(0,sys.argv[1])
import naut
from host.desktop.clipboard_service import Controller
service=Controller()
service.open(Path(sys.argv[2]))
assert service.connected
for line in sys.stdin:
    marker=line.strip()
    service.loop.call_soon_threadsafe(service.desktop.put,{"text/plain":b"withheld", marker:b"1"})
service.finish()
""",str(native),str(place)],env=host,stdin=sp.PIPE)
    def finish():
        helper.stdin.close()
        assert helper.wait(6)==0
    run.callback(finish)
    wait(lambda:(place/"text").exists())
    def publish(text):
        with (place/"text").open("wb") as pipe:
            pipe.write(b"\ntext %d\n"%len(text)+text)
        wait(lambda:read(host)==text)
    def launch(name,argv,target=None,clipboard=True):
        folder=t/name;folder.mkdir(mode=0o700)
        args,env=app_sandbox.prepare(home,name,name,argv,"isolated",folder,str(outer/"wayland-0"),target,clipboard=clipboard)
        seat=run.enter_context(window(args,env,folder))
        time.sleep(3)
        return seat

    page=t/"sample.html"
    page.write_text('<!doctype html><meta charset=utf-8><textarea style="width:95%;height:300px;font-size:30px" autofocus></textarea>')
    data="Cross-app paste 19 · café".encode()
    publish(data)
    a=launch("Chromium",["/usr/bin/chromium"],page)
    assert read(a)==data
    hand.do_click(234,270,button="right")
    time.sleep(.25)
    hand.do_click(292,443)
    key("ctrl+a");key("ctrl+c")
    wait(lambda:any(k.startswith("chromium/") for k in sp.check_output(["wl-paste","--list-types"],env=a,text=True).splitlines()))
    assert read(a)==read(host)==data
    print("Native → Chromium context menu passed.")
    for value in ("Outward 71","Outward 72","Outward 73"):
        key("ctrl+a");hand.do_type(value)
        key("ctrl+a");key("ctrl+c")
        wait(lambda:read(host)==value.encode() and value.encode() in (place/"status").read_bytes())
    print("Chromium → Native repeated copies passed.")
    b=launch("Editor",["/usr/bin/gnome-text-editor","--standalone"])
    assert read(b)==b"Outward 73"
    key("ctrl+v");key("ctrl+a");key("ctrl+c")
    wait(lambda:b"Outward 73"==read(host))
    publish(b"new text")
    wait(lambda:read(b)==b"new text")
    assert read(a)!=b"new text"
    copy(a,b"inactive")
    assert read(host)==b"new text"
    key("ctrl+a");hand.do_type("active");key("ctrl+a");key("ctrl+c")
    wait(lambda:read(host)==b"active")
    hand.do_window("Chromium")
    wait(lambda:read(a)==b"active")
    key("ctrl+a");key("ctrl+v");key("ctrl+a");key("ctrl+c")
    assert read(host)==read(a)==b"active"
    print("GTK, keyboard paste, focus transfer and background isolation passed.")
    large=b"x"*220000
    publish(large)
    wait(lambda:read(a)==large)
    assert read(b)!=large
    for marker in ("x-kde-passwordManagerHint","text/uri-list","application/vnd.portal.filetransfer"):
        publish(b"prior")
        wait(lambda:read(a)==b"prior")
        helper.stdin.write(marker.encode()+b"\n")
        helper.stdin.flush()
        wait(lambda:read(host)==b"withheld")
        wait(lambda:read(a) is None)
        assert read(a,marker) is None
    for kind, data in (("text/html",b"<b>sample</b>"),("image/png",(native/"Pacific.png").read_bytes() if (native/"Pacific.png").exists() else (native.parent/"assets/Pacific.png").read_bytes())):
        copy(host,data,kind)
        wait(lambda:read(a,kind)==data)
        assert read(b,kind)!=data
    publish(b"restored")
    wait(lambda:read(a)==b"restored")
    print("Large text, HTML, PNG, mixed sensitive and file exclusions, recovery passed.")
    sender=launch("Sender",["/usr/bin/gnome-text-editor","--standalone"],clipboard=app_sandbox.Clipboard.OUT)
    assert read(sender) is None
    key("ctrl+v")
    hand.do_type("One way")
    key("ctrl+a");key("ctrl+c")
    wait(lambda:read(host)==b"One way")
    hand.do_window("Editor")
    wait(lambda:read(b)==b"One way")
    publish(b"another copy")
    hand.do_window("Sender")
    assert read(sender)!=b"another copy"
    print("A copy-only app sends text but cannot paste the desktop clipboard.")


if __name__=="__main__":
    with tempfile.TemporaryDirectory(prefix="paste-",dir="/tmp") as folder, ExitStack() as run:
        check(Path(folder),run)
