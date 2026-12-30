#!/usr/bin/python3 -IB
"""Follow the Fedora Nautica login frame in GTK client decorations."""
import argparse
import fcntl
import hashlib
import os
from pathlib import Path
import re
import signal
import stat
import sys
import tempfile

PACKAGE = Path("/opt/nautica-linux-2.0/usr/lib/pacific-native")
PRIVATE = Path(".local/share/nautica-linux-2.0/home")
IMPORT = b'@import url("nautica-frames.css"); /* Nautica window controls */\n'
MARK = b"/* Nautica window controls v1 "
ROLES = (("close", "close"), ("minimize", "iconify"), ("maximize", "max"),
         ("maximize", "max_toggled"))


def read(path, limit=131072):
    fd = os.open(path, os.O_NOFOLLOW | os.O_NONBLOCK | os.O_RDONLY)
    try:
        st = os.fstat(fd)
        if not stat.S_ISREG(st.st_mode) or st.st_size > limit:
            raise ValueError("Expected a bounded regular file")
        data = os.read(fd, limit + 1)
        if len(data) != st.st_size:
            raise ValueError("File changed while reading")
        return data
    finally:
        os.close(fd)


def optional(path):
    try:
        return read(path)
    except FileNotFoundError:
        return b""


def frame(seat, package=PACKAGE):
    """Read the server's committed palette. Do not use a client's own theme files."""
    rules = read(seat/"labwc/rc.xml")
    if os.fsencode(package/"naut.py") not in rules:
        raise ValueError("Not a Nautica login")
    match = re.search(rb"<name>(PacificNative[A-Za-z]{1,64})</name>", rules)
    if not match:
        raise ValueError("Missing Nautica theme")
    name = match[1].decode()
    art = package/"share/themes"/name/"labwc"
    palette = read(art/"themerc") + b"\n" + optional(seat/"labwc/themerc-override")
    colors = dict(re.findall(rb"^(window\.[a-z.]+\.color): (#[0-9a-fA-F]{6})$", palette, re.M))
    values = {k.decode(): v.decode() for k, v in colors.items()}
    widths = re.findall(rb"^window\.button\.width: ([0-9]{2})$", palette, re.M)
    if not widths:
        raise ValueError("Missing button width")
    pitch = int(widths[-1])
    scale = int(optional(seat/"themes"/name/"labwc/scale") or b"1000")
    if not 20 <= pitch <= 40 or not 400 <= scale <= 1500:
        raise ValueError("Invalid window control geometry")
    return art, values, pitch, scale


STATES = (("", "-active"), (":backdrop", "-inactive"),
          (":hover", "_hover-active"), (":backdrop:hover", "_hover-inactive"))
ICONS = tuple(icon+suffix+".svg" for _, icon in ROLES for _, suffix in STATES)


def stylesheet(version, art, values, pitch):
    """Use GTK's actual window buttons so drag, actions and accessibility stay native."""
    compact = "Color" in art.parent.name or "Monochrome" in art.parent.name
    ink = values["window.active.label.text.color"]
    bg = values["window.active.title.bg.color"]
    faint = values["window.inactive.label.text.color"]
    dim = values["window.inactive.title.bg.color"]
    # GTK 3 dialogs have a distinct root CSS node. Match the actual widget.
    header = "headerbar"
    toolbar = "window toolbarview > .top-bar"
    button = "button.titlebutton" if version == 3 else "windowcontrols button"
    tool = header + " button:not(.titlebutton):not(.close):not(.minimize):not(.maximize):not(.suggested-action):not(.destructive-action)"
    css = [f"""
{header} {{
  background: {bg}; color: {ink}; box-shadow: none; border: none;
  min-height: {31 if compact else 34}px; padding: 0 6px;
}}
{header}:backdrop {{ background: {dim}; color: {faint}; }}
{header} .title, {header} .subtitle {{ color: inherit; margin: 0; padding: 0; }}
{header} .title {{ font-size: 0.92em; font-weight: 600; }}
{tool} {{
  background: transparent; box-shadow: none; border-color: transparent;
  color: inherit; min-height: 22px; padding-top: 0; padding-bottom: 0;
  margin-top: 0; margin-bottom: 0;
}}
{tool}:hover {{ background-color: alpha({ink}, 0.12); }}
{tool}:checked, {tool}:active {{ background-color: alpha({ink}, 0.21); }}
{tool}:disabled {{ opacity: 0.46; }}
"""]
    border = values["window.active.border.color"]
    if border != bg:
        active = "window.csd:not(.popup):not(.maximized):not(.fullscreen):not(:backdrop)"
        if version == 3:
            css.append(f"{active} decoration {{ box-shadow: 0 0 0 1px {border}, 0 12px 34px 8px rgba(0,0,0,0.34); }}\n")
        else:
            css.append(f"{active} {{ outline: 1px solid {border}; outline-offset: -1px; }}\n")
    if version == 3:
        # GtkHeaderBar and HdyHeaderBar insert 6 px between buttons themselves.
        css.append("""
headerbar > box.left, headerbar > box.right { padding: 0 3px; margin: 0; }
headerbar separator { min-height: 0; margin: 0; }
""")
    else:
        css.append(f"""
{toolbar} {{ background-color: {bg}; padding: 0; }}
{toolbar}:backdrop {{ background-color: {dim}; }}
{header} > windowhandle > box {{ padding: 0; }}
window windowcontrols {{ padding: 0; margin: 0; border-spacing: 0; }}
""")
    for role, icon in ROLES:
        root = "window.maximized " if icon == "max_toggled" else ""
        key = f"{root}{button}.{role}"
        css.append(f"""
{key} {{
  min-width: {pitch}px; min-height: 26px; padding: 0; margin: 0 {-3 if version == 3 else 0}px;
  background: transparent center no-repeat; border: none; box-shadow: none;
  background-size: 24px 24px;
}}
{key} image {{
  min-width: 0; min-height: 0; padding: 0; margin: 0; opacity: 0;
}}
{key}:active {{ background-color: alpha({ink}, 0.16); }}
""")
        for state, suffix in STATES:
            selector = key+state
            if state == ":hover":
                selector += ", "+key+(":focus" if version == 3 else ":focus-visible")
            css.append(f'{selector} {{ background-image: url("nautica-frames/{icon}{suffix}.svg"); }}\n')
    return "".join(css).encode()


