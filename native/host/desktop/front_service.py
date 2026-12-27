#!/usr/bin/python3 -I
"""Lets Native and the windows of other apps share the screen of a login session.

There, Native is one window among others for the window server around it. So that server keeps the Dock's place free for
large windows, and it takes ⌘Space while another app has the keyboard: it brings Native to the front, and this service
tells Native to open Spotlight. Leaving Spotlight without a choice brings the app back.

    front_service.py watch FOLDER      a helper of its own that knows the open windows; it needs Pacific Shell and is optional

It also tells Native which windows other apps have, whoever started them, for the Dock and the overview of all windows.
While that overview is open, there is a picture of each window, only in memory.

Screenshots come from here as well: Native can only read back what it drew itself. “shoot” makes a picture of the whole
screen in memory, with a list of what lies where, and “seen” removes it.

In a window on another desktop, that desktop arranges the windows, and nothing here does anything."""
from functools import partial
import hashlib
import os
from pathlib import Path
import re
import select
import signal
import stat
import subprocess
import sys
import threading
import time

HERE = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(HERE))
from host.core.safety import audit
from host.media.screen_recorder import Recorder
from host.core.text import printable

MOST = 200                  # the most room that a Dock may ask for
ANSWER = .4                 # seconds that the helper has for its answer
SOON = .5                   # seconds in which the window server's change of focus belongs to the key


# These belong to the desktop, whichever program is in front.
KEYS = (("C-W-Left","deskleft"),("C-W-Right","deskright"),("C-W-S-Left","carryleft"),("C-W-S-Right","carryright"),
        ("W-space", "spotlight"), ("W-Tab", "switcher"), ("W-S-q", "logout"), ("W-A-S-q", "leave"),
        *((mark+"W-S-"+n, word+n) for mark, word in (("", "shot"), ("C-", "clip")) for n in "345"), ("Print", "shot5"))
# A picture of the whole screen needs no choice, so the program in front keeps the keyboard.
QUIET = ("deskleft","deskright","carryleft","carryright","shot3", "clip3", "hide", "hideothers", "quit", "desktop")
# Native has these keys itself. The patched window server takes them only while another program is in front, and the
# function keys not from one in full screen. The ordinary one doesn't know them.
OTHERS = (("W-h", "hide"), ("W-A-h", "hideothers"), ("W-q", "quit"), ("F3", "overview"), ("F11", "desktop"))


def pipe(seat):
    return Path(seat)/"front-key"


def panes(seat):
    """Where the window server hears about the places of Native's windows. Only its patched copy has it, see session.py."""
    return Path(seat)/"panes"


PANES = re.compile(rb"panes( \d{1,9}){5}(\|\d{1,6}(,-?\d{1,6}){4},\d{1,4})*")


def binding(seat):
    """⌘Space and ⌘Tab for the window server. The shell opens the pipe for both directions, so it never waits for a reader."""
    return "".join(f'    <{kind} key="{key}">\n'
                   +('' if word in QUIET else '      <action name="ForEach"><query identifier="labwc" title="Pacific-Native"/>'
                     '<then><action name="Focus"/><action name="Raise"/></then></action>\n')+
                   f'''      <action name="Execute" command="/bin/sh -c 'echo {word} 1&lt;&gt;{pipe(seat)}'"/>\n'''
                   f'    </{kind}>\n' for kind, keys in (("keybind", KEYS), ("otherbind", OTHERS)) for key, word in keys)


THEME = rb"PacificNative(?:(?:(?:Neutral|Gray|Ocean|Lagoon|Sage|Honey|Rose|Iris)Acrylic|Classic|Graphite|Crystal|Solid|Minimal)(?:Monochrome|Color))?(?:Dark|Light)(?:Contrast)?"


