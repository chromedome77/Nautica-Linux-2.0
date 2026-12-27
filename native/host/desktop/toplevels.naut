"""Open windows of every program, from the window server's wlr-foreign-toplevel-management protocol."""
import atexit
import sys
from gi.repository import GLib
from pywayland.protocol.wayland import WlSeat
from host.desktop.toplevel_manager import ZwlrForeignToplevelManagerV1

MAXIMIZED, MINIMIZED, ACTIVE, FULLSCREEN = range(4)


class Window:
    def __init__(self, owner, handle):
        self.owner, self.handle = owner, handle
        self.title = self.app = ""
        self.states = set()

    active = property(lambda self: ACTIVE in self.states)
    minimized = property(lambda self: MINIMIZED in self.states)
    maximized = property(lambda self: MAXIMIZED in self.states)
    fullscreen = property(lambda self: FULLSCREEN in self.states)

    def _send(self, name, *args):
        getattr(self.handle,name)(*args)
        self.owner.display.flush()

    def activate(self):
        if self.minimized:
            self._send("unset_minimized")
        self._send("activate",self.owner.seat)

    def minimize(self): self._send("set_minimized")
    def close(self): self._send("close")
    def zoom(self): self._send("unset_maximized" if self.maximized else "set_maximized")
    def full(self):
        self._send(*(["unset_fullscreen"] if self.fullscreen else ["set_fullscreen", None]))     # None: the display it is on
        self.activate()     # chosen in Native's menu bar, which has the keyboard then and would stay in front


class Windows:
    """Keeps the list current and calls each listener after a change."""
    def __init__(self):
        from pywayland.client import Display
        self.windows, self.listeners, self.queued = [], [], False
        self.seat = self.manager = None
        self.display = Display()
        self.display.connect()
        atexit.register(self.display.disconnect)    # frees every object before the connection; in any other order it crashes
        registry = self.display.get_registry()
        def found(reg, number, interface, version):
            if interface == "zwlr_foreign_toplevel_manager_v1":
                self.manager = reg.bind(number,ZwlrForeignToplevelManagerV1,min(version,3))
                self.manager.dispatcher["toplevel"] = self.added
            elif interface == "wl_seat" and self.seat is None:
                self.seat = reg.bind(number,WlSeat,1)
        registry.dispatcher["global"] = found
        self.registry = registry
        self.display.roundtrip()
        if self.manager is None or self.seat is None:
            raise RuntimeError("The window server does not offer window management.")
        self.display.roundtrip()
        GLib.io_add_watch(self.display.get_fd(),GLib.PRIORITY_DEFAULT,GLib.IOCondition.IN|GLib.IOCondition.HUP,self.readable)

    def readable(self, _, condition):
        if condition & GLib.IOCondition.HUP:
            return False
        self.display.dispatch(block=True)
        self.display.flush()
        return True

    def added(self, _, handle):
        window = Window(self,handle)
        self.windows.append(window)
        def state(_, values):
            raw = bytes(values) if not isinstance(values,list) else None
            numbers = [int.from_bytes(raw[i:i+4],sys.byteorder) for i in range(0,len(raw),4)] if raw is not None else values
            window.states = set(numbers)
        def closed(_):
            if window in self.windows:
                self.windows.remove(window)
            handle.destroy()
            self.announce()
        handle.dispatcher["title"] = lambda _,text: setattr(window,"title",text or "")
        handle.dispatcher["app_id"] = lambda _,text: setattr(window,"app",text or "")
        handle.dispatcher["state"] = state
        handle.dispatcher["done"] = lambda _: self.announce()
        handle.dispatcher["closed"] = closed

    def announce(self):
        # One protocol burst can change several windows. Tell listeners once.
        if not self.queued:
            self.queued = True
            def tell():
                self.queued = False
                for listener in self.listeners:
                    listener()
                return False
            GLib.idle_add(tell)

    def of(self, app):
        return [w for w in self.windows if w.app.casefold() == app.casefold()]

    @property
    def front(self):
        return next((w for w in self.windows if w.active),None)
