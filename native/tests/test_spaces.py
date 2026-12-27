"""The spaces of outside apps: who gets which, what is shown, and that the walls hold. The last part needs a kernel and a bus that allow it."""
import json
import os
from pathlib import Path
import socket
import struct
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import naut             # noqa: F401  (loads the modules of the layers)
from host.apps import app_service as service, shared_apps, spaces
try:
    from gi.repository import Gio, GLib
    from host.apps import space_keys as keys
except ImportError:
    keys = None


def app(launcher, argv=("/usr/bin/true",), kinds=(), name=None, **more):
    return {"launcher": launcher, "name": name or launcher, "argv": list(argv), "kinds": list(kinds), "folder": "/", "spot": len(argv), "uri": True, "file": "", **more}


class Home(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home = Path(os.path.realpath(folder.name))/"ann"
        self.room = self.home/".local/share/pacific-spaces/room"
        self.room.mkdir(parents=True)

    def make(self, *names):
        for name in names:
            (self.home/name).mkdir(parents=True, exist_ok=True)


class Levels(Home):
    def usual(self, *args, **more):
        return spaces.usual(app(*args, **more), self.home)

    def test_what_the_launcher_says_decides(self):
        for level, argv, kinds in (("closed", "/usr/lib/firefox/firefox", ["Network", "WebBrowser"]), ("closed", "/usr/bin/signal-desktop", ["Network", "Chat"]),
                                   ("closed", "/usr/bin/tetris", ["Game"]), ("closed", "/usr/bin/unknown", []), ("files", "/usr/bin/gimp", ["Graphics"]),
                                   ("files", "/usr/bin/soffice", ["Office"]), ("full", "/usr/bin/foot", ["System", "TerminalEmulator"]),
                                   ("files", "/usr/lib/pacific-browser/PacificBrowser", ["WebBrowser"]), ("full", "/usr/bin/code", ["Development", "IDE"]), ("full", "/usr/bin/steam", ["Network", "Game"])):
            name = spaces.BROWSER if "Pacific" in argv else Path(argv).name
            self.assertEqual(self.usual(name, [argv], kinds), level, argv)

    def test_some_have_reasons_of_their_own(self):
        self.assertEqual(self.usual("org.x.Y", ["/usr/bin/flatpak", "run", "org.x.Y"], ["Network"]), "full")
        self.assertEqual(self.usual("local.pacific.Thing", ["/usr/bin/python3", "/usr/lib/pacific-shell/run.py"], ["Utility"]), "full")
        self.assertEqual(self.usual("claude-desktop", ["/usr/bin/claude-desktop"], ["Network"]), "full")
        self.assertEqual(self.usual("mine", [str(self.home/"Applications/Mine.app/Contents/Linux/Mine")], ["Network"]), "full")
        self.assertEqual(self.usual("thing", [str(self.home/"Applications/Thing.AppImage")], ["Network"]), "closed")
        self.assertEqual(self.usual("steam", ["/usr/bin/env", "A=1", "/usr/bin/steam"], ["Game"]), "full")

    def test_nobody_has_a_space_until_the_person_chooses_it(self):
        one = app("firefox", kinds=["WebBrowser"])
        self.assertIsNone(spaces.chosen(one, self.home))
        spaces.choose(self.home, one, "files")
        self.assertEqual(spaces.chosen(one, self.home), "files")
        self.assertEqual((self.home/".config/pacific-spaces.json").stat().st_mode & 0o777, 0o600)
        self.assertIsNone(spaces.chosen({**one, "argv": ["/usr/bin/other"]}, self.home), "another program behind the same launcher")
        spaces.choose(self.home, one, None)
        self.assertIsNone(spaces.chosen(one, self.home))
        for level in ("full", "everything"):
            self.assertRaises(ValueError, spaces.choose, self.home, one, level)
        self.assertRaises(ValueError, spaces.choose, self.home, app("foot", kinds=["TerminalEmulator"]), "closed")
        for text in ('{"firefox":"files","x":1}', '{"firefox":{"level":"full","command":["/usr/bin/true"]}}', '[]', ''):
            (self.home/".config/pacific-spaces.json").write_text(text)
            self.assertIsNone(spaces.chosen(one, self.home), text)


class Folders(Home):
    def test_an_app_gets_its_own_folders_only(self):
        self.make(".config/google-chrome", ".cache/google-chrome", ".config/chromium", ".config/mozilla", ".mozilla", ".ssh", ".gnupg", ".local/share/keyrings",
                  ".config/BraveSoftware", ".local/share/pacific-native", ".config/obsidian")
        own = lambda *a, **k: set(spaces.own(app(*a, **k), self.home))
        self.assertEqual(own("google-chrome", ["/usr/bin/google-chrome-stable"]), {".config/google-chrome", ".cache/google-chrome"})
        self.assertEqual(own("firefox"), {".mozilla", ".config/mozilla"})
        self.assertEqual(own("brave-browser", ["/usr/bin/brave"]), {".config/BraveSoftware"})
        self.assertEqual(own("obsidian"), {".config/obsidian"})
        for name in ("ssh", "gnupg", "keyrings", "pacific-native", "mozilla", "config", "local"):
            self.assertEqual(own(name), set(), name)

    def test_new_folders_move_to_their_usual_place(self):
        for name in (".config/thing", ".config/other", ".thing"):
            (self.room/name).mkdir(parents=True)
            (self.room/name/"a").touch()
        spaces.adopt(app("thing"), self.home, self.room)
        self.assertTrue((self.home/".config/thing/a").is_file() and (self.home/".thing/a").is_file())
        self.assertFalse((self.home/".config/other").exists())

    def test_links_in_the_private_home_lead_nowhere(self):
        self.make("Projects/share/thing", ".ssh", "Downloads")
        (self.home/"Projects/share/thing/a").touch()
        (self.room/".local").symlink_to(self.home/"Projects")
        (self.room/".config").symlink_to(self.home/".ssh")
        spaces.adopt(app("thing"), self.home, self.room)
        self.assertTrue((self.home/"Projects/share/thing/a").is_file())
        spaces.spot(self.room, ".config/thing")
        spaces.spot(self.room, ".config/flags.conf", file=True)
        self.assertEqual(list((self.home/".ssh").iterdir()), [])
        self.assertFalse((self.room/".config").is_symlink())
        self.assertRaises(spaces.Closed, spaces.spot, self.room, ".config/thing", True)

    def test_programs_in_the_home_folder_come_along(self):
        self.make("Applications", ".local/opt/thing/bin", ".local/bin")
        for name in ("Applications/Thing.AppImage", ".local/opt/thing/bin/run", ".local/bin/tool"):
            (self.home/name).touch()
            place = {".local/opt/thing/bin/run": ".local/opt/thing"}.get(name, name)
            self.assertEqual(spaces.program_places(app("thing", [str(self.home/name)]), self.home), [self.home/place])
        self.make(".ssh")
        (self.home/".ssh/key").touch()
        self.assertEqual(spaces.program_places(app("thing", ["/usr/bin/x", str(self.home/".ssh/key")]), self.home), [])

    def test_a_lock_of_a_space_that_ended_goes(self):
        self.make("profile")
        lock = self.home/"profile/SingletonLock"
        lock.symlink_to(spaces.HOST+"-3")
        spaces.stale(self.home/"profile")
        self.assertFalse(lock.is_symlink())
        lock.symlink_to(f"{os.uname().nodename}-{os.getpid()}")
        self.assertRaises(spaces.Closed, spaces.stale, self.home/"profile")
        lock.unlink()
        lock.symlink_to("another-computer-3")
        spaces.stale(self.home/"profile")
        self.assertTrue(lock.is_symlink())


class Launchers(Home):
    def test_words_go_where_the_launcher_has_them(self):
        self.assertEqual(spaces.place('/usr/bin/a --x "b c" %U --last'), (["/usr/bin/a", "--x", "b c", "--last"], 3, True))
        self.assertEqual(spaces.place("a %i %c %f"), (["a"], 1, False))
        self.assertEqual(spaces.place("a -- 100%%"), (["a", "--", "100%"], 3, False))
        self.assertEqual(spaces.words(app("a", ["a", "-x", "-y"], spot=2), ["f"]), ["a", "-x", "f", "-y"])

    def test_other_programs_come_through_the_space(self):
        file = self.home/"web.desktop"
        file.write_text("[Desktop Entry]\nType=Application\nName=Web\nExec=web %U\nTryExec=web\nMimeType=x-scheme-handler/https;\nDBusActivatable=true\nActions=new;\n"
                        "[Desktop Action new]\nName=New\nExec=web --new\n")
        with patch.object(spaces, "rooms", return_value=self.home/"run"):
            spaces.publish([app("web", ["/usr/bin/web"], ["WebBrowser"], file=str(file)), app("tool", kinds=["System"], file=str(file)), app("../evil", file=str(file))], {}, self.home)
            made = self.home/"run/launchers/applications"
            self.assertEqual([p.name for p in made.iterdir()], ["web.desktop"])
            text = (made/"web.desktop").read_text()
            self.assertEqual([l for l in text.splitlines() if l.startswith("Exec")], [f"Exec=/usr/bin/python3 -I -B {spaces.HERE}/naut.py {spaces.HERE}/host/apps/spaces.napp open web %U"])
            self.assertIn("x-scheme-handler/https", text)
            self.assertNotIn("Action", text)
            self.assertNotIn("DBusActivatable", text)
            web = app("web", ["/usr/bin/web"], ["WebBrowser"], file=str(file))
            self.assertEqual(spaces.listed("web")[0]["level"], "closed")
            spaces.choose(self.home, web, "files")
            self.assertEqual(spaces.publish([web], {}, self.home), ("web",))
            self.assertEqual(spaces.listed("web")[0]["level"], "files")
            self.assertEqual(spaces.publish([web], {}, self.home, {"web"}), ())           # trusted until logout
            self.assertEqual(list(made.iterdir()), [])

    def test_the_service_starts_it_there_and_never_quietly_without_walls(self):
        with patch.dict(os.environ, XDG_RUNTIME_DIR=str(self.home), WAYLAND_DISPLAY="w", PACIFIC_NATIVE_SEAT="1"), patch.object(service, "display", return_value="/w"), \
                patch.object(service, "interpreter", return_value="/python"), patch.object(service, "trusted", side_effect=str):
            shared = shared_apps.Shared("firefox", "Firefox", ("/usr/lib/firefox/firefox",), "/")
            args, _ = service.command(shared.key, Path("/x"), self.home, self.home, shared, space=("firefox",))
            self.assertEqual(args[1:], ["PACIFIC_SPACE_X11=0", "/python", "-I", "-B", *spaces.RUN, "open", "firefox"])
            args, _ = service.command(shared.key, Path("/x"), self.home, self.home, shared, True, space=("firefox", "https://a.b"))
            self.assertEqual(args[-8:], ["/python", "-I", "-B", *spaces.RUN, "open", "firefox", "https://a.b"])
            self.assertIn("PACIFIC_SPACE_X11=1", args)
            args, _ = service.command(shared.key, Path("/x"), self.home, self.home, shared)
            self.assertNotIn(spaces.RUN[1], args)


class Service(Home):
    """The way from the menu in Settings to a start. The modes of app_sandbox.napp stay what they are, and stay the usual ones."""
    def setUp(self):
        super().setUp()
        self.fox = shared_apps.Shared("firefox", "Firefox", ("/usr/bin/true",), "/")
        self.term = shared_apps.Shared("foot", "Foot", ("/usr/bin/false",), "/")
        listed = {"firefox": app("firefox", ["/usr/bin/true"], ["WebBrowser"]), "foot": app("foot", ["/usr/bin/false"], ["TerminalEmulator"])}
        for change in (patch.object(Path, "home", return_value=self.home), patch.object(service, "audit"), patch.object(service, "display", return_value="/w"),
                       patch.object(shared_apps, "scan", return_value={a.key: a for a in (self.fox, self.term)}), patch.object(spaces, "scan", return_value=listed),
                       patch.object(spaces, "rooms", return_value=self.home/"run"), patch.object(service, "raise_window"), patch.object(service, "stop"),
                       patch.dict(os.environ, XDG_RUNTIME_DIR=str(self.home), WAYLAND_DISPLAY="w", PACIFIC_NATIVE_SEAT="1", PACIFIC_TEST="0")):
            change.start()
            self.addCleanup(change.stop)
        self.controller = service.Controller()
        self.addCleanup(self.controller.close)
        self.ask("list")

    def ask(self, packet):
        return [r.split("\t") for r in self.controller.handle(packet.encode(), lambda: False).splitlines()]

    def modes(self):
        rows = self.ask("list")
        return {r[1]: r[2:] for r in rows if r[0] == "access"}, {r[1] for r in rows if r[0] == "space"}

    def change(self, key, mode):
        return self.ask(f"access {key}\t{self.modes()[0][key][1]}\t{mode}")[0][0]

    def start(self, packet):
        self.controller.next_launch = 0
        with patch.object(self.controller, "spawn") as spawn, patch.object(service.os, "geteuid", return_value=1000):
            spawn.return_value.poll.return_value = None
            result = self.ask(packet)[0][0]
        for _,folder in self.controller.children.values():folder.cleanup()
        self.controller.children.clear()
        return result, spawn.call_args.args[0] if spawn.called else None

    def test_isolated_stays_the_usual_mode(self):
        modes, offered = self.modes()
        self.assertEqual(modes.pop("browser")[0],"network")
        self.assertEqual({m[0] for m in modes.values()}, {"isolated"})
        self.assertIn(self.fox.key, offered)
        self.assertNotIn(self.term.key, offered)
        result, args = self.start("open "+self.fox.key)
        self.assertEqual((result, args[0]), ("started", str(service.HERE/"windowserver/labwc")))

    def test_a_space_is_kept_and_a_grant_goes_first(self):
        key = self.fox.key
        self.assertEqual(self.change(key, "closed"), "changed")
        self.assertEqual(self.modes()[0][key][0], "closed")
        self.assertEqual(self.controller.grants.spaces, ("firefox",))
        result, args = self.start("open "+key)
        self.assertEqual((result, args[-3:]), ("started", [spaces.RUN[1], "open", "firefox"]))
        self.assertEqual(self.change(key, "network"), "changed")
        self.assertEqual(self.modes()[0][key][0], "network")
        self.assertEqual(self.start("open "+key)[1][0], str(service.HERE/"windowserver/labwc"))
        self.controller.grants.allowed.clear()          # the logout
        self.assertEqual(self.modes()[0][key][0], "closed")
        self.assertEqual(self.change(key, "isolated"), "changed")
        self.assertEqual((self.modes()[0][key][0], spaces.choices(self.home), self.controller.grants.spaces), ("isolated", {}, ()))

    def test_isolated_browser_never_gets_a_networked_space(self):
        app=self.controller.spaces["firefox"]
        spaces.choose(self.home,app,"isolated")
        self.controller.publish()
        self.assertEqual(self.controller.grants.spaces,())
        published,env=spaces.listed("firefox")
        self.assertEqual(published["level"],"isolated")
        with self.assertRaises(spaces.Closed):
            spaces.start(published,env,self.home)

    def test_what_gets_no_space(self):
        self.assertEqual(self.change(self.term.key, "files"), "denied")
        self.assertEqual(self.modes()[0][self.term.key][0], "isolated")
        self.assertEqual(self.ask(f"access {self.fox.key}\twrong\tclosed")[0][0], "denied")
        self.assertEqual(self.modes()[0][self.fox.key][0], "isolated")
        self.change(self.fox.key, "closed")
        self.controller.copied = {self.fox.key}         # a copy of one of the person's own apps has another program
        self.assertEqual(self.controller.mode(self.fox.key, "x"), "isolated")

    def test_links_and_files_open_there_too(self):
        self.change(self.fox.key, "closed")
        answer = dict(id="firefox", name="Firefox", argv=["/usr/bin/true"], folder="/")
        with patch.object(self.controller, "catalogue", return_value=answer):
            result, args = self.start("link https://example.org/a")
        self.assertEqual((result, args[-3:]), ("refresh", ["open", "firefox", "https://example.org/a"]))

    def test_one_that_fails_says_so_and_gets_no_more_rights(self):
        self.change(self.fox.key, "closed")
        folder = tempfile.TemporaryDirectory()
        child = type("Child", (), {"returncode": 126, "poll": lambda self: 126})
        self.controller.children[self.fox.key] = child(), folder
        self.controller.started[self.fox.key] = service.time.monotonic(), None
        self.assertEqual(self.ask("timeout")[0][0], "isolation")
        self.assertEqual(self.modes()[0][self.fox.key][0], "closed")


@unittest.skipUnless(keys, "needs PyGObject")
class Keyring(unittest.TestCase):
    ROOT = "/org/freedesktop/secrets"

    def setUp(self):
        self.keys = keys.Keys("org.one.App", {"one", "app"}, owner=lambda: ":1.5")

    def call(self, path, face, verb, body=None):
        message = Gio.DBusMessage.new_method_call(keys.NAME, path, face, verb)
        if body:
            message.set_body(body)
        return self.keys.call(message)

    def search(self, words):
        message, what = self.call(self.ROOT, keys.SERVICE, "SearchItems", GLib.Variant("(a{ss})", (words,)))
        self.assertEqual(what, "items")
        return message.get_body().unpack()[0]

    def learn(self, what, body, sender=":1.5"):
        answer = Gio.DBusMessage.new()
        answer.set_message_type(Gio.DBusMessageType.METHOD_RETURN)
        answer.set_sender(sender)
        answer.set_body(body)
        self.keys.learn(what, answer)

    def test_a_search_names_the_app(self):
        self.assertEqual(self.search({"application": "one"}), {"application": "one"})
        self.assertEqual(self.search({"xdg:schema": "org.one.App.Password", "site": "x"}), {"xdg:schema": "org.one.App.Password", "site": "x"})
        for words in ({}, {"application": "signal"}, {"xdg:schema": "org.one.Apple"}, {"site": "bank"}, {keys.MARK: "signal"}):
            self.assertEqual(self.search(words)[keys.MARK], "org.one.App", words)

    def test_only_what_it_found_can_be_read(self):
        mine, other = self.ROOT+"/collection/login/1", self.ROOT+"/collection/login/2"
        get = lambda path: self.call(path, keys.ITEM, "GetSecret", GLib.Variant("(o)", ("/s",)))
        self.learn("items", GLib.Variant("(aoao)", ([mine], [])), sender=":1.66")       # not the keyring
        self.assertIsNone(get(mine))
        self.learn("items", GLib.Variant("(aoao)", ([mine], [])))
        self.assertTrue(get(mine))
        self.assertIsNone(get(other))
        many = lambda paths: self.call(self.ROOT, keys.SERVICE, "GetSecrets", GLib.Variant("(aoo)", (paths, "/s")))
        self.assertTrue(many([mine]))
        self.assertIsNone(many([mine, other]))
        name = lambda what: self.call(mine, keys.PROPERTIES, "Set", GLib.Variant("(ssv)", (keys.ITEM, what, GLib.Variant("s", "x"))))
        self.assertTrue(name("Label"))
        self.assertIsNone(name("Attributes"))
        self.assertTrue(self.call(mine, keys.ITEM, "Delete"))
        self.assertIsNone(get(mine))

    def test_new_ones_carry_the_name(self):
        secret = GLib.Variant("(oayays)", ("/s", b"", b"x", "text/plain"))
        words = {keys.ITEM+".Attributes": GLib.Variant("a{ss}", {"a": "b"}), keys.ITEM+".Label": GLib.Variant("s", "L")}
        body = GLib.Variant.new_tuple(GLib.Variant("a{sv}", words), secret, GLib.Variant("b", True))
        message, what = self.call(self.ROOT+"/collection/login", keys.COLLECTION, "CreateItem", body)
        self.assertEqual((what, message.get_body().unpack()[0][keys.ITEM+".Attributes"]), ("item", {"a": "b", keys.MARK: "org.one.App"}))

    def test_the_keyring_itself_is_out_of_reach(self):
        for path, face, verb in ((self.ROOT, keys.SERVICE, "Lock"), (self.ROOT, keys.SERVICE, "CreateCollection"), (self.ROOT, keys.SERVICE, "ChangeLock"),
                                 (self.ROOT+"/collection/login", keys.COLLECTION, "Delete"), (self.ROOT+"/collection/login/1", keys.ITEM, "Delete"),
                                 ("/org/freedesktop/secretsX", keys.SERVICE, "OpenSession"), (self.ROOT+"/a/b/c/d", keys.ITEM, "GetSecret")):
            self.assertIsNone(self.call(path, face, verb), verb)

    def test_the_size_of_a_message(self):
        message = Gio.DBusMessage.new_method_call(keys.NAME, self.ROOT, keys.SERVICE, "ReadAlias")
        message.set_body(GLib.Variant("(s)", ("default",)))
        message.set_serial(1)
        blob = message.to_blob(keys.CAPABLE)
        self.assertEqual(keys.length(blob[:16]), len(blob))
        self.assertIn(self.ROOT.encode(), keys.header(blob))
        self.assertRaises(keys.Broken, keys.length, b"x"*16)
        self.assertRaises(keys.Broken, keys.length, b"l\1\0\1"+struct.pack("<III", 2**31, 1, 0))


PROBE = """import json,os,socket,sys
found={}
for name in NAMES:
    try: found[name]=open(name).read()
    except OSError: found[name]=None
s=socket.socket(socket.AF_UNIX)
try: s.connect("\\0pacific-space-test"); found["abstract"]=True
except OSError: found["abstract"]=False
found["seen"]=sorted(os.listdir(os.path.expanduser("~"))); found["processes"]=sum(p.isdigit() for p in os.listdir("/proc"))
open(NAMES[0]+".found","w").write(json.dumps(found))"""


def possible():
    try:
        return subprocess.run(["bwrap", "--unshare-user", "--unshare-pid", "--ro-bind", "/", "/", "--proc", "/proc", "/usr/bin/true"], capture_output=True, timeout=10).returncode == 0 \
            and Path("/usr/bin/xdg-dbus-proxy").exists() and Path(f"/run/user/{os.getuid()}").is_dir()
    except OSError:
        return False


@unittest.skipUnless(keys and possible(), "needs bubblewrap, xdg-dbus-proxy and a runtime folder")
class Walls(Home):
    """A real start with a real sandbox. Only the window server isn't there."""
    def setUp(self):
        super().setUp()
        runtime = tempfile.TemporaryDirectory(dir=f"/run/user/{os.getuid()}")
        self.addCleanup(runtime.cleanup)
        self.address = "unix:path="+runtime.name+"/bus"
        daemon = subprocess.Popen(["dbus-daemon", "--session", "--address="+self.address, "--nofork", "--nopidfile", "--print-address"], stdout=subprocess.PIPE)
        self.addCleanup(daemon.stdout.close)
        self.addCleanup(daemon.wait)
        self.addCleanup(daemon.kill)
        daemon.stdout.readline()
        self.env = {"PATH": "/usr/bin", "XDG_RUNTIME_DIR": runtime.name, "WAYLAND_DISPLAY": "none", "DBUS_SESSION_BUS_ADDRESS": self.address, "FOREIGN": "1"}
        self.make("Downloads", "Documents", ".ssh", ".config/probe", ".config/other")
        for name in ("Downloads/a", "Documents/a", ".ssh/a", ".config/probe/a", ".config/other/a"):
            (self.home/name).write_text(name)
        for target, value in (("rooms", Path(runtime.name)/"spaces"), ("documents", None)):
            change = patch.object(spaces, target, return_value=value)
            change.start()
            self.addCleanup(change.stop)

    def run_probe(self, level):
        names = [str(self.home/n) for n in ("Downloads/a", "Documents/a", ".ssh/a", ".config/probe/a", ".config/other/a")]
        one = app("probe", ["/usr/bin/python3", "-c", f"NAMES={names!r}\n"+PROBE], ["Office"], level=level)
        with patch.object(spaces, "screen", return_value=None), socket.socket(socket.AF_UNIX) as outside:
            outside.bind("\0pacific-space-test")
            outside.listen()
            self.assertEqual(spaces.start(one, self.env, self.home), 0)
        found = json.loads((self.home/"Downloads/a.found").read_text())
        return [bool(found[n]) for n in names], found

    def test_closed(self):
        seen, found = self.run_probe("closed")
        self.assertEqual(seen, [True, False, False, True, False])
        self.assertFalse(found["abstract"])
        self.assertLess(found["processes"], 5)
        self.assertEqual(found["seen"], [".config", "Downloads"])

    def test_files(self):
        self.assertEqual(self.run_probe("files")[0], [True, True, False, True, False])


if __name__ == "__main__":
    unittest.main()
