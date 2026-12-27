"""One local window on a new GNOME Shell. No connection to the seat's GNOME bus."""
import ctypes
import os
from pathlib import Path
import pwd
import signal
import subprocess
import sys
import tempfile
import time

HERE = Path(__file__).resolve().parents[2]
LIB = HERE if (HERE/"GnomeDisplay.so").exists() else HERE.parent/"Packages/native-build"
WALL = HERE if (HERE/"Pacific.png").exists() else HERE.parent/"assets"
FAVORITES = ["firefox.desktop", "org.gnome.Terminal.desktop", "org.gnome.Nautilus.desktop"]
PROGRAMS = ("/usr/bin/gnome-shell", "/usr/bin/pipewire", "/usr/bin/wireplumber",
            "/usr/bin/gnome-terminal", "/usr/bin/nautilus", "/usr/bin/firefox")
INNER = "pacific-gnome"


def launch():
    from host.core.isolation import display, stop
    from host.apps.app_service import trusted
    from host.core.registry import executable, REGISTRY
    for binary in PROGRAMS:
        trusted(binary)
    if os.geteuid()==0:
        raise PermissionError("GNOME requires a regular user")
    if not (LIB/"GnomeDisplay.so").is_file():
        raise FileNotFoundError("Build the GNOME display adapter first")
    home = Path.home()
    with tempfile.TemporaryDirectory(prefix="pacific-gnome-") as folder:
        root = Path(folder)
        # Only these services may be activated on this desktop's private bus.
        services = root/"services"
        services.mkdir()
        for name in ("org.gnome.Terminal", "org.gnome.Nautilus", "org.gnome.Shell.Notifications",
                     "org.freedesktop.impl.portal.PermissionStore"):
            (services/(name+".service")).symlink_to("/usr/share/dbus-1/services/"+name+".service")
        bus = root/"session.conf"
        import xml.etree.ElementTree as ET
        config = ET.parse(HERE/"guest.conf")
        ET.SubElement(config.getroot(), "servicedir").text = str(services)
        config.write(bus, encoding="utf-8")
        data = root/"data/applications"
        data.mkdir(parents=True)
        # Never forward a new window to Firefox on the outer desktop.
        profile = home/".local/share/pacific-gnome/firefox"
        profile.mkdir(parents=True, mode=0o700, exist_ok=True)
        (data/"firefox.desktop").write_text(
            "[Desktop Entry]\nType=Application\nName=Firefox\nIcon=firefox\n"
            "Exec=/usr/bin/firefox --no-remote --profile \""+str(profile)+"\"\n")
        user = pwd.getpwuid(os.getuid()).pw_name
        env = dict(HOME=str(home), USER=user, LOGNAME=user, SHELL="/usr/bin/bash",
                   PATH=f"{home}/.local/bin:/usr/local/bin:/usr/bin", LANG="C.UTF-8",
                   XDG_RUNTIME_DIR=folder, XDG_SESSION_TYPE="wayland", XDG_CURRENT_DESKTOP="GNOME",
                   XDG_CONFIG_HOME=folder+"/config", XDG_CACHE_HOME=folder+"/cache",
                   XDG_DATA_HOME=folder+"/data", XDG_STATE_HOME=folder+"/state",
                   GSETTINGS_BACKEND="keyfile", GIO_USE_VFS="local", GDK_BACKEND="wayland",
                   GTK_A11Y="none", NO_AT_BRIDGE="1", MOZ_ENABLE_WAYLAND="1",
                   WAYLAND_DISPLAY=INNER)
        child = subprocess.Popen([executable(REGISTRY["dbus"]), "--config-file="+str(bus), "--",
                                  "/usr/bin/python3", "-I", __file__, "--viewer", display()],
                                 cwd=home, env=env, start_new_session=True)
        try:
            return child.wait()
        finally:
            stop(child)


