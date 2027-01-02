"""Apps in walls with a window on the desktop itself. Needs the patched window server, wayland-info and python-pywayland, and shows nothing.
python3 -IB native/tests/sealed_windows.py /path/to/labwc
"""
from contextlib import ExitStack
import json
import os
from pathlib import Path
import select
import socket
import subprocess as sp
import sys
import tempfile
import time

HERE = Path(__file__).resolve().parent
FILE, PASSWORD, TEXT, HTML, OWN = "text/uri-list", "x-kde-passwordManagerHint", "text/plain", "text/html", "application/x-own"


def client(name):
    """One window. Reads a request per line and answers with one line of JSON."""
    from pywayland.client import Display
    from pywayland.protocol.wayland import WlCompositor, WlDataDeviceManager, WlSeat, WlShm
    from pywayland.protocol.xdg_shell import XdgWmBase
    d = Display()
    d.connect()
    seen, here = [], {}
    kinds = {k.name: k for k in (WlCompositor, WlDataDeviceManager, WlSeat, WlShm, XdgWmBase)}
    registry = d.get_registry()

    def found(reg, number, interface, version):
        seen.append(interface)
        if interface in kinds:
            here[interface] = reg.bind(number, kinds[interface], min(version, 3))
    registry.dispatcher["global"] = found
    d.roundtrip()
    here["xdg_wm_base"].dispatcher["ping"] = lambda base, serial: base.pong(serial)
    state = dict(serial=0, front=False, offer=None, ended=0, below=False, button=0, dragged=None)
    types, sources = {}, []

    def enter(_, serial, *rest):
        state.update(serial=serial, front=True)
    keyboard = here["wl_seat"].get_keyboard()
    keyboard.dispatcher["enter"] = enter
    keyboard.dispatcher["leave"] = lambda *a: state.update(front=False)
    keyboard.dispatcher["keymap"] = lambda k, form, fd, size: os.close(fd)

    pointer = here["wl_seat"].get_pointer()
    pointer.dispatcher["enter"] = lambda *a: state.update(below=True)
    pointer.dispatcher["leave"] = lambda *a: state.update(below=False)
    pointer.dispatcher["button"] = lambda _, serial, *rest: state.update(button=serial)

    def device():
        def offered(_, offer):
            types[offer] = []
            offer.dispatcher["offer"] = lambda o, kind: types[o].append(kind)
        made = here["wl_data_device_manager"].get_data_device(here["wl_seat"])
        made.dispatcher["data_offer"] = offered
        made.dispatcher["enter"] = lambda _, serial, surface, x, y, offer: state.update(dragged=types.get(offer))
        made.dispatcher["leave"] = lambda _: state.update(dragged=None)
        made.dispatcher["selection"] = lambda _, offer: state.update(offer=offer)
        return made
    devices = [device()]
    surface = here["wl_compositor"].create_surface()
    shell = here["xdg_wm_base"].get_xdg_surface(surface)
    shell.dispatcher["configure"] = lambda s, serial: s.ack_configure(serial)
    top = shell.get_toplevel()
    top.set_app_id(name)
    top.set_title("Pacific-Native")
    surface.commit()
    d.roundtrip()
    with os.fdopen(os.memfd_create("picture"), "wb") as f:
        f.truncate(200*200*4)
        picture = here["wl_shm"].create_pool(f.fileno(), 200*200*4).create_buffer(0, 200, 200, 800, 1)
    surface.attach(picture, 0, 0)
    surface.commit()
    d.roundtrip()

    def copy(kinds, serial=None, drag=False):
        source = here["wl_data_device_manager"].create_data_source()

        def send(_, kind, fd):
            with os.fdopen(fd, "wb") as f:
                f.write(name.encode())
        source.dispatcher["send"] = send
        source.dispatcher["cancelled"] = lambda _: state.update(ended=state["ended"]+1)
        for kind in kinds:
            source.offer(kind)
        if drag:
            devices[0].start_drag(source, surface, None, state["button"])
        else:
            devices[0].set_selection(source, state["serial"] if serial is None else serial)
        sources.append(source)

    def paste(kind):
        out, into = os.pipe()
        state["offer"].receive(kind, into)
        os.close(into)
        d.flush()
        until = time.monotonic()+2
        while not select.select([out], [], [], .05)[0] and time.monotonic() < until:
            d.roundtrip()       # it may be this app's own copy
        with os.fdopen(out, "rb") as f:
            return f.read().decode()
    print(json.dumps(seen), flush=True)
    while True:
        d.flush()
        ready, _, _ = select.select([0, d.get_fd()], [], [])
        if 0 not in ready:
            d.dispatch(block=True)
            continue
        line = sys.stdin.readline()
        if not line:
            return
        d.roundtrip()
        what, *rest = json.loads(line)
        answer = None
        if what == "copy":
            copy(*rest)
        elif what == "add":
            sources[-1].offer(*rest)
        elif what == "device":
            devices.append(device())
        elif what == "name":
            top.set_app_id(*rest)
        elif what == "paste":
            answer = paste(*rest)
        d.roundtrip()
        d.roundtrip()
        if what == "state":
            answer = dict(state, offer=types[state["offer"]] if state["offer"] else None)
        print(json.dumps(answer), flush=True)