def artwork(path, scale):
    # Center the actual disk, then let GTK rasterize at the target resolution.
    data = read(path, 8192)
    bounds = re.search(rb'width="(20|28)px" height="(?:21|26)px" viewBox="[^"]+"', data)
    if not bounds or b"<svg " not in data:
        raise ValueError("Missing window artwork")
    cx, cy = (10, 9) if bounds[1] == b"20" else (14, 13)
    side = 24000/scale
    view = f'width="24px" height="24px" viewBox="{cx-side/2} {cy-side/2} {side} {side}"'
    return data.replace(bounds[0], view.encode(), 1)


def render(seat, package=PACKAGE):
    art, values, pitch, scale = frame(seat, package)
    # GTK 3 can silently render data: SVGs as blank buttons. Keep a complete
    # local set next to the CSS, including for apps without access to /opt.
    icons = {name: artwork(art/name, scale) for name in ICONS}
    return {v: stylesheet(v, art, values, pitch) for v in (3, 4)}, icons


def saved(path):
    try:
        st = path.lstat()
    except FileNotFoundError:
        return None, 0o600
    if not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid() or st.st_nlink != 1:
        raise PermissionError(path.name)
    return read(path, 2**20), stat.S_IMODE(st.st_mode)


def replace(path, previous, content, mode):
    if content == previous:
        return
    if saved(path)[0] != previous:
        raise OSError("GTK settings changed during update")
    if content is None:
        path.unlink()
        return
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
        try:
            tmp.write(content)
            tmp.flush()
            os.fchmod(tmp.fileno(), mode)
            os.replace(tmp.name, path)
        finally:
            Path(tmp.name).unlink(missing_ok=True)


def signature(css, icons):
    digest = hashlib.sha256(css)
    for name in ICONS:
        digest.update(icons[name])
    return digest.hexdigest().encode()


