#!/usr/bin/python3 -I
"""Lets Native and the windows of other apps share the screen of a login session.

There, Native is one window among others for the window server around it. So that server keeps the Dock's place free for
large windows, and it takes ⌘Space while another app has the keyboard: it brings Native to the front, and this service
tells Native to open Spotlight. Leaving Spotlight without a choice brings the app back.

    front_service.py watch      a helper of its own that knows the open windows; it needs Pacific Shell and is optional

In a window on another desktop, that desktop arranges the windows, and nothing here does anything."""
import os
from pathlib import Path
import re
import select
import stat
import subprocess
import sys
import threading
import time

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from safety import audit

SHELL = "/usr/lib/pacific-shell"
MOST = 200                  # the most room that a Dock may ask for
ANSWER = .4                 # seconds that the helper has for its answer
SOON = .5                   # seconds in which the window server's change of focus belongs to the key


def pipe(seat):
    return Path(seat)/"front-key"


def binding(seat):
    """⌘Space for the window server. The shell opens the pipe for both directions, so it never waits for a reader."""
    return ('    <keybind key="W-space">\n'
            '      <action name="ForEach"><query identifier="labwc" title="Pacific-Native"/>'
            '<then><action name="Focus"/><action name="Raise"/></then></action>\n'
            f'''      <action name="Execute" command="/bin/sh -c 'echo spotlight 1&lt;&gt;{pipe(seat)}'"/>\n'''
            '    </keybind>\n')


class Controller:
    """Native may ask for two things: room for its Dock, and the app that was in front."""
    def __init__(self):
        seat = Path(os.environ.get("XDG_RUNTIME_DIR", "/nonexistent"))
        self.pipe, self.rules = pipe(seat), seat/"labwc/rc.xml"
        self.place = self.helper = None
        self.count = 0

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
            from app_service import interpreter, trusted
            trusted(SHELL+"/pacificshell/windows.py", False)
            self.helper = subprocess.Popen([interpreter(), "-I", "-B", str(HERE/"front_service.py"), "watch"], stdin=subprocess.PIPE,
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
            if b"spotlight" in os.read(fd, 4096):
                self.count += 1
                app = "app" if self.behind() else "native"
                try:
                    (self.place/"key").write_text(f"spotlight\t{app}\t{self.count}\n")
                    os.replace(self.place/"key", self.place/"status")
                except OSError:
                    return              # the session has ended

    def close(self):
        """Also called after a request that makes no sense. The key must go on working."""

    def handle(self, packet, stopped):
        if stopped() or not self.rules.is_file():
            return None
        for request in packet.split(b";")[:8]:
            if request == b"back":
                self.tell(b"back")
            elif re.fullmatch(rb"room \d{1,3}", request):
                self.tell(b"room%d" % min(MOST, int(request[5:])))
        return None


class Room:
    """An invisible strip at the lower edge. The window server keeps its room free, as it does for every panel."""
    def __init__(self):
        import gi
        gi.require_version("Gtk", "3.0")
        gi.require_version("GtkLayerShell", "0.1")
        from gi.repository import Gtk, GtkLayerShell
        self.gtk, self.shell, self.strip = Gtk, GtkLayerShell, None

    def keep(self, height):
        """A new strip for each height: the window server doesn't notice when an empty one changes."""
        import cairo
        old, self.strip = self.strip, None
        if height:
            self.strip = strip = self.gtk.Window()
            self.shell.init_for_window(strip)
            self.shell.set_namespace(strip, "pacific-native-dock")
            self.shell.set_layer(strip, self.shell.Layer.BACKGROUND)
            for edge in (self.shell.Edge.LEFT, self.shell.Edge.RIGHT, self.shell.Edge.BOTTOM):
                self.shell.set_anchor(strip, edge, True)
            self.shell.set_exclusive_zone(strip, height)
            strip.set_size_request(-1, 1)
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


def watch():
    sys.path.insert(0, SHELL)
    from gi.repository import GLib
    from pacificshell.windows import Windows
    windows, order, loop = Windows(), Order(), GLib.MainLoop()
    try:
        room = Room()
    except (ImportError, ValueError, RuntimeError, AttributeError):
        room = None         # large windows then cover the Dock

    def changed():
        window = windows.front
        order.changed(window, window is not None and window.app == "labwc" and window.title == "Pacific-Native", time.monotonic())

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
            elif room and re.fullmatch(rb"room\d{1,3}", word):
                room.keep(int(word[4:]))
        return True
    windows.listeners.append(changed)
    changed()
    GLib.io_add_watch(0, GLib.PRIORITY_LOW, GLib.IOCondition.IN|GLib.IOCondition.HUP, asked)
    GLib.io_add_watch(windows.display.get_fd(), GLib.PRIORITY_LOW, GLib.IOCondition.HUP, lambda *_: loop.quit())
    loop.run()
    os._exit(0)             # the connection to the window server may not be taken down in any order


if __name__ == "__main__":
    if sys.argv[1:] != ["watch"]:
        sys.exit(2)
    watch()