class Controller:
    """Requests for the window server of this login session."""
    def __init__(self):
        seat = Path(os.environ.get("XDG_RUNTIME_DIR", "/nonexistent"))
        self.pipe, self.layers, self.rules = pipe(seat), panes(seat), seat/"labwc/rc.xml"
        self.place = self.helper = None
        self.count = 0
        self.recorder = Recorder()

    def open(self, place):
        self.place = place
        # Only session.py makes these settings, for a login session.
        if not self.rules.is_file():
            return
        try:
            os.mkfifo(self.pipe, mode=0o600)
        except FileExistsError:
            pass
        info = self.pipe.lstat()
        if not stat.S_ISFIFO(info.st_mode) or info.st_uid != os.getuid():
            audit("service_failed")
            return
        fd = os.open(self.pipe, os.O_RDWR|os.O_NOFOLLOW|os.O_CLOEXEC)
        self.watch()
        threading.Thread(target=self.listen, args=(fd,), daemon=True).start()

    def watch(self):
        try:
            from host.apps.app_service import interpreter
            self.helper = subprocess.Popen([interpreter(), "-I", "-B", str(HERE/"host/desktop/front_service.py"), "watch", str(self.place)], stdin=subprocess.PIPE,
                                           stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        except OSError:
            self.helper = None      # then no app comes back by itself

    def tell(self, word):
        try:
            self.helper.stdin.write(word+b"\n")
            self.helper.stdin.flush()
        except (AttributeError, OSError, ValueError):
            pass

    def behind(self):
        """Whether an app was in front of Native when the key was pressed."""
        try:
            self.tell(b"key")
            answer = self.helper.stdout
            return bool(select.select([answer], [], [], ANSWER)[0]) and os.read(answer.fileno(), 64).endswith(b"app\n")
        except (AttributeError, OSError, ValueError):
            return False

    def listen(self, fd):
        while True:
            said = os.read(fd, 4096)
            word = next((word for _, word in reversed(KEYS+OTHERS) if word.encode() in said), None)
            if word:
                self.count += 1
                app = "native" if word in QUIET else "app" if self.behind() else "native"
                try:
                    (self.place/"key").write_text(f"{word}\t{app}\t{self.count}\n")
                    os.replace(self.place/"key", self.place/"status")
                except OSError:
                    return              # the session has ended

    def arrange(self, places):
        try:
            fd = os.open(self.layers, os.O_WRONLY|os.O_NONBLOCK|os.O_NOFOLLOW|os.O_CLOEXEC)
        except OSError:
            return              # the ordinary window server, which doesn't know panes
        try:
            if stat.S_ISFIFO(os.fstat(fd).st_mode):
                os.write(fd, places[len(b"panes "):]+b"\n")
        except OSError:
            pass
        finally:
            os.close(fd)

    def close(self):
        """Also called after a request that makes no sense. The key must go on working."""

        self.recorder.stop()

    def timeout(self):
        return 0.5 if self.recorder.process else None

    def frame(self, name, color, delay):
        # The client selects one built-in name. Only the login server can reload its private rc.xml.
        pid = os.getenv("LABWC_PID", "")
        if os.getenv("PACIFIC_NATIVE_SEAT") != "1" or not re.fullmatch(r"[1-9][0-9]{0,6}", pid):
            return
        override = self.rules.with_name("themerc-override")
        palette = b""
        if color:
            if not re.fullmatch(THEME,name) or not re.fullmatch(rb"#[A-F0-9]{6}",color):
                return
            ink = b"#ffffff" if b"Dark" in name else b"#000000"
            border = ink if name.endswith(b"Contrast") else color
            palette = b"".join(b"window."+state+b"."+key+b".color: "+rgb+b"\n"
                               for state in (b"active", b"inactive")
                               for key, rgb in ((b"title.bg", color), (b"label.text", ink), (b"border", border)))
        recolor = (override.read_bytes() if override.exists() else b"") != palette
        before = self.rules.read_bytes()
        after, count = re.subn(rb"<name>"+THEME+rb"</name>", b"<name>"+name+b"</name>", before)
        after, timing = re.subn(rb"<doubleClickTime>\d+</doubleClickTime>",
                                  b"<doubleClickTime>"+delay+b"</doubleClickTime>", after)
        compact = b"Monochrome" in name or b"Color" in name
        after = re.sub(rb"<cornerRadius>\d+</cornerRadius>", b"<cornerRadius>"+(b"17" if compact else b"10")+b"</cornerRadius>",after)
        # Inter at 9pt maps to the compact kit's 12 logical pixels.
        after = re.sub(rb'(<font place="(?:In)?[Aa]ctiveWindow"><name>Inter</name><size>)\d+</size>',
                       lambda m: m[1]+(b"9" if compact else b"10")+b"</size>",after)
        # A client in full screen drops its server frame. Ctrl-Super-F remains the way back.
        zoom = b'<mousebind button="Left" action="Click"><action name="ToggleMaximize"/></mousebind>'
        full = zoom.replace(b"ToggleMaximize",b"ToggleFullscreen")+zoom.replace(b'"Left"',b'"A-Left"')
        after = after.replace(zoom,full) if compact else after.replace(full,zoom)
        if count != 1 or timing != 1 or (before == after and not recolor):
            return
        fd = os.pidfd_open(int(pid))
        try:
            if Path(f"/proc/{pid}/exe").resolve() not in (HERE/"windowserver/labwc", Path("/usr/bin/labwc")):
                return
            if recolor:
                if palette:
                    temp = override.with_suffix(".new")
                    temp.write_bytes(palette)
                    temp.replace(override)
                else:
                    override.unlink(missing_ok=True)
            temp = self.rules.with_suffix(".new")
            temp.write_bytes(after)
            temp.replace(self.rules)
            signal.pidfd_send_signal(fd, signal.SIGHUP)
        finally:
            os.close(fd)

    def handle(self, packet, stopped):
        if stopped():
            return None
        requests = packet.split(b";")
        def state(value):
            return f"record\t{value}\t{time.monotonic_ns()}\n"
        for word in requests:
            if word==b"record":
                if os.getenv("PACIFIC_NATIVE_SEAT")!="1" or not self.rules.is_file():
                    return state("window")
                return state(self.recorder.start())
            if word==b"stoprecord":
                return state(self.recorder.stop())
        if self.recorder.process and self.recorder.process.poll() is not None:
            return state(self.recorder.stop())
        if not self.rules.is_file():
            return None
        # Several may have come together. The last one counts.
        places = [r for r in requests if PANES.fullmatch(r)]
        if places:
            self.arrange(places[-1])
        frame = None
        for request in [r for r in requests if not r.startswith(b"panes")][:8]:
            if request == b"back":
                self.tell(b"back")
            elif match := re.fullmatch(rb"frame ("+THEME+rb")(?: (#[A-F0-9]{6}))? ([2-7][0-9]{2}|800)", request):
                frame = match.groups()
            elif match := re.fullmatch(rb"room ([LR]?)(\d{1,3})", request):
                self.tell(b"room%s%d" % (match[1], min(MOST, int(match[2]))))
            elif re.fullmatch(rb"(show|close|hide|zoom|full) \d{1,6}(,\d{1,6}){0,99}|overview|native|done|shoot|seen", request):
                self.tell(request.replace(b" ", b""))
        if frame:
            self.frame(*frame)
        return None


class Room:
    """An invisible strip at the Dock edge. The window server keeps its room free, as it does for every panel."""
    def __init__(self):
        import gi
        gi.require_version("Gtk", "3.0")
        gi.require_version("GtkLayerShell", "0.1")
        from gi.repository import Gtk, GtkLayerShell
        self.gtk, self.shell, self.strip = Gtk, GtkLayerShell, None

    def keep(self, height, side=b""):
        """A new strip for each height: the window server doesn't notice when an empty one changes."""
        import cairo
        old, self.strip = self.strip, None
        if height:
            self.strip = strip = self.gtk.Window()
            self.shell.init_for_window(strip)
            self.shell.set_namespace(strip, "pacific-native-dock")
            self.shell.set_layer(strip, self.shell.Layer.BACKGROUND)
            edges = self.shell.Edge
            opposite = {b"L": edges.RIGHT, b"R": edges.LEFT, b"": edges.TOP}[side]
            for edge in (edges.LEFT, edges.RIGHT, edges.BOTTOM, edges.TOP):
                self.shell.set_anchor(strip, edge, edge != opposite)
            self.shell.set_exclusive_zone(strip, height)
            strip.set_size_request(1, -1) if side else strip.set_size_request(-1, 1)
            strip.set_app_paintable(True)
            strip.set_visual(strip.get_screen().get_rgba_visual())
            strip.connect("realize", lambda w: w.input_shape_combine_region(cairo.Region()))    # clicks go through it
            strip.show()
        if old:
            old.destroy()


class Order:
    """Which app was in front when the key was pressed."""
    def __init__(self):
        self.front = self.other = self.previous = None
        self.left = 0

    def changed(self, window, native, now):
        if window is self.front or window is None:
            return
        if native and self.front is not None:
            self.other, self.left = self.front, now
        self.front = None if native else window

    def key(self, now):
        self.previous = self.front or (self.other if now-self.left < SOON else None)
        return self.previous

    def back(self):
        window, self.previous = self.previous, None
        return window


plain = partial(printable, most=200, squeeze=True)


class Outside:
    """The windows of all other apps, as a list for Native. The one used last stands at the end."""
    def __init__(self, windows, place):
        self.windows, self.place = windows, place
        self.numbers, self.used, self.names, self.shots = {}, [], {}, {}
        self.generic = set()
        self.count = self.round = 0
        self.last = None
        self.taking = self.wanted = self.shooting = False
        (place/"icons").mkdir(mode=0o700, exist_ok=True)
        (place/"shots").mkdir(mode=0o700, exist_ok=True)

    def ours(self, window):
        return window.app == "labwc" and window.title == "Pacific-Native"

    def others(self):
        found = [w for w in self.windows.windows if (w.app or w.title) and not self.ours(w)]
        self.used = [w for w in self.used if w in found]+[w for w in found if w not in self.used]
        front = self.windows.front
        if front in self.used:
            self.used.remove(front)
            self.used.append(front)
        for window in found:
            if window not in self.numbers:
                self.count += 1
                self.numbers[window] = self.count
        self.numbers = {w: n for w, n in self.numbers.items() if w in found}
        return self.used

    def name(self, window):
        """What Native calls the app, and the name of its picture. A window server around one app is named after that."""
        app = window.app
        if app == "labwc" and " · " in window.title:
            return hashlib.sha256(window.title.encode()).hexdigest()[:16], plain(window.title.split(" · ", 1)[1])
        if not app:         # some X11 programs say nothing but a title
            return hashlib.sha256(window.title.encode()).hexdigest()[:16], plain(window.title)
        if app not in self.names:
            key = hashlib.sha256(app.encode()).hexdigest()[:16]
            self.names[app] = key, self.launcher(app, key) or plain(app.rsplit(".", 1)[-1].capitalize()) or plain(window.title)
        return self.names[app]

    def launcher(self, app, key):
        """The name and the picture that the app has installed."""
        import gi
        gi.require_version("Gtk", "3.0")
        from gi.repository import Gio, GLib, Gtk
        from host.apps.shared_apps import originals
        info = None
        for entry in Gio.AppInfo.get_all():
            launcher = (entry.get_id() or "").removesuffix(".desktop").lower()
            if app.lower() in (launcher, launcher.rsplit(".", 1)[-1], (entry.get_startup_wm_class() or "").lower()):
                info = entry
                if launcher == app.lower():
                    break
        if app.lower().endswith(".exe"):
            return self.program(app.lower())
        original = originals(Gtk, Gio, GLib)
        icon = info.get_icon() if info else None
        if isinstance(icon,Gio.ThemedIcon) and icon.get_names()[0]=="application-x-executable":
            icon = None
        picture = original(icon) or original(Gio.ThemedIcon.new(app.lower()))
        if not picture:
            self.generic.add(key)
            picture = original(Gio.ThemedIcon.new("application-x-executable"))
        try:
            picture.savev(str(self.place/"icons"/f"window-{key}.png"), "png", [], [])
        except (GLib.Error, AttributeError):
            pass
        return plain(info.get_display_name()) if info else None

    def program(self, program):
        """Windows programs are only known by their file. The list of Windows apps has the name that Native shows."""
        from host.apps.windows_service import Shelf
        for app in Shelf(Path.home()).all():
            for name, path in app.programs:
                if path.lower().rpartition("\\")[2] == program:
                    return plain(name)
        return plain(program.removesuffix(".exe").capitalize())

    def tell(self):
        rows = []
        for window in self.others():
            key, name = self.name(window)
            shot, w, h = self.shots.get(window, ("", 0, 0))
            row = (self.numbers[window], key, name, plain(window.title), int(window.active), int(window.minimized), shot, w, h, int(window.fullscreen))
            if key in self.generic or not window.app or window.app=="labwc" or window.app.lower().endswith(".exe"):
                process = (window.app or "").rsplit("/",1)[-1]
                if process.lower().endswith(".exe"):
                    process = process[:-4]
                if not process or process=="labwc":
                    process = name
                else:
                    process = process.rsplit(".",1)[-1]
                row += (plain(process)[:64],)
            rows.append("\t".join(map(str,row)))
        text = "".join(row+"\n" for row in rows)
        if text != self.last:
            self.last = text
            (self.place/"next").write_text(text, encoding="utf-8")
            os.replace(self.place/"next", self.place/"windows")

    def find(self, number):
        return next((w for w, n in self.numbers.items() if n == number), None)

    def act(self, what, numbers):
        """The windows of one program together, from back to front."""
        for window in filter(None, map(self.find, numbers)):
            {"show": window.activate, "close": window.close, "hide": window.minimize, "zoom": window.zoom, "full": window.full}[what]()

    def native(self):
        window = next((w for w in self.windows.windows if self.ours(w)), None)
        if window:
            window.activate()

    # ---- pictures
    def pictures(self, later):
        """Takes one of each window. `later` runs something back in the main loop."""
        self.wanted = True
        if self.taking:
            return
        self.taking, self.round = True, self.round+1
        wanted = [(w, w.app, w.title, self.place/"shots"/f"{self.numbers[w]}-{self.round}.png") for w in self.others() if not w.minimized]

        def work():
            made = {}
            try:
                names = identifiers()
                jobs = []
                for window, app, title, path in wanted:
                    same = names.get((app, title), [])
                    if same:
                        jobs.append((window, path, subprocess.Popen(["/usr/bin/grim", "-T", same.pop(0), "-s", ".5", "-l", "1", str(path)],
                                                                    stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)))
                end = time.monotonic()+3
                for window, path, job in jobs:
                    try:
                        if job.wait(max(.05, end-time.monotonic())) == 0:
                            head = path.open("rb").read(24)
                            made[window] = path.name, int.from_bytes(head[16:20]), int.from_bytes(head[20:24])
                    except subprocess.TimeoutExpired:
                        job.kill()
                        job.wait()
            except (OSError, RuntimeError, ImportError):
                pass
            later(self.taken, made)
        threading.Thread(target=work, daemon=True).start()

    def taken(self, made):
        self.taking = False
        if self.wanted:
            self.shots = made
            self.tell()
        else:
            self.forget()       # the overview was closed in the meantime

    # ---- the whole screen
    def shoot(self, later):
        """Takes it as the window server shows it. Without the patched one there is no list of the windows, only the picture."""
        if self.shooting:
            return
        self.shooting, self.round = True, self.round+1
        path = self.place/"shots"/f"screen-{self.round}.ppm"

        def work():
            places = where(Path(os.environ["XDG_RUNTIME_DIR"]))
            area = re.match(r"native (-?\d+) (-?\d+) (\d+) (\d+)\n", places)
            try:
                subprocess.run(["/usr/bin/grim", "-t", "ppm", *(["-g", "{},{} {}x{}".format(*area.groups())] if area else []), str(path)], check=True, timeout=4,
                               stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                with path.open("rb") as file:
                    size = re.match(rb"P6\s(\d+)\s(\d+)\s255\s", file.read(64))
                made = path.name, int(size[1]), int(size[2])
            except (OSError, TypeError, subprocess.SubprocessError):
                made = "", 0, 0
            later(self.shot, made, places)
        threading.Thread(target=work, daemon=True).start()

    def shot(self, made, places):
        self.shooting = False
        self.seen(but=made[0])
        rows, left = ["\t".join(map(str, (self.round, *made)))], self.others()[:]
        for line in places.splitlines():
            kind, *fields = line.split("\t")
            words = kind.split(" ")
            if words[0] in ("native", "pane"):
                rows.append("\t".join(words))
            elif words[0] == "window" and len(fields) == 2:
                window = next((w for w in left if (plain(w.app), plain(w.title)) == (plain(fields[0]), plain(fields[1]))), None)
                if window:
                    left.remove(window)
                    rows.append("\t".join(("window", str(self.numbers[window]), *words[1:])))
        (self.place/"next").write_text("".join(row+"\n" for row in rows))
        os.replace(self.place/"next", self.place/"screen")

    def seen(self, but=""):
        for file in (self.place/"shots").glob("screen-*.ppm"):
            if file.name != but:
                file.unlink(missing_ok=True)

    def forget(self):
        self.shots, self.wanted = {}, False
        if not self.taking:
            for file in (self.place/"shots").glob("*.png"):
                file.unlink(missing_ok=True)
        self.tell()


def identifiers():
    """The window server's own names of the windows, which a picture is asked for by."""
    from pywayland.client import Display
    from host.desktop.toplevel_list import ExtForeignToplevelListV1
    display, handles, found = Display(), [], {}
    display.connect()
    registry = display.get_registry()
    lists = []

    def added(_, handle):
        told = {}
        handles.append((handle, told))
        handle.dispatcher["identifier"] = lambda _, text: told.update(id=text)
        handle.dispatcher["app_id"] = lambda _, text: told.update(app=text)
        handle.dispatcher["title"] = lambda _, text: told.update(title=text)

    def offered(reg, number, interface, version):
        if interface == "ext_foreign_toplevel_list_v1":
            lists.append(reg.bind(number, ExtForeignToplevelListV1, 1))
            lists[0].dispatcher["toplevel"] = added
    registry.dispatcher["global"] = offered
    for _ in range(3):
        display.roundtrip()
    for _, told in handles:
        if "id" in told:
            found.setdefault((told.get("app", ""), told.get("title", "")), []).append(told["id"])
    for handle, _ in handles:
        handle.destroy()
    for one in lists:
        one.destroy()
    display.roundtrip()
    registry._destroy()
    display.disconnect()
    return found


def where(seat):
    """The window server's list of what lies where, or nothing from one that has none. See windowserver/panes.patch."""
    answer = Path(f"{panes(seat)}-list")
    try:
        answer.unlink(missing_ok=True)
        fd = os.open(panes(seat), os.O_WRONLY|os.O_NONBLOCK|os.O_NOFOLLOW|os.O_CLOEXEC)
        try:
            os.write(fd, b"list\n")
        finally:
            os.close(fd)
        for _ in range(60):
            if answer.exists():
                return answer.read_text(errors="replace")
            time.sleep(.005)
    except OSError:
        pass
    return ""


def watch(place):
    from gi.repository import GLib
    from host.desktop.toplevels import Windows
    windows, order, loop = Windows(), Order(), GLib.MainLoop()
    try:
        room = Room()
    except (ImportError, ValueError, RuntimeError, AttributeError):
        room = None         # large windows then cover the Dock
    outside = Outside(windows, Path(place))

    def later(do, *what):
        GLib.idle_add(lambda: do(*what) and False)

    def changed():
        window = windows.front
        order.changed(window, window is not None and window.app == "labwc" and window.title == "Pacific-Native", time.monotonic())
        try:
            outside.tell()
        except OSError:
            loop.quit()

    def asked(fd, _):
        words = os.read(fd, 4096)
        if not words:
            loop.quit()
            return False
        for word in words.split():
            if word == b"key":
                os.write(1, b"app\n" if order.key(time.monotonic()) else b"native\n")
            elif word == b"back":
                window = order.back()
                if window in windows.windows:
                    window.activate()
            elif word == b"overview":
                order.key(time.monotonic())
                outside.pictures(later)
                outside.native()
            elif word == b"native":
                outside.native()
            elif word == b"done":
                outside.forget()
            elif word == b"shoot":
                outside.shoot(later)
            elif word == b"seen":
                outside.seen()
            elif match := re.fullmatch(rb"(show|close|hide|zoom|full)([\d,]+)", word):
                outside.act(match[1].decode(), map(int, match[2].split(b",")))
            elif room and (match := re.fullmatch(rb"room([LR]?)(\d{1,3})", word)):
                room.keep(int(match[2]), match[1])
        return True
    windows.listeners.append(changed)
    changed()
    GLib.io_add_watch(0, GLib.PRIORITY_LOW, GLib.IOCondition.IN|GLib.IOCondition.HUP, asked)
    GLib.io_add_watch(windows.display.get_fd(), GLib.PRIORITY_LOW, GLib.IOCondition.HUP, lambda *_: loop.quit())
    loop.run()
    os._exit(0)             # the connection to the window server may not be taken down in any order


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] != "watch":
        sys.exit(2)
    watch(sys.argv[2])