class App:
    def __init__(self, stack, env, name):
        self.child = sp.Popen([sys.executable, "-IB", __file__, "client", name], env=env, stdin=sp.PIPE, stdout=sp.PIPE, text=True)
        stack.callback(self.child.wait, 5)
        stack.callback(self.child.stdin.close)
        self.globals = json.loads(self.child.stdout.readline())

    def __call__(self, *request):
        self.child.stdin.write(json.dumps(request)+"\n")
        self.child.stdin.flush()
        return json.loads(self.child.stdout.readline())

    @property
    def offer(self):
        return self("state")["offer"]


def connection(stack, run, name, engine, app, instance):
    """The same connection that host/apps/spaces.napp makes."""
    from pywayland.client import Display
    from pywayland.protocol.security_context_v1 import WpSecurityContextManagerV1
    d = Display(str(run/"wayland-0"))
    d.connect()
    found = {}
    registry = d.get_registry()
    registry.dispatcher["global"] = lambda r, number, kind, version: found.update({kind: number})
    d.roundtrip()
    listener = stack.enter_context(socket.socket(socket.AF_UNIX))
    listener.bind(str(run/name))
    listener.listen(8)
    theirs, keep = os.pipe()
    stack.callback(os.close, keep)
    context = registry.bind(found[WpSecurityContextManagerV1.name], WpSecurityContextManagerV1, 1).create_listener(listener.fileno(), theirs)
    context.set_sandbox_engine(engine)
    context.set_app_id(app)
    context.set_instance_id(instance)
    context.commit()
    d.roundtrip()
    os.close(theirs)
    d.disconnect()