def viewer(parent):
    os.environ["WAYLAND_DISPLAY"] = parent
    import cairo
    import dbus
    import dbus.mainloop.glib
    import gi
    gi.require_version("Gtk", "3.0")
    from gi.repository import GLib, GLibUnix
    GLib.set_prgname("local.pacific.Native.GNOME")
    GLib.set_application_name("Pacific GNOME Desktop")
    from gi.repository import Gtk, Gdk, Gio

    # Connect the viewer only to the outer Wayland display. All GNOME apps
    # (including D-Bus activated ones) use the new inner Wayland socket.
    os.environ["DBUS_SYSTEM_BUS_ADDRESS"] = os.environ["DBUS_SESSION_BUS_ADDRESS"]
    Gtk.init([])
    os.environ["WAYLAND_DISPLAY"] = INNER
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    runtime = Path(os.environ["XDG_RUNTIME_DIR"])
    for schema, settings in {
        "org.gnome.shell": {"favorite-apps": FAVORITES, "welcome-dialog-last-shown-version": "99.0",
                            "disable-user-extensions": True},
        "org.gnome.desktop.background": {"picture-uri": (WALL/"Pacific.png").as_uri(),
                                         "picture-uri-dark": (WALL/"LumenOS-Wallpaper-Dark.png").as_uri()},
        "org.gnome.desktop.interface": {"monospace-font-name": "JetBrains Mono 13", "enable-animations": True},
        "org.gnome.desktop.session": {"idle-delay": 0}
    }.items():
        prefs = Gio.Settings.new(schema)
        for key, value in settings.items():
            prefs[key] = value
    profile = Gio.Settings.new_with_path("org.gnome.Terminal.Legacy.Profile",
                                        "/org/gnome/terminal/legacy/profiles:/:b1dcc9dd-5262-4d8d-a863-c897e6d979b9/")
    profile["default-size-columns"] = 104
    profile["default-size-rows"] = 28
    Gio.Settings.sync()
    monitor = Gdk.Display.get_default().get_monitor(0).get_geometry()
    w = max(960, min(1680, monitor.width-96)) & ~1
    h = max(600, min(1050, monitor.height-134)) & ~1
    children = []

    def spawn(*args):
        proc = subprocess.Popen(args, stdin=subprocess.DEVNULL)
        children.append(proc)
        return proc

    def wait_for(condition):
        end = time.monotonic()+12
        while not condition():
            if time.monotonic()>end or any(p.poll() is not None for p in children):
                raise RuntimeError("GNOME could not start its private display")
            time.sleep(.05)

    lib = ctypes.CDLL(str(LIB/"GnomeDisplay.so"))
    lib.monitor_open.argtypes = [ctypes.c_uint, ctypes.c_void_p, ctypes.c_int, ctypes.c_int]
    pixels = bytearray(w*h*4)
    raw = (ctypes.c_char*len(pixels)).from_buffer(pixels)
    surface = cairo.ImageSurface.create_for_data(pixels, cairo.FORMAT_RGB24, w, h)
    window = Gtk.Window(title="Linux Desktop · GNOME")
    window.set_default_size(w, h)
    window.set_icon_name("org.gnome.Terminal")
    area = Gtk.DrawingArea()
    window.add(area)
    ready = False
    failed = False

    def quit_view(*args):
        Gtk.main_quit()
        return False

    def stop_on_fault(*args):
        nonlocal failed
        failed = True
        return quit_view()

    def update(fd, events):
        nonlocal ready
        surface.flush()
        changed = lib.monitor_update()
        if changed < 0 or events & (GLib.IO_HUP | GLib.IO_ERR):
            return stop_on_fault()
        if changed:
            ready = True
            surface.mark_dirty()
            area.queue_draw()
        return True

    def feed(node):
        fd = lib.monitor_open(int(node), raw, w, h)
        if fd < 0:
            stop_on_fault()
        else:
            GLib.io_add_watch(fd, GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP | GLib.IO_ERR, update)

    def geometry():
        aw, ah = area.get_allocated_width(), area.get_allocated_height()
        scale = min(aw/w, ah/h)
        return (aw-w*scale)/2, (ah-h*scale)/2, scale

    def draw(widget, cr):
        cr.set_source_rgb(.06, .07, .09)
        cr.paint()
        x, y, scale = geometry()
        cr.translate(x, y)
        cr.scale(scale, scale)
        if ready:
            cr.set_source_surface(surface)
            cr.paint()
        else:
            cr.set_source_rgb(.91, .92, .94)
            cr.set_font_size(19)
            cr.move_to(w/2-83, h/2)
            cr.show_text("Starting GNOME…")

    try:
        spawn("/usr/bin/pipewire")
        wait_for(lambda: (runtime/"pipewire-0").is_socket())
        spawn("/usr/bin/wireplumber", "--profile=policy")
        shell = spawn("/usr/bin/gnome-shell", "--headless", "--virtual-monitor", f"{w}x{h}",
              "--wayland-display", INNER, "--no-x11", "--force-animations")
        rd, sc = "org.gnome.Mutter.RemoteDesktop", "org.gnome.Mutter.ScreenCast"
        wait_for(lambda: bus.name_has_owner("org.gnome.Shell") and bus.name_has_owner(sc)
                 and bus.name_has_owner(rd) and (runtime/INNER).is_socket())

        daemon = dbus.Interface(bus.get_object("org.freedesktop.DBus", "/org/freedesktop/DBus"),
                                "org.freedesktop.DBus")
        if any(daemon.GetConnectionUnixProcessID(name)!=shell.pid for name in (rd,sc)):
            raise RuntimeError("Unexpected GNOME display owner")

        def interface(name, path=None, suffix=""):
            return dbus.Interface(bus.get_object(name, path or "/"+name.replace(".", "/")), name+suffix)

        session = interface(rd).CreateSession()
        control = interface(rd, session, ".Session")
        properties = dbus.Interface(control, "org.freedesktop.DBus.Properties")
        token = properties.Get(rd+".Session", "SessionId")
        cast = interface(sc).CreateSession({"remote-desktop-session-id": token})
        stream = interface(sc, cast, ".Session").RecordMonitor("", {"cursor-mode": dbus.UInt32(1)})
        interface(sc, stream, ".Stream").connect_to_signal("PipeWireStreamAdded", feed)
        control.Start()
        held = {}

        def send(method, *args):
            method(*args, reply_handler=lambda: None, error_handler=stop_on_fault)

        def keyboard(widget, event):
            code = event.hardware_keycode
            pressed = event.type == Gdk.EventType.KEY_PRESS
            if (code in held) == pressed:
                return True
            if pressed:
                key = held[code] = event.keyval
            else:
                key = held.pop(code)
            send(control.NotifyKeyboardKeysym, key, pressed)
            return True

        def release(*args):
            for key in held.values():
                send(control.NotifyKeyboardKeysym, key, False)
            held.clear()

        def pointer(widget, event):
            x, y, scale = geometry()
            px, py = (event.x-x)/scale, (event.y-y)/scale
            send(control.NotifyPointerMotionAbsolute, str(stream), max(0,min(w-1,px)), max(0,min(h-1,py)))
            if event.type in (Gdk.EventType.BUTTON_PRESS, Gdk.EventType.BUTTON_RELEASE):
                code = {1:272, 2:274, 3:273}.get(event.button)
                if code:
                    send(control.NotifyPointerButton, code, event.type==Gdk.EventType.BUTTON_PRESS)
            elif event.type == Gdk.EventType.SCROLL:
                send(control.NotifyPointerAxisDiscrete, 0, -1 if event.direction==Gdk.ScrollDirection.UP else 1)
            return True

        area.add_events(Gdk.EventMask.POINTER_MOTION_MASK | Gdk.EventMask.BUTTON_PRESS_MASK |
                        Gdk.EventMask.BUTTON_RELEASE_MASK | Gdk.EventMask.SCROLL_MASK)
        area.connect("draw", draw)
        for name in ("motion-notify", "button-press", "button-release", "scroll"):
            area.connect(name+"-event", pointer)
        for name in ("key-press", "key-release"):
            window.connect(name+"-event", keyboard)
        window.connect("focus-out-event", release)
        window.connect("destroy", quit_view)
        window.show_all()
        window.get_window().set_cursor(Gdk.Cursor.new_for_display(Gdk.Display.get_default(), Gdk.CursorType.BLANK_CURSOR))
        GLibUnix.signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, quit_view)
        GLib.timeout_add_seconds(14, lambda: False if ready else stop_on_fault())
        GLib.timeout_add_seconds(1, lambda: stop_on_fault() if any(p.poll() is not None for p in children) else True)
        Gtk.main()
        return int(failed)
    finally:
        lib.monitor_close()
        for child in reversed(children):
            child.terminate()
            try:
                child.wait(timeout=2)
            except subprocess.TimeoutExpired:
                child.kill()
                child.wait()


if __name__ == "__main__":
    if len(sys.argv)==3 and sys.argv[1]=="--viewer":
        if (os.getenv("WAYLAND_DISPLAY")!=INNER or os.getenv("GSETTINGS_BACKEND")!="keyfile"
                or not os.getenv("DBUS_SESSION_BUS_ADDRESS")):
            sys.exit("Use pacific-native gnome")
        sys.exit(viewer(sys.argv[2]))
    sys.path.insert(0, str(HERE))
    sys.exit(launch())
