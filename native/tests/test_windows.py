"""Windows apps: names, choices, shortcuts and the walls. Wine itself runs only in the last test, without a window."""
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import naut
from host.apps import windows_inside as inside
from host.apps import windows_service as w


def link(target, flags=2, idlist=b""):
    """A Windows shortcut as a setup writes it."""
    text = target.encode("cp1252")+b"\0"
    info = struct.pack("<7I", 28+len(text)+1, 28, 1, 28, 28, 0, 28+len(text))+text+b"\0"
    head = b"L\0\0\0"+bytes(16)+struct.pack("<I", flags | bool(idlist))+bytes(52)
    return head+(struct.pack("<H", len(idlist))+idlist if idlist else b"")+info


class Case(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home = Path(folder.name)/"home"
        self.downloads = self.home/"Downloads"
        self.downloads.mkdir(parents=True)
        self.shelf = w.Shelf(self.home)
        self.control = w.Controller(self.home)
        self.control.wine = "11.0"
        self.control.open(Path(folder.name))

    def installed(self, *files, links=(), source="setup.exe", code="0"):
        """An app right after its setup."""
        (self.downloads/source).write_bytes(b"MZ")
        app = self.shelf.create(self.downloads/source, False)
        folder = self.shelf.folder(app.id)
        for name in files:
            path = folder/"prefix/drive_c"/name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b"MZ")
        menu = folder/"prefix/drive_c/ProgramData/Microsoft/Windows/Start Menu/Programs"
        menu.mkdir(parents=True, exist_ok=True)
        for name, target in links:
            (menu/(name+".lnk")).write_bytes(link(target))
        (folder/"begun").touch()
        if code is not None:
            (folder/"code").write_text(code)
        return app.id


class Names(Case):
    def test_names_are_plain(self):
        for name, wanted in (("npp.8.6.9.Installer.x64.exe", "npp"), ("VLC-3.0.21-win64.exe", "VLC"), ("Twin Peaks.exe", "Twin Peaks"), ("setup.exe", w.UNNAMED)):
            self.assertEqual(w.called(self.downloads/name, self.home), wanted)
        self.assertEqual(w.called(self.downloads/"Paint Shop"/"setup.exe", self.home), "Paint Shop")
        for bad in ("../../etc", "a/b", "C:\\x", "..", "\n\t", "a\0b"):
            self.assertNotRegex(w.label(bad), r"[/\\:\0\n\t]|^\.")

    def test_two_apps_never_share_a_name(self):
        (self.downloads/"Tool.exe").write_bytes(b"MZ")
        names = [self.shelf.create(self.downloads/"Tool.exe", False).name for _ in range(3)]
        self.assertEqual(names, ["Tool", "Tool 2", "Tool 3"])

    def test_only_real_programs_are_offered(self):
        (self.downloads/"a.exe").write_bytes(b"MZ")
        (self.downloads/"b.msi").write_bytes(b"x")
        (self.downloads/"empty.exe").touch()
        (self.downloads/"c.pdf").write_bytes(b"x")
        secret = self.home/"secret.exe"
        secret.write_bytes(b"x")
        (self.downloads/"link.exe").symlink_to(secret)
        (self.downloads/"folder").symlink_to(self.home)
        (self.downloads/"Game").mkdir()
        (self.downloads/"Game/game.exe").write_bytes(b"MZ")
        (self.downloads/"Game/unins000.exe").write_bytes(b"MZ")
        self.assertEqual(sorted(path.name for path, _ in w.offers(self.home).values()), ["a.exe", "b.msi", "game.exe"])

    def test_a_folder_comes_along_without_links(self):
        game = self.downloads/"Game"
        (game/"data").mkdir(parents=True)
        (game/"game.exe").write_bytes(b"MZ")
        (game/"data/level").write_bytes(b"1")
        (game/"out").symlink_to("/etc")
        os.mkfifo(game/"pipe")
        app = self.shelf.create(game/"game.exe", True)
        copied = self.shelf.folder(app.id)/"setup"
        self.assertEqual(sorted(str(p.relative_to(copied)) for p in copied.rglob("*")), ["data", "data/level", "game.exe"])
        self.assertTrue(self.shelf.load(app.id).internet)


