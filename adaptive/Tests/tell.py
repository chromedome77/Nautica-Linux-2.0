#!/usr/bin/python3 -I
"""Tests the notifications and their buttons on a message bus of their own, with programs of this test (about 10 s)."""
import os
from pathlib import Path
import signal
import subprocess
import sys
import time

TELL = Path(__file__).resolve().parent.parent/"build/pacific-adaptive-tell"
XML = """<node><interface name="org.freedesktop.Notifications"><method name="Notify"><arg type="s" direction="in"/><arg type="u" direction="in"/><arg type="s" direction="in"/><arg type="s" direction="in"/>
<arg type="s" direction="in"/><arg type="as" direction="in"/><arg type="a{sv}" direction="in"/><arg type="i" direction="in"/><arg type="u" direction="out"/></method><method name="CloseNotification"><arg type="u" direction="in"/></method></interface></node>"""
if "DBUS_TEST" not in os.environ:
    os.environ["DBUS_TEST"] = "1"
    os.execv("/usr/bin/dbus-run-session", ["dbus-run-session","--",sys.executable,"-I",__file__])
from gi.repository import Gio, GLib # noqa: E402

bus = Gio.bus_get_sync(Gio.BusType.SESSION)
notes, gone, good = [], [], True


def call(_b, _s, path, interface, method, arguments, answer):
    if method == "Notify":
        v = arguments.unpack()
        notes.append(dict(title=v[3], body=v[4], buttons=v[5], urgent=v[6].get("urgency") == 2))
        answer.return_value(GLib.Variant("(u)", (len(notes),)))
    else:
        gone.append(arguments.unpack()[0])
        answer.return_value(None)


bus.register_object("/org/freedesktop/Notifications", Gio.DBusNodeInfo.new_for_xml(XML).interfaces[0], call, None, None)
Gio.bus_own_name_on_connection(bus, "org.freedesktop.Notifications", 0, None, None)


def until(what, seconds=4):
    end = time.time()+seconds
    while time.time() < end and not what():
        GLib.MainContext.default().iteration(False)
        time.sleep(0.005)
    return bool(what())


def check(what, yes):
    global good
    good &= bool(yes)
    print("ok  " if yes else "BAD ", what, flush=True)


def stat(pid):
    try:
        return Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()
    except OSError:
        return ["gone"]+["0"]*20


def tell(kind, name, pid=0, began=0, size=9.1e9, more=6e9, *rest):
    n = len(notes)
    p = subprocess.Popen([TELL,kind,name,str(pid),str(began),str(size),str(more),*rest], env={k:v for k, v in os.environ.items() if k != "XDG_RUNTIME_DIR"})
    until(lambda:len(notes) > n)
    return p


def press(key):
    bus.emit_signal(None, "/org/freedesktop/Notifications", "org.freedesktop.Notifications", "ActionInvoked", GLib.Variant("(us)", (len(notes),key)))


def program():
    p = subprocess.Popen(["/usr/bin/sleep","60"], process_group=0)
    q = subprocess.Popen(["/usr/bin/sleep","60"], process_group=p.pid)
    time.sleep(0.05)
    for x in (p, q):
        x.send_signal(signal.SIGSTOP)
    until(lambda:stat(p.pid)[0] == "T" and stat(q.pid)[0] == "T")
    return p, q, stat(p.pid)[19]


p, q, began = program()
t = tell("paused","Blender",p.pid,began)
check("a paused program is named, with both buttons, and stays on the screen", notes[-1]["title"] == "Blender is paused" and notes[-1]["buttons"] == ["go","Continue","end","End Program"] and notes[-1]["urgent"])
press("go")
check("Continue lets all of its processes go on", until(lambda:stat(p.pid)[0] == "S" and stat(q.pid)[0] == "S") and until(lambda:t.poll() is not None))
p.kill(); q.kill(); p.wait(); q.wait()

p, q, began = program()
t = tell("paused","Blender",p.pid,began)
press("end")
check("End Program ends them", until(lambda:p.poll() is not None and q.poll() is not None) and until(lambda:t.poll() is not None))

p, q, began = program()
t = tell("paused","Blender",p.pid,int(began)+5)
check("another program with the same number is never touched", until(lambda:t.poll() is not None) and stat(p.pid)[0] == "T")
t = tell("paused","Blender",p.pid,began)
n = len(notes)
p.send_signal(signal.SIGCONT); q.send_signal(signal.SIGCONT)
check("the question goes away when the program runs again", until(lambda:gone and gone[-1] == n) and until(lambda:t.poll() is not None))
p.kill(); q.kill(); p.wait(); q.wait()

t = tell("leak","labwc",os.getpid(),stat(os.getpid())[19],391e6,65e6,"labwc-1")
check("a leak names the program, and offers Codex", notes[-1]["title"] == "Memory leak: labwc" and notes[-1]["body"].startswith("The window manager has") and "391 MB" in notes[-1]["body"] and "65 MB" in notes[-1]["body"] and "Logging out" in notes[-1]["body"] and notes[-1]["buttons"] == ["ask","Ask Codex"])
t.kill(); t.wait()
for kind, words in (("ended","was ended"),("low","Memory is getting low"),("files","Temporary files")):
    t = tell(kind,"Blender")
    check(f"{kind}: it tells and does not wait", words in notes[-1]["title"] and until(lambda:t.poll() == 0))
raise SystemExit(not good)
