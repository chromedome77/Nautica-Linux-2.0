"""The key and the room that a login session shares with other apps. No window server is needed here."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
from unittest import TestCase, mock
import xml.etree.ElementTree as ET

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import naut
from host.desktop import front_service as f
from host.desktop import session


class Service(TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.run, self.place = Path(folder.name)/"run", Path(folder.name)/"place"
        self.run.mkdir()
        self.place.mkdir()
        self.said = []
        env = mock.patch.dict(os.environ, {"XDG_RUNTIME_DIR": str(self.run)})
        env.start()
        self.addCleanup(env.stop)

    def service(self, answer=None):
        c = f.Controller()
        read, write = os.pipe()
        self.addCleanup(os.close, write)
        out = os.fdopen(read, "rb", 0)
        self.addCleanup(out.close)

        def tell(word):
            self.said.append(word)
            if word == b"key" and answer:
                os.write(write, answer)
        c.watch, c.tell = lambda: None, tell
        c.helper = mock.Mock(stdout=out)
        c.open(self.place)
        return c

    def press(self, key="W-space", kind="keybind"):
        """What the window server runs for the key."""
        made = ET.parse(self.run/"labwc/rc.xml")
        command = made.find(".//"+kind+"[@key='"+key+"']/action[@name='Execute']").get("command")
        subprocess.run(command, shell=True, check=True, timeout=5)
        for _ in range(200):
            if (self.place/"status").exists():
                return (self.place/"status").read_text()
            time.sleep(.01)
        return None

    def test_the_key_reaches_native(self):
        session.seat_settings(self.run)
        self.service(b"app\n")
        self.assertEqual(self.press(), "spotlight\tapp\t1\n")

    def test_command_tab_reaches_native_too(self):
        session.seat_settings(self.run)
        self.service(b"app\n")
        self.assertEqual(self.press("W-Tab"), "switcher\tapp\t1\n")

    def test_logging_out_is_asked_from_every_program(self):
        session.seat_settings(self.run)
        self.service(b"app\n")
        self.assertEqual(self.press("W-S-q"), "logout\tapp\t1\n")

    def test_screenshots_from_every_program(self):
        session.seat_settings(self.run)
        self.service(b"app\n")
        made = ET.parse(self.run/"labwc/rc.xml")
        takes = {k.get("key"): len(k.findall("action")) for k in made.iter("keybind")}
        # The picture of the whole screen leaves the keyboard where it is. The others need Native for the choice.
        self.assertEqual([takes[k] for k in ("W-S-3", "C-W-S-3", "W-S-4", "C-W-S-5", "Print")], [1, 1, 2, 2, 2])
        self.assertEqual(self.press("C-W-S-3"), "clip3\tnative\t1\n")
        (self.place/"status").unlink()
        self.assertEqual(self.press("W-S-4"), "shot4\tapp\t2\n")

    def test_hide_and_quit_only_while_another_program_is_in_front(self):
        """Native has ⌘H, ⌘Q, F3 and F11 itself, so the window server may not take them from it: see frames.patch."""
        session.seat_settings(self.run)
        self.service(b"app\n")
        made = ET.parse(self.run/"labwc/rc.xml")
        keys = {"W-h", "W-A-h", "W-q", "W-w", "F3", "F11"}
        self.assertEqual({k.get("key") for k in made.iter("otherbind")}, keys)
        self.assertFalse(keys & {k.get("key") for k in made.iter("keybind")})
        close = made.find(".//otherbind[@key='W-w']")
        self.assertEqual([a.get("name") for a in close], ["Close"])
        for n, (key, word) in enumerate((("W-h", "hide\tnative"), ("W-A-h", "hideothers\tnative"), ("W-q", "quit\tnative"),
                                         ("F3", "overview\tapp"), ("F11", "desktop\tnative")), 1):
            self.assertEqual(self.press(key, "otherbind"), f"{word}\t{n}\n")
            (self.place/"status").unlink()

    def test_one_fullscreen_binding(self):
        rc = ET.parse(session.seat_settings(self.run)/"rc.xml")
        matches = [k for k in rc.find("keyboard") if set(k.get("key", "").split("-")) == {"C","W","f"}]
        self.assertEqual([(k.tag, k.find("action").get("name")) for k in matches], [("framebind","ToggleFullscreen")])

    def test_places_reach_the_window_server(self):
        session.seat_settings(self.run)
        c = self.service()
        os.mkfifo(f.panes(self.run))
        fd = os.open(f.panes(self.run), os.O_RDWR|os.O_NONBLOCK)
        self.addCleanup(os.close, fd)
        c.handle(b"panes 1440 900 0 1 1|2,-5,30,700,400,10|0,0,0,1440,30,0;", lambda: False)
        self.assertEqual(os.read(fd, 4096), b"1440 900 0 1 1|2,-5,30,700,400,10|0,0,0,1440,30,0\n")
        c.handle(b"panes 1 2;panes 1440 900 0 1 1|2,x;", lambda: False)
        with self.assertRaises(BlockingIOError):
            os.read(fd, 4096)

    def test_retry_only_the_latest_layout(self):
        session.seat_settings(self.run)
        c = self.service()
        os.mkfifo(c.layers)
        fd = os.open(c.layers, os.O_RDWR|os.O_NONBLOCK)
        self.addCleanup(os.close, fd)
        with self.assertRaises(BlockingIOError):
            while True:
                os.write(fd, b"x"*4096)
        for size in (800, 900):
            c.handle(b"panes 1440 %d 0 1 1;" % size, lambda: False)
        self.assertIsNotNone(c.timeout())
        with self.assertRaises(BlockingIOError):
            while os.read(fd, 4096):
                pass
        c.handle(b"panes invalid;timeout", lambda: False)
        self.assertEqual(os.read(fd, 4096), b"1440 900 0 1 1\n")
        self.assertIsNone(c.timeout())
        c.handle(b"timeout", lambda: False)
        with self.assertRaises(BlockingIOError):
            os.read(fd, 4096)

    def test_late_layout_reader_and_shutdown(self):
        session.seat_settings(self.run)
        c = self.service()
        layout = b"panes 1440 900 0 1 1"
        c.handle(layout, lambda: False)
        self.assertIsNone(c.timeout())
        c.layers.write_bytes(b"file")
        c.handle(layout, lambda: False)
        self.assertEqual(c.layers.read_bytes(), b"file")
        self.assertIsNone(c.timeout())
        c.layers.unlink()
        os.mkfifo(c.layers)
        c.handle(layout+b";stoprecord", lambda: False)
        self.assertIsNotNone(c.timeout())
        fd = os.open(c.layers, os.O_RDONLY|os.O_NONBLOCK)
        try:
            c.handle(b"timeout", lambda: False)
            self.assertEqual(os.read(fd, 4096), b"1440 900 0 1 1\n")
            self.assertIsNone(c.timeout())
        finally:
            os.close(fd)
        c.handle(layout, lambda: False)
        self.assertIsNotNone(c.timeout())
        c.close()
        self.assertIsNone(c.timeout())

    def test_without_the_helper_the_key_still_works(self):
        session.seat_settings(self.run)
        self.service()
        self.assertEqual(self.press(), "spotlight\tnative\t1\n")

    def test_the_key_never_waits_for_a_service_that_is_gone(self):
        session.seat_settings(self.run)
        os.mkfifo(f.pipe(self.run))
        self.assertIsNone(self.press())

    def test_requests(self):
        session.seat_settings(self.run)
        c = self.service()
        c.handle(b"room 83;back;", lambda: False)
        c.handle(b"room 999;room -1;room 1 2;quit;back now;", lambda: False)
        self.assertEqual(self.said, [b"room83", b"back", b"room200"])
        c.handle(b"show 12;close 3;overview;done;show;show x;close 1234567;", lambda: False)
        self.assertEqual(self.said[3:], [b"show12", b"close3", b"overview", b"done"])
        c.handle(b"hide 1,2,30;zoom 4;native;hide 1,;hide ,1;hide 1 2;", lambda: False)
        self.assertEqual(self.said[7:], [b"hide1,2,30", b"zoom4", b"native"])

    def test_cursor_refresh_is_seat_only_and_waits_with_the_latest_layout(self):
        session.seat_settings(self.run)
        c = self.service()
        os.mkfifo(c.layers)
        with mock.patch.object(f,"pointer") as choose, mock.patch.object(f.os,"pidfd_open") as signal:
            os.environ.pop("PACIFIC_NATIVE_SEAT",None)
            c.handle(b"pointer Blue;",lambda:False)
            choose.assert_not_called()
            os.environ["PACIFIC_NATIVE_SEAT"]="1"
            c.handle(b"pointer White;pointer Blue;pointer ../other;",lambda:False)
            choose.assert_called_once_with("Blue")
            self.assertIsNotNone(c.timeout())
            c.handle(b"panes 1280 800 0 1 1;",lambda:False)
            fd=os.open(c.layers,os.O_RDWR|os.O_NONBLOCK)
            self.addCleanup(os.close,fd)
            c.handle(b"panes 1280 900 0 1 1;",lambda:False)
            self.assertEqual(os.read(fd,4096),b"cursor\n1280 900 0 1 1\n")
            self.assertIsNone(c.timeout())
            choose.return_value=False
            c.handle(b"pointer Blue;",lambda:False)
            with self.assertRaises(BlockingIOError):
                os.read(fd,4096)
            signal.assert_not_called()

    def test_the_pointer_of_other_apps(self):
        home, shared = self.run/"home", self.run/"icons"
        for style in ("Classic", "White"):
            (shared/("Nautica-"+style)/"cursors").mkdir(parents=True)
        home.mkdir()
        link = home/".icons/Pacific"
        self.assertTrue(f.pointer("Classic", home, shared))
        self.assertFalse(f.pointer("Classic", home, shared), "nothing to reload")
        self.assertTrue(f.pointer("White", home, shared))
        self.assertEqual(os.readlink(link), str(shared/"Nautica-White"))
        self.assertFalse(f.pointer("Missing", home, shared))
        self.assertEqual(os.readlink(link), str(shared/"Nautica-White"))
        self.assertEqual([p.name for p in link.parent.iterdir()], ["Pacific"])
        # The person's own theme of that name stays, as a folder and as a link.
        link.unlink()
        link.symlink_to("/somewhere/else")
        self.assertFalse(f.pointer("Classic", home, shared))
        self.assertEqual(os.readlink(link), "/somewhere/else")
        link.unlink()
        link.mkdir()
        self.assertFalse(f.pointer("Classic", home, shared))
        self.assertTrue(link.is_dir() and not link.is_symlink())

    def test_dock_edges(self):
        session.seat_settings(self.run)
        self.service().handle(b"room L83;room R999;room R0;room T35;room L-1;room LL1;", lambda: False)
        self.assertEqual(self.said, [b"roomL83", b"roomR200", b"roomR0"])

    def test_nothing_in_a_window_on_another_desktop(self):
        c = self.service()
        self.assertFalse(f.pipe(self.run).exists())
        c.handle(b"room 83;back;", lambda: False)
        self.assertEqual(self.said, [])


class Fronts(TestCase):
    def test_parent_handle_changes_and_teardown(self):
        from host.desktop.toplevels import Windows
        owner = mock.Mock(windows=[])
        handles = [mock.Mock(dispatcher={}) for _ in range(3)]
        for h in handles:
            Windows.added(owner, None, h)
        first, second, child = owner.windows
        report = handles[2].dispatcher["parent"]
        report(None, handles[0])
        self.assertIs(child.parent, first)
        report(None, None)
        self.assertIsNone(child.parent)
        report(None, handles[1])
        self.assertIs(child.parent, second)
        handles[1].dispatcher["closed"](None)
        self.assertIsNone(child.parent)

    def test_the_app_comes_back_once(self):
        order, app = f.Order(), object()
        order.changed(app, False, 0)
        order.changed("native", True, 10)
        self.assertIs(order.key(10.1), app)
        self.assertIs(order.back(), app)
        self.assertIsNone(order.back())

    def test_native_was_in_front_already(self):
        order = f.Order()
        order.changed(object(), False, 0)
        order.changed("native", True, 10)
        self.assertIsNone(order.key(20))

    def test_the_key_can_be_faster_than_the_window(self):
        order, app = f.Order(), object()
        order.changed(app, False, 0)
        self.assertIs(order.key(5), app)


class Window:
    fullscreen = False
    parent = None
    def __init__(self, app, title, active=False, minimized=False):
        self.app, self.title, self.active, self.minimized, self.done = app, title, active, minimized, []

    def activate(self):
        self.done.append("activate")

    def close(self):
        self.done.append("close")

    def minimize(self):
        self.done.append("hide")

    def zoom(self):
        self.done.append("zoom")

    def full(self):
        self.done.append("full")


class Outside(TestCase):
    """The windows of other apps, for the Dock and the overview."""
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.place = Path(folder.name)
        self.native, self.qemu, self.fox = Window("labwc", "Pacific-Native", True), Window("qemu", "FreeBSD\tTest\n"), Window("firefox", "News")
        self.list = mock.Mock(windows=[self.native, self.qemu, self.fox], front=self.native)
        self.outside = f.Outside(self.list, self.place)
        self.outside.launcher = lambda app, key: {"firefox": "Firefox"}.get(app)

    def rows(self):
        self.outside.tell()
        return [r.split("\t") for r in (self.place/"windows").read_text().splitlines()]

    def test_every_window_but_natives_own(self):
        rows = self.rows()
        self.assertEqual([(r[0], r[2], r[3]) for r in rows], [("1", "Qemu", "FreeBSD Test"), ("2", "Firefox", "News")])
        self.assertTrue(all(len(r) == 10 and len(r[1]) == 16 for r in rows))

    def test_generic_face_uses_app_id_and_never_the_document_title(self):
        self.qemu.app="org.example.Quartz"
        self.outside.generic.add(self.rows()[0][1])
        self.qemu.title="Document"
        self.qemu.fullscreen=True
        self.assertEqual(self.rows()[0][9:],["1","Quartz"])
        self.assertEqual(self.rows()[1][9:],["0"])
        self.qemu.app="Editor.exe"
        self.outside.program=lambda name:"Friendly name"
        self.assertEqual(self.rows()[0][-1],"Editor")

    def test_fullscreen_label_follows_the_client(self):
        self.assertEqual(self.rows()[0][9], "0")
        self.qemu.fullscreen = True
        self.assertEqual(self.rows()[0][9], "1")

    def test_the_last_used_stands_at_the_end_and_keeps_its_number(self):
        self.rows()
        self.list.front = self.qemu
        self.assertEqual([r[0] for r in self.rows()], ["2", "1"])
        self.list.windows.remove(self.fox)
        self.assertEqual([r[0] for r in self.rows()], ["1"])

    def test_an_app_in_a_window_server_of_its_own(self):
        self.list.windows.append(Window("labwc", "Pacific Exception · Steam"))
        self.assertEqual(self.rows()[-1][2], "Steam")

    def test_a_program_that_only_has_a_title(self):
        self.list.windows.append(Window("", "glxgears"))
        self.assertEqual(self.rows()[-1][2], "glxgears")

    def test_dialog_keeps_its_own_actions_but_shares_the_app(self):
        dialog = Window("", "Save changes?")
        dialog.parent = self.fox
        self.list.windows.append(dialog)
        before = self.rows()
        self.assertEqual(before[-1][1:3], before[-2][1:3])
        self.outside.act("close", [int(before[-1][0])])
        self.assertEqual((self.fox.done, dialog.done), ([], ["close"]))
        dialog.app = "independent"
        self.assertNotEqual(self.rows()[-1][1], before[-2][1])

    def test_a_windows_program_has_the_name_of_its_app(self):
        from host.apps import windows_service as w
        home = self.place/"home"
        shelf = w.Shelf(home)
        shelf.open()
        shelf.folder("0"*16).mkdir()
        shelf.save(w.App("0"*16, "Maker", [("My Tool", "C:\\Program Files\\Maker\\Tool.EXE")], ready=True))
        with mock.patch.object(f.Path, "home", return_value=home):
            self.assertEqual((self.outside.program("tool.exe"), self.outside.program("other.exe")), ("My Tool", "Other"))

    def test_the_screen_and_what_lies_where(self):
        self.list.windows += [Window("firefox", "News")]
        self.rows()
        places = "native 0 0 640 400\nwindow 5 6 70 80\tfirefox\tNews\npane 3\nwindow 1 2 30 40\tqemu\tFreeBSD Test \nwindow 9 9 9 9\tgone\tGone\n"

        def grim(args, **_):
            Path(args[-1]).write_bytes(b"P6\n64 40\n255\n"+bytes(64*40*3))
            self.assertIn("0,0 640x400", args)
        self.outside.round = 4
        (self.place/"shots/screen-4.ppm").write_bytes(b"old")
        done = []
        with mock.patch.object(f, "where", return_value=places), mock.patch.object(f.subprocess, "run", grim), \
                mock.patch.dict(os.environ, {"XDG_RUNTIME_DIR": str(self.place)}):
            self.outside.shoot(lambda do, *what: done.append((do, what)))
            for _ in range(200):
                if done:
                    break
                time.sleep(.01)
        done[0][0](*done[0][1])
        self.assertEqual((self.place/"screen").read_text().splitlines(),
                         ["5\tscreen-5.ppm\t64\t40", "native\t0\t0\t640\t400", "window\t2\t5\t6\t70\t80", "pane\t3", "window\t1\t1\t2\t30\t40"])
        self.assertEqual([p.name for p in (self.place/"shots").iterdir()], ["screen-5.ppm"])
        self.outside.seen()
        self.assertEqual(list((self.place/"shots").iterdir()), [])

    def test_show_close_and_native(self):
        self.rows()
        self.outside.act("show", [1])
        self.outside.act("close", [2])
        self.outside.act("close", [9])
        self.outside.native()
        self.assertEqual((self.qemu.done, self.fox.done, self.native.done), (["activate"], ["close"], ["activate"]))
        self.outside.act("hide", [2, 9, 1])
        self.outside.act("zoom", [1])
        self.outside.act("full", [1])
        self.assertEqual((self.qemu.done, self.fox.done), (["activate", "hide", "zoom", "full"], ["close", "hide"]))

    def test_pictures_are_gone_afterwards(self):
        self.rows()
        (self.place/"shots/1-1.png").write_bytes(b"x")
        self.outside.wanted = True
        self.outside.taken({self.qemu: ("1-1.png", 640, 400)})
        self.assertEqual(self.rows()[0][6:9], ["1-1.png", "640", "400"])
        self.outside.forget()
        self.assertEqual(self.rows()[0][6:9], ["", "0", "0"])
        self.assertEqual(list((self.place/"shots").iterdir()), [])
