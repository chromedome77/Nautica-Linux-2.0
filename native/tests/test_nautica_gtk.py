"""Disposable GTK frame tests. Never edit an actual desktop profile."""
import fcntl
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2]/"tools"))
import nautica_gtk as gtk


class Frames(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.config = self.home/".config"
        self.root = self.home/"pkg"
        self.seat = self.home/"pacific-seat-test"
        self.seat.mkdir(mode=0o700)
        self.lab = self.seat/"labwc"
        self.lab.mkdir()
        self.name = "PacificNativeGrayAcrylicMonochromeDark"
        self.write_rc(self.root, self.name)
        art = self.root/"share/themes"/self.name/"labwc"
        art.mkdir(parents=True)
        (art/"themerc").write_text("window.button.width: 28\n" + "".join(
            f"window.{state}.{key}.color: {value}\n"
            for state in ("active", "inactive") for key, value in (
                ("title.bg", "#303637"), ("label.text", "#FFFFFF"), ("border", "#303637"))))
        for icon in gtk.ICONS:
            (art/icon).write_text('<svg width="28px" height="26px" viewBox="0 0 28 26"></svg>')
        self.views = [self.config/f"gtk-{v}.0" for v in (3, 4)]

    def write_rc(self, root, name):
        temp = self.lab/"rc.new"
        temp.write_text(f'<theme><name>{name}</name></theme>\n'
                        f'<action name="Execute" command="/usr/bin/python3 -I {root}/naut.py '
                        f'{root}/host/desktop/lock_service.ndesk lock"/>\n')
        temp.replace(self.lab/"rc.xml")

    def styles(self):
        return gtk.render(self.seat, self.root)

    def test_gtk3_and_4_use_native_controls_and_geometry(self):
        (self.lab/"themerc-override").write_text(
            "window.button.width: 24\nwindow.active.title.bg.color: #283747\n"
            "window.active.border.color: #FDFDFD\nwindow.active.title.bg.color: url(file:///example)\n")
        folder = self.seat/"themes"/self.name/"labwc"
        folder.mkdir(parents=True)
        (folder/"scale").write_text("500")
        css, icons = self.styles()
        for v, selector in ((3, b"button.titlebutton.close"), (4, b"windowcontrols button.close")):
            self.assertIn(selector, css[v])
            self.assertIn(b"min-width: 24px", css[v])
            self.assertIn(b"#283747", css[v])
            self.assertIn(b"#FDFDFD", css[v])
            self.assertNotIn(b"file://", css[v])
            self.assertNotIn(b"data:", css[v])
            self.assertIn(b"window.maximized", css[v])
            self.assertIn(b"\nheaderbar {", css[v])
            self.assertIn(b"\n"+selector+b" {", css[v])
            for name, data in icons.items():
                self.assertIn(f'url("nautica-frames/{name}")'.encode(), css[v])
                self.assertIn(b'viewBox="-10.0 -11.0 48.0 48.0"', data)

    def test_restore_personal_css_and_new_files(self):
        a, b = [v/"gtk.css" for v in self.views]
        a.parent.mkdir(parents=True)
        original = b"/* personal */\nentry {padding: 3px;}"
        a.write_bytes(original)
        a.chmod(0o640)
        gtk.configure(self.config, self.styles())
        self.assertEqual(a.read_bytes(), gtk.IMPORT + original)
        self.assertEqual(b.read_bytes(), gtk.IMPORT)
        files = {p: p.stat().st_mtime_ns for p in self.config.rglob("*") if p.is_file()}
        gtk.configure(self.config, self.styles())
        self.assertEqual(files, {p: p.stat().st_mtime_ns for p in files})
        a.write_bytes(a.read_bytes() + b"\n/* added later */")
        for _ in range(2):
            gtk.configure(self.config, None)
        self.assertEqual(a.read_bytes(), original + b"\n/* added later */")
        self.assertEqual(a.stat().st_mode & 0o777, 0o640)
        self.assertFalse(b.exists())
        self.assertFalse(list(self.config.rglob("nautica-*")))

    def test_refuse_links_unknown_themes_and_modified_files(self):
        self.views[1].mkdir(parents=True)
        css = self.views[1]/"gtk.css"
        css.symlink_to(self.lab/"rc.xml")
        with self.assertRaises(PermissionError):
            gtk.configure(self.config, self.styles())
        self.assertFalse(self.views[0].exists())
        css.unlink()
        gtk.configure(self.config, self.styles())
        icon = self.views[1]/"nautica-frames/close-active.svg"
        icon.write_text("local")
        with self.assertRaises(PermissionError):
            gtk.configure(self.config, self.styles())
        self.assertEqual(icon.read_text(), "local")
        for root, name in ((self.root, "PacificNative../../tmp"), (self.home, self.name)):
            self.write_rc(root, name)
            with self.assertRaises(ValueError):
                self.styles()

    def test_partial_write_rollback(self):
        real = gtk.replace
        def fail(path, before, content, mode):
            if path == self.views[1]/"gtk.css":
                raise OSError("test")
            real(path, before, content, mode)
        with patch.object(gtk, "replace", fail), self.assertRaises(OSError):
            gtk.configure(self.config, self.styles())
        self.assertFalse([p for p in self.config.rglob("*") if p.is_file()])

    @unittest.skipUnless((gtk.PACKAGE/"windowserver/labwc").is_file(), "installed Native compositor")
    def test_real_gtk_parsers(self):
        # GTK 3 can require a screen to parse an SVG background. Give each
        # toolkit its own process on a disposable software-only Wayland seat.
        self.write_rc(gtk.PACKAGE, self.name)
        gtk.configure(self.config, gtk.render(self.seat))
        env = dict(HOME=str(self.home), PATH="/usr/bin", LANG="C.UTF-8",
                   XDG_RUNTIME_DIR=str(self.home), WLR_BACKENDS="headless", WLR_RENDERER="pixman",
                   WLR_XWAYLAND="/bin/false", LABWC_UPDATE_ACTIVATION_ENV="0",
                   DBUS_SESSION_BUS_ADDRESS="unix:path="+str(self.home/"no-bus"),
                   GDK_BACKEND="wayland", GTK_A11Y="none", GSETTINGS_BACKEND="memory")
        parse = """
import gi, sys
from pathlib import Path
gi.require_version("Gtk", sys.argv[1]+".0")
from gi.repository import Gtk, Gdk
assert Gdk.Display.get_default() is not None
errors = []
provider = Gtk.CssProvider()
provider.connect("parsing-error", lambda obj, section, error: errors.append(str(error)))
provider.load_from_path(str(Path.home()/".config"/("gtk-"+sys.argv[1]+".0")/"gtk.css"))
assert not errors, errors
assert "button.close" in provider.to_string() or "titlebutton" in provider.to_string()
"""
        with subprocess.Popen([gtk.PACKAGE/"windowserver/labwc", "-C", gtk.PACKAGE/"labwc"],
                              env=env, cwd=self.home, stderr=subprocess.DEVNULL) as server:
            try:
                for _ in range(150):
                    if (self.home/"wayland-0").is_socket():
                        break
                    time.sleep(.02)
                self.assertTrue((self.home/"wayland-0").is_socket())
                for version in ("3", "4"):
                    subprocess.run([sys.executable, "-IB", "-c", parse, version],
                                   env=env | {"WAYLAND_DISPLAY": "wayland-0"}, cwd=self.home,
                                   check=True, timeout=8)
            finally:
                server.terminate()
                server.wait(timeout=5)

    @unittest.skipUnless((gtk.PACKAGE/"share/themes").is_dir(), "installed Native artwork")
    def test_all_installed_palettes(self):
        names = list((gtk.PACKAGE/"share/themes").glob("PacificNative*"))
        self.assertGreaterEqual(len(names), 108)
        for name in names:
            self.write_rc(gtk.PACKAGE, name.name)
            self.assertEqual(len(gtk.render(self.seat)[1]), 16)

    @unittest.skipUnless((gtk.PACKAGE/"share/themes").is_dir(), "installed Native artwork")
    def test_login_reload_logout_and_stop(self):
        private = self.home/".local/share/pacific-spaces/guest/.config/gtk-3.0"
        private.mkdir(parents=True)
        (private/"gtk.css").write_text("/* guest */")
        def wait(ready):
            for _ in range(100):
                if ready():
                    return
                time.sleep(.03)
            self.fail("No GTK frame transition")
        sock = socket.socket(socket.AF_UNIX)
        self.addCleanup(sock.close)
        address = self.seat/"wayland-0"
        sock.bind(str(address))
        lock = (self.seat/"wayland-0.lock").open("w")
        self.addCleanup(lock.close)
        self.write_rc(gtk.PACKAGE, self.name)
        self.assertIsNone(gtk.current(self.home), "stale display")
        fcntl.flock(lock, fcntl.LOCK_EX)
        self.write_rc(self.home/gtk.PACKAGE.relative_to("/"), self.name)
        self.assertIsNone(gtk.current(self.home), "nested or alternate installation")
        self.write_rc(gtk.PACKAGE, self.name)
        paths = [p/"nautica-frames.css" for p in self.views]
        with subprocess.Popen([sys.executable, "-IB", gtk.__file__, "--follow"],
                              env=dict(HOME=str(self.home), XDG_RUNTIME_DIR=str(self.home), PATH="/usr/bin")) as proc:
            try:
                wait(lambda: all(p.is_file() for p in paths))
                self.assertEqual((private/"gtk.css").read_text(), "/* guest */")
                (self.lab/"themerc-override").write_text("window.active.title.bg.color: #113344\n")
                self.write_rc(gtk.PACKAGE, "PacificNativeDark")
                wait(lambda: all(b"#113344" in p.read_bytes() for p in paths))
                address.unlink()
                wait(lambda: not any(p.exists() for p in paths))
                sock.close()
                sock = socket.socket(socket.AF_UNIX)
                self.addCleanup(sock.close)
                sock.bind(str(address))
                wait(lambda: all(p.exists() for p in paths))
            finally:
                proc.terminate()
                proc.wait(timeout=4)
        self.assertEqual(proc.returncode, 0)
        self.assertFalse(any(p.exists() for p in paths))


if __name__ == "__main__":
    unittest.main()