def check(stack, run, labwc):
    sys.path[:0] = [str(HERE.parent), str(HERE)]
    import naut  # noqa: F401  the endings of the modules
    from host.desktop.toplevels import Windows
    import private_input
    env = dict(PATH="/usr/bin", HOME=str(run), LANG="C.UTF-8", XDG_RUNTIME_DIR=str(run))
    (run/"rc.xml").write_text("<labwc_config><placement><policy>automatic</policy></placement><theme><keepBorder>yes</keepBorder></theme></labwc_config>")
    told = run/"told"
    server = sp.Popen([labwc, "-C", str(run), "-s", f'/bin/sh -c "echo $PACIFIC_SEALED $WAYLAND_DISPLAY > {told}"'],
                      env=dict(env, WLR_BACKENDS="headless", WLR_RENDERER="pixman", WLR_LIBINPUT_NO_DEVICES="1", WAYLAND_DEBUG=""), stdout=sp.DEVNULL, stderr=sp.DEVNULL)

    def end():
        assert server.poll() is None, "the window server has ended: "+str(server.returncode)
        server.terminate()
        assert server.wait(5) == 0
    stack.callback(end)
    until = time.monotonic()+5
    while not (run/"wayland-0").is_socket() and time.monotonic() < until:
        time.sleep(.02)
    os.environ["XDG_RUNTIME_DIR"] = str(run)
    send, _ = private_input.connect(stack, str(run), server)
    windows = Windows()

    def rows():
        windows.display.roundtrip()
        windows.display.roundtrip()
        return windows.windows

    def front(app):
        next(w for w in rows() if w.app == app).activate()
        rows()
        time.sleep(.05)
    connection(stack, run, "open", "local.pacific.Sealed", "browser", "clipboard-1")
    connection(stack, run, "shut", "local.pacific.Sealed", "private", "2")
    connection(stack, run, "space", "local.pacific.Native", "local.pacific.space.chat", "3")
    editor = App(stack, env, "editor")
    manager = App(stack, env, "manager")
    browser, private, chat = (App(stack, dict(env, WAYLAND_DISPLAY=name), "labwc") for name in ("open", "shut", "space"))

    assert told.read_text().split() == ["wayland-0"]*2
    print("The server says that it has sealed windows")

    assert sorted(w.app for w in rows()) == ["browser", "editor", "manager", "private", "sandboxed"]
    for app in (browser, private, chat):
        app("name", "local.pacific.Native.Settings")
    assert sorted(w.app for w in rows()) == ["browser", "editor", "manager", "private", "sandboxed"]
    editor("name", "labwc")
    assert "labwc" in [w.app for w in rows()], "the desktop itself keeps its name"
    editor("name", "editor")
    print("No app in walls is taken for the desktop or for another app")

    for app in (browser, private, chat):
        for part in ("screencopy", "image_copy", "foreign_toplevel", "virtual_", "data_control", "layer_shell", "input_method", "security_context",
                     "session_lock", "shortcuts_inhibit", "export_dmabuf", "output_management", "gamma"):
            assert not [g for g in app.globals if part in g], (part, app.globals)
    assert [g for g in editor.globals if "screencopy" in g]
    assert [app for app in (browser, private, chat, editor) if [g for g in app.globals if "primary_selection" in g]] == [chat, editor]
    print("No pictures of the screen, no other windows, no typing for others, no selected text")

    front("editor")
    editor("copy", [TEXT])
    assert manager.offer is None
    front("manager")
    assert manager.offer == [TEXT] and manager("paste", TEXT) == "editor"
    assert browser.offer is None
    front("browser")
    assert browser.offer == [TEXT] and browser("paste", TEXT) == "editor"
    front("private")
    assert private.offer is None
    private("device")
    assert private.offer is None
    front("manager")
    assert manager.offer == [TEXT], "it comes back for the others"
    print("Text goes to a sealed app in front, and to none whose clipboard is off")

    every = [OWN, TEXT, HTML, "application/rtf", "image/png"]
    editor("copy", every)
    assert manager.offer == every
    for _ in range(2):
        front("browser")
        assert browser.offer == [TEXT, HTML, "image/png"]
        browser("device")
        assert browser.offer == [TEXT, HTML, "image/png"]
        assert browser("paste", HTML) == "editor" and not browser("paste", OWN), "nor by its name"
        front("private")
        assert private.offer is None
        front("manager")
        assert manager.offer == every and manager("paste", OWN) == "editor"
    editor("copy", [OWN])
    front("browser")
    assert browser.offer is None
    front("editor")
    assert editor.offer == [OWN]
    print("Another app's own kinds of data stay with it")

    for kinds in ([TEXT, PASSWORD], [TEXT, FILE], ["x-special/gnome-copied-files", TEXT], ["application/vnd.portal.filetransfer"]):
        front("manager")
        manager("copy", kinds)
        front("browser")
        assert browser.offer is None, kinds
        browser("device")
        assert browser.offer is None, kinds
        front("private")
        assert private.offer is None, kinds
        front("editor")
        assert editor.offer == kinds
    print("Passwords and files stay with the other apps")

    front("manager")
    manager("copy", [TEXT])
    front("browser")
    assert browser.offer == [TEXT]
    last = manager("state")["serial"]
    manager("copy", [TEXT, PASSWORD], last)
    assert browser.offer is None, "copied by another app while the browser is in front"
    front("editor")
    assert editor.offer == [TEXT, PASSWORD]
    front("browser")
    manager("copy", [TEXT], last)
    assert browser.offer == [TEXT]
    manager("copy", [OWN, TEXT], last)
    assert browser.offer == [TEXT] and browser("state")["front"] and browser("paste", TEXT) == "manager"
    manager("copy", [OWN], last)
    assert browser.offer is None
    manager("copy", [TEXT, HTML], last)
    assert browser.offer == [TEXT, HTML]

    browser("copy", [TEXT, FILE, HTML, OWN])
    assert browser.offer == [TEXT, HTML]
    browser("add", FILE)
    browser("add", OWN)
    front("editor")
    assert editor.offer == [TEXT, HTML] and editor("paste", TEXT) == "labwc"
    front("browser")
    browser("copy", [TEXT, PASSWORD])
    assert browser.offer == [TEXT, PASSWORD], "its own"
    front("private")
    assert private.offer is None
    front("browser")
    assert browser.offer == [TEXT, PASSWORD] and browser("paste", TEXT) == "labwc"
    front("editor")
    assert editor.offer == [TEXT, PASSWORD]
    print("What a sealed app copies reaches the others without files")

    editor("copy", [TEXT])
    front("browser")            # so that its copy would be the newer one
    front("manager")
    before = browser("state")["ended"]
    browser("copy", [HTML])
    assert manager.offer == [TEXT] and browser("state")["ended"] == before+1
    front("private")
    private("copy", [HTML])
    assert private("state")["ended"] == 1
    front("manager")
    assert manager.offer == [TEXT]
    print("It copies only while it is in front, and not at all with the clipboard off")

    now = lambda: int(time.monotonic()*1000) & 0xffffffff

    def point(x, y):
        send(4, 1, now(), x, y, 1280, 720)
        send(4, 4)
        time.sleep(.02)

    def press(down):
        send(4, 2, now(), 0x110, down)
        send(4, 4)
        time.sleep(.05)
    apps, places = dict(editor=editor, manager=manager, browser=browser, private=private), {}      # they lie side by side
    for name, app in apps.items():
        front(name)
        for x, y in ((x, y) for y in range(40, 720, 80) for x in range(40, 1280, 80)):
            point(x, y)
            if app("state")["below"]:
                places[name] = x, y
                break
    for start, kinds, seen in (("editor", [TEXT, FILE], dict(manager=[TEXT, FILE], browser=None, private=None)),
                               ("browser", [TEXT, FILE, OWN], dict(browser=[TEXT, OWN], editor=[TEXT, OWN], private=None))):
        for name in seen:
            front(start)
            point(*places[start])
            press(1)
            apps[start]("copy", kinds, None, True)
            point(*places[name])
            assert apps[name]("state")["dragged"] == seen[name], (start, name, apps[name]("state"))
            press(0)
    print("Nothing is dragged into a sealed app, and no files out of it")

    brief = App(stack, env, "brief")
    front("brief")
    brief("copy", [TEXT, OWN])
    front("browser")
    assert browser.offer == [TEXT]
    brief.child.stdin.close()
    brief.child.wait(5)
    assert browser.offer is None
    front("manager")
    assert manager.offer is None
    manager("copy", [TEXT, PASSWORD])
    front("browser")
    manager.child.stdin.close()
    manager.child.wait(5)
    assert browser.offer is None
    front("editor")
    assert editor.offer is None
    editor("copy", [TEXT])
    front("browser")
    browser("copy", [TEXT])
    browser.child.kill()
    browser.child.wait(5)
    front("editor")
    assert editor.offer is None
    editor("copy", [TEXT])
    assert editor.offer == [TEXT]
    front("private")
    print("Apps can end at any moment")

    connection(stack,run,"out","local.pacific.Sealed","sender","copy-out-4")
    sender=App(stack,dict(env,WAYLAND_DISPLAY="out"),"sender")
    front("sender")
    sender("device")
    assert sender.offer is None
    for kind in (PASSWORD,FILE):
        sender("copy",[TEXT,kind])
        front("editor")
        assert editor("paste",TEXT)=="editor"
        front("sender")
    sender("copy",[TEXT,HTML,OWN])
    front("editor")
    assert editor.offer==[TEXT,HTML] and editor("paste",TEXT)=="sender"
    editor("copy",[TEXT])
    front("sender")
    assert sender.offer is None
    front("editor")
    sender("copy",[TEXT])
    assert editor("paste",TEXT)=="editor"
    print("Copy out sends focused text without granting read access or exporting marked copies.")


if __name__ == "__main__":
    if sys.argv[1:2] == ["client"]:
        client(sys.argv[2])
    else:
        with tempfile.TemporaryDirectory(prefix="sealed-", dir="/tmp") as folder, ExitStack() as opened:
            check(opened, Path(folder), str(Path(sys.argv[1]).resolve()))
