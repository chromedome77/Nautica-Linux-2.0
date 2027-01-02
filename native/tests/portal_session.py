"""python3 -IB native/tests/portal_session.py extracted-package-root Desktop

Exercise Native's real portal on a displayless session bus and a separate private Wayland seat.
"""
from contextlib import ExitStack
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

import cairo

sys.path[:0] = [str(Path(sys.argv[1]).resolve()/"usr/lib/pacific-native"),sys.argv[2]]
import naut
from host.core.isolation import display, stop
from host.files import filepanel_service as panel, variants_service
from pacificpilot.sandbox import Hands


def until(test, timeout=8):
    limit = time.monotonic()+timeout
    while not test():
        assert time.monotonic()<limit, "Timed out waiting for a private service or window"
        time.sleep(.1)


with ExitStack() as stack:
    home = Path(stack.enter_context(tempfile.TemporaryDirectory()))
    seat = home/"seat"
    seat.mkdir(mode=0o700)
    address = "unix:path="+str(home/"bus")
    common = dict(PATH="/usr/bin",HOME=str(home),XDG_RUNTIME_DIR=str(home),LANG="C.UTF-8",XDG_SESSION_TYPE="wayland",
                  XDG_CURRENT_DESKTOP="PacificNative",DBUS_SESSION_BUS_ADDRESS=address,DBUS_SYSTEM_BUS_ADDRESS="unix:path="+str(home/"none"),
                  GSETTINGS_BACKEND="memory",GIO_USE_VFS="local",NO_AT_BRIDGE="1",XDG_DATA_DIRS="/usr/share")

    def start(*cmd, env):
        process = subprocess.Popen(cmd,env=env,cwd=home,stdin=subprocess.DEVNULL)
        stack.callback(stop,process)
        return process

    def call(bus, path, method, arg):
        return subprocess.check_output(["gdbus","call","--session","--dest",bus,"--object-path",path,
                                        "--method",method,arg],env=common,text=True,timeout=6)

    def owned(name):
        return "true" in call("org.freedesktop.DBus","/org/freedesktop/DBus","org.freedesktop.DBus.NameHasOwner",name)

    start("dbus-daemon","--session","--address="+address,"--nofork",env=dict(common,GVFS_DISABLE_FUSE="1"))
    until(lambda:(home/"bus").is_socket())
    env = dict(common,XDG_RUNTIME_DIR=str(seat),DBUS_SESSION_BUS_ADDRESS="unix:path="+str(seat/"none"),
               WLR_BACKENDS="headless",WLR_HEADLESS_OUTPUTS="1",WLR_RENDERER="pixman",WLR_XWAYLAND="/usr/bin/false",
               PACIFIC_PILOT_CACHE=os.getenv("PACIFIC_PILOT_CACHE",str(home/"cache")),PACIFIC_TEST="1")
    start("labwc","-C",str(seat),env=env)
    until(lambda:(seat/"wayland-0").is_socket())
    env["WAYLAND_DISPLAY"] = "wayland-0"
    os.environ.update(env)
    desk = Hands(env,sys.stderr)
    stack.callback(desk.close)
    sharing = variants_service.Controller(home,False)
    docs = sharing.own.root/"Documents"
    docs.mkdir(exist_ok=True,parents=True)
    pdf = docs/"trial.pdf"
    with cairo.PDFSurface(str(pdf),200,200) as surface:
        context = cairo.Context(surface)
        context.move_to(20,20)
        context.show_text("Test")
        context.show_page()

    gtk = "org.freedesktop.impl.portal.desktop.gtk"
    desktop = "org.freedesktop.portal.Desktop"
    def settings():
        assert owned(gtk)
        assert "org.gnome.desktop.interface" in call(desktop,panel.PATH,"org.freedesktop.portal.Settings.ReadAll",
                                                     "['org.gnome.desktop.interface']")

    def windows():
        return [w["title"] for w in desk("windows")["windows"]]

    assert not owned(gtk) and not owned(desktop)
    with panel.backend(sharing,str(home)):
        settings()
        app = start("evince",str(pdf),env=dict(env,DBUS_SESSION_BUS_ADDRESS=address,GTK_USE_PORTAL="1",GDK_BACKEND="wayland"))
        until(lambda:"trial.pdf" in windows(),15)
        desk("wait",seconds=2)
        desk("key",keys="ctrl+o")
        until(lambda:"Finder" in windows())
        desk("key",keys="Escape")
        until(lambda:windows()==["trial.pdf"])
        stop(app)
    until(lambda:not owned(gtk) and not owned(desktop))
    print("Settings, Finder Open and Cancel, and portal cleanup passed.")
    existing = start("/usr/lib/xdg-desktop-portal-gtk",env=dict(common,WAYLAND_DISPLAY=display(),GDK_BACKEND="wayland"))
    until(lambda:owned(gtk))
    with panel.backend(sharing,str(home)):
        settings()
    assert existing.poll() is None and owned(gtk) and not owned(desktop)
    print("Existing GTK portal preserved.")