class Finding(Case):
    def test_shortcuts(self):
        self.assertEqual(w.shortcut(link("C:\\A\\b.exe")), "C:\\A\\b.exe")
        self.assertEqual(w.shortcut(link("C:\\A\\b.exe", idlist=b"xyz123")), "C:\\A\\b.exe")
        for damaged in (b"", b"L\0\0\0", link("C:\\x.exe")[:80], link("C:\\x.exe", flags=0), b"MZ"+bytes(200), link("C:\\x.exe")[:76]+b"\xff"*40):
            self.assertNotIn(".exe", w.shortcut(damaged))

    def test_setup_with_shortcuts(self):
        key = self.installed("Program Files/Hello/hello.exe", "Program Files/Hello/unins000.exe",
                             links=(("Hello", "C:\\PROGRAM FILES\\hello\\Hello.exe"), ("Uninstall Hello", "C:\\Program Files\\Hello\\unins000.exe"),
                                    ("Web", "C:\\nothing.exe"), ("Escape", "C:\\..\\..\\..\\..\\usr\\bin\\env")))
        self.assertEqual(w.finish(self.shelf, key), "added")
        app = self.shelf.load(key)
        self.assertEqual([name for name, _ in app.programs], ["Hello"])
        self.assertEqual(app.name, "Hello")
        self.assertEqual(list((self.shelf.folder(key)/"setup").iterdir()), [])

    def test_setup_without_shortcuts(self):
        key = self.installed("Program Files/Tool/tool.exe", "Program Files/Internet Explorer/iexplore.exe", "windows/notepad.exe")
        self.assertEqual(w.finish(self.shelf, key), "added")
        self.assertEqual(self.shelf.load(key).programs, [("tool", "C:\\Program Files\\Tool\\tool.exe")])

    def test_a_program_without_setup_is_the_app(self):
        for code, result in (("0", "added"), (None, "added"), ("1", "nothing")):
            key = self.installed(source="Tool.exe", code=code)
            self.assertEqual(w.finish(self.shelf, key), result)
        for source in ("Tool Setup.exe", "tool.msi"):
            self.assertEqual(w.finish(self.shelf, self.installed(source=source)), "nothing")

    def test_links_never_lead_out(self):
        outside = self.home/"Private"
        outside.mkdir()
        (outside/"bank.exe").write_bytes(b"MZ")
        (outside/"bank.lnk").write_bytes(link("C:\\Program Files\\bank.exe"))
        key = self.installed(code="1")
        root = self.shelf.folder(key)/"prefix/drive_c"
        (root/"Program Files").symlink_to(outside)
        (root/"users/windows").mkdir(parents=True)
        (root/"users/windows/Desktop").symlink_to(outside)
        self.assertEqual(w.programs(self.shelf.folder(key)/"prefix"), set())
        self.assertIsNone(w.inner(self.shelf.folder(key)/"prefix", "C:\\Program Files\\bank.exe"))
        self.assertEqual(w.finish(self.shelf, key), "nothing")


class Asking(Case):
    def ask(self, text):
        return self.control.handle(text.encode(), lambda: False).splitlines()

    def test_a_setup_needs_its_ticket(self):
        (self.downloads/"Tool.exe").write_bytes(b"MZ")
        key, = w.offers(self.home)
        with mock.patch.object(self.control, "start") as start:
            for request in (f"setup {key} {'0'*32} offline", f"setup {key}", "setup", "review nothing", "run x", "", "open win-../../x-0", "remove ..", "set .. internet on"):
                self.assertEqual(self.ask(request)[0], "denied\t", request)
            nonce = self.ask("review "+key)[0].split("\t")[1]
            self.assertEqual(self.ask(f"setup {key} {nonce} everything")[0], "denied\t")
            self.assertEqual(self.ask(f"setup {key} {nonce} offline")[0], "denied\t")       # a ticket counts once
            nonce = self.ask("review "+key)[0].split("\t")[1]
            (self.downloads/"Tool.exe").write_bytes(b"MZ another program")
            self.assertEqual(self.ask(f"setup {key} {nonce} offline")[0], "denied\t")       # not the file that was reviewed
            start.assert_not_called()
            key, = w.offers(self.home)
            nonce = self.ask("review "+key)[0].split("\t")[1]
            self.assertEqual(self.ask(f"setup {key} {nonce} offline")[0], "setup\t")
            start.assert_called_once()
        self.assertFalse(self.shelf.all()[0].internet)

    def test_a_failed_start_leaves_nothing(self):
        (self.downloads/"Tool.exe").write_bytes(b"MZ")
        key, = w.offers(self.home)
        nonce = self.ask("review "+key)[0].split("\t")[1]
        with mock.patch.object(self.control, "start", side_effect=OSError):
            self.assertEqual(self.ask(f"setup {key} {nonce} offline")[0], "denied\t")
        self.assertEqual(self.shelf.all(), [])
        self.assertTrue((self.downloads/"Tool.exe").exists())

    def test_choices_are_kept(self):
        key = self.installed("Program Files/Tool/tool.exe")
        w.finish(self.shelf, key)
        self.ask(f"set {key} internet on")
        self.ask(f"set {key} sound off")
        app = self.shelf.load(key)
        self.assertEqual((app.internet, app.sound, app.ready), (True, False, True))

    def test_a_damaged_app_is_left_out(self):
        key = self.installed("Program Files/Tool/tool.exe")
        w.finish(self.shelf, key)
        for data in (b"", b"bplist00garbage", w.App(key, "x/y").pack(), w.App(key, [1]).pack()):
            (self.shelf.folder(key)/"App.plist").write_bytes(data)
            self.assertEqual(self.shelf.all(), [])
            self.assertEqual(self.ask("list")[0], "refresh\t")