def configure(config, styles):
    """Only maintain our import and verified generated file. Keep personal rules last."""
    changes = []
    cleanup = []
    for version in (3, 4):
        folder = config/f"gtk-{version}.0"
        assets = folder/"nautica-frames"
        if assets.resolve() != assets:
            raise PermissionError("Linked GTK configuration")
        path, sheet = folder/"gtk.css", folder/"nautica-frames.css"
        before, mode = saved(path)
        old, permissions = saved(sheet)
        original = before is not None
        if old is None and not styles and IMPORT not in (before or b""):
            continue
        present = {name: saved(assets/name)[0] for name in ICONS}
        if old is None and any(data is not None for data in present.values()):
            raise PermissionError("Preserving existing icons")
        if old is not None:
            if None in present.values():
                raise PermissionError("Incomplete Nautica artwork")
            first, _, data = old.partition(b"\n")
            digest = signature(data, present)
            if first not in (MARK + kind + digest + b" */" for kind in (b"new ", b"existing ")):
                raise PermissionError("Preserving edited nautica-frames.css")
            original = first.startswith(MARK + b"existing ")
        personal = (before or b"").replace(IMPORT, b"")
        if styles:
            kind = b"existing " if original else b"new "
            sheets, icons = styles
            data = sheets[version]
            stamp = MARK + kind + signature(data, icons) + b" */\n"
            changes.extend((assets/name, present[name], icons[name], 0o600) for name in ICONS)
            changes.extend(((sheet, old, stamp + data, permissions), (path, before, IMPORT + personal, mode)))
        elif old is not None or IMPORT in (before or b""):
            changes.extend(((path, before, personal if original or personal else None, mode),
                            (sheet, old, None, permissions)))
            changes.extend((assets/name, present[name], None, 0o600) for name in ICONS)
            if old is not None:
                cleanup.append(assets)
    done = []
    try:
        for path, previous, content, mode in changes:
            if content != previous:
                replace(path, previous, content, mode)
                done.append((path, content, previous, mode))
    except OSError:
        for undo in reversed(done):
            replace(*undo)
        raise
    for folder in cleanup:
        try:
            folder.rmdir()
        except OSError:
            pass


def profiles(home):
    # Fedora launchers can use the account home or the private Nautica home.
    yield home/".config"
    if (home/PRIVATE).is_dir():
        yield home/PRIVATE/".config"


def apply(home, styles):
    success = True
    for config in profiles(home):
        try:
            configure(config, styles)
        except (OSError, ValueError) as error:
            print(f"Could not update GTK title bars ({type(error).__name__}). Check for linked or edited files.", file=sys.stderr)
            success = False
    return success


def seats(runtime):
    for seat in sorted(runtime.glob("pacific-seat-*")):
        try:
            st = seat.lstat()
            if stat.S_ISDIR(st.st_mode) and st.st_uid == os.getuid() and not st.st_mode & 0o077:
                yield seat
        except FileNotFoundError:
            pass


def live(seat):
    # An abandoned socket can survive a crash. A running Wayland server holds
    # its lock exclusively. Never connect to a display or send it input.
    if not (seat/"wayland-0").is_socket() or (seat/"labwc").is_symlink():
        return False
    fd = os.open(seat/"wayland-0.lock", os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW)
    try:
        fcntl.flock(fd, fcntl.LOCK_SH | fcntl.LOCK_NB)
        return False
    except BlockingIOError:
        return True
    finally:
        os.close(fd)


def current(runtime):
    for seat in seats(runtime):
        try:
            if live(seat):
                return render(seat)
        except (OSError, ValueError, KeyError):
            continue
    return None


def follow(home, runtime):
    """Watch the login directory and its atomic rc.xml replacements without polling."""
    from gi.repository import Gio, GLib, GLibUnix

    loop = GLib.MainLoop()
    monitors = {}
    pending = None

    def changed(monitor, file, other, event):
        nonlocal pending
        if pending is not None:
            return
        for target in (file, other):
            if not target:
                continue
            name = target.get_basename()
            if name.startswith("pacific-seat-") or name in ("wayland-0", "wayland-0.lock", "labwc", "rc.xml", "themerc-override"):
                pending = GLib.timeout_add(100, refresh)
                return

    def refresh():
        nonlocal pending
        pending = None
        watch = {runtime}
        for seat in seats(runtime):
            watch.add(seat)
            if (seat/"labwc").is_dir() and not (seat/"labwc").is_symlink():
                watch.add(seat/"labwc")
        for path in monitors.keys() - watch:
            monitors.pop(path).cancel()
        for path in watch - monitors.keys():
            monitor = Gio.File.new_for_path(str(path)).monitor_directory(Gio.FileMonitorFlags.WATCH_MOVES, None)
            monitor.connect("changed", changed)
            monitors[path] = monitor
        apply(home, current(runtime))
        return GLib.SOURCE_REMOVE

    for sig in (signal.SIGINT, signal.SIGTERM):
        GLibUnix.signal_add(GLib.PRIORITY_DEFAULT, sig, lambda *_: loop.quit())
    refresh()
    try:
        loop.run()
    finally:
        for monitor in monitors.values():
            monitor.cancel()
        apply(home, None)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--follow", action="store_true", help="follow Nautica logins and frame changes until stopped")
    mode.add_argument("--remove", action="store_true", help="remove managed styles after stopping the service")
    args = parser.parse_args()
    if os.geteuid() == 0:
        parser.error("Run as the desktop user.")
    home = Path.home()
    if args.remove:
        return 0 if apply(home, None) else 1
    follow(home, Path(os.environ["XDG_RUNTIME_DIR"]))


if __name__ == "__main__":
    sys.exit(main())