class Walls(Case):
    def words(self, **options):
        with mock.patch.object(w, "executable", return_value="/usr/bin/bwrap"):
            return w.sandbox(self.shelf.etc, self.home/"bottle", self.home/"files", **options)

    def test_nothing_of_the_person(self):
        self.shelf.open()
        for options in ({}, {"internet": True, "sound": True, "x11": "7"}):
            args = self.words(**options)
            self.assertEqual("--share-net" in args, bool(options.get("internet")))
            self.assertIn("--unshare-all", args)
            self.assertIn("--clearenv", args)
            shown = [args[i+1] for i, word in enumerate(args) if word in ("--bind", "--ro-bind", "--dev-bind")]
            for path in shown:
                self.assertTrue(path.startswith(("/usr", "/etc/", str(self.shelf.etc), str(self.home/"bottle"), str(self.home/"files"), str(w.HERE/"host/apps/windows_inside.napp"),
                                                 "/tmp/.X11-unix/X7", "/run/user/", "/run/systemd/resolve", "/run/NetworkManager")) or path == str(Path("/etc/resolv.conf").resolve()), path)
            self.assertFalse([path for path in shown if path.endswith(("/bus", "wayland-1"))])
            self.assertNotIn("DBUS_SESSION_BUS_ADDRESS", args)
            self.assertNotIn("WAYLAND_DISPLAY", args)       # the desktop's own display shows all windows
        self.assertNotIn(os.environ.get("USER", "nobody"), (self.shelf.etc/"passwd").read_text().split(":")[0])

    def test_without_an_x_server_of_its_own_nothing_starts(self):
        self.shelf.open()
        key = "0"*16
        self.shelf.folder(key).mkdir()
        self.shelf.save(w.App(key, "Tool", [("Tool", "C:\\Tool.exe")], ready=True))
        with mock.patch.dict(os.environ, {"DISPLAY": "", "WAYLAND_DISPLAY": "/x/wayland-0"}), mock.patch.object(w.Path, "home", return_value=self.home), \
                mock.patch.object(w.signal, "signal"), mock.patch.object(w, "inside") as inside:
            self.assertEqual(w.run(key, "0"), 1)
            inside.assert_not_called()

    def test_landlock_holds_back_local_services(self):
        program = """
import socket, sys
sys.path.insert(0, sys.argv[1])
import naut
from host.apps import windows_inside
server = socket.socket(); server.bind(("127.0.0.1", 0)); server.listen()
other = socket.socket(); other.bind(("127.0.0.1", 0)); other.listen()
hidden = socket.socket(socket.AF_UNIX); hidden.bind("\\0pacific-test-%d" % server.getsockname()[1]); hidden.listen()
import os
if os.fork() == 0:
    if not windows_inside.wall({server.getsockname()[1]}): os._exit(77)
    def reach(kind, where):
        try: socket.socket(kind).connect(where); return True
        except PermissionError: return False
    found = reach(socket.AF_INET, server.getsockname()), reach(socket.AF_INET, other.getsockname()), reach(socket.AF_UNIX, hidden.getsockname())
    os._exit(0 if found == (False, True, False) else 1)
os._exit(os.waitstatus_to_exitcode(os.wait()[1]))
"""
        code = subprocess.run([sys.executable, "-I", "-c", program, str(w.HERE)], timeout=30).returncode
        if code == 77:
            self.skipTest("this kernel has no Landlock scopes")
        self.assertEqual(code, 0)

    def test_icons_from_damaged_programs(self):
        for data in (b"", b"MZ", b"MZ"+bytes(100), b"MZ"+bytes(58)+struct.pack("<I", 2**31)+bytes(50)):
            with self.assertRaises((ValueError, struct.error, KeyError, IndexError)):
                inside.pictures(data)

    @unittest.skipUnless(shutil.which("wine") and shutil.which("bwrap"), "needs Wine")
    def test_wine_in_its_sandbox(self):
        self.shelf.open()
        try:
            subprocess.run(["bwrap", "--unshare-all", "--ro-bind", "/", "/", "true"], check=True, timeout=10, stderr=subprocess.DEVNULL)
        except (OSError, subprocess.SubprocessError):
            self.skipTest("no namespaces here")
        for name in ("bottle/prefix", "bottle/setup", "files"):
            (self.home/name).mkdir(parents=True)
        args = w.sandbox(self.shelf.etc, self.home/"bottle", self.home/"files")
        self.assertEqual(w.inside(args, "prepare", ""), 0)
        (self.home/"bottle/prefix/dosdevices/d:").symlink_to("/files")
        (self.home/"bottle/setup/look.bat").write_text("@echo off\r\ndir /b Z:\\home > D:\\seen.txt\r\necho %USERNAME% >> D:\\seen.txt\r\n")
        self.assertEqual(w.inside(args, "run", "", "C:\\Setup\\look.bat"), 0)
        self.assertEqual((self.home/"files/seen.txt").read_text().split(), ["windows", "windows"])
        self.assertEqual(w.programs(self.home/"bottle/prefix"), set())


if __name__ == "__main__":
    unittest.main()
