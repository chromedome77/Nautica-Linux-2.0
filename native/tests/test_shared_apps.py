"""Hybrid's apps in Native. The launchers here are invented, in a temporary home, and none is started but /usr/bin/true-like ones."""
import os
from pathlib import Path
import subprocess
import shlex
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.apps import app_service as service
from host.apps import shared_apps



class Rules(unittest.TestCase):
    def test_process_for_a_missing_icon(self):
        def process(*args):
            return shared_apps.Shared("one.Tool","Tool",args,"/").icon_name
        self.assertEqual(process("/usr/bin/quartz","--quiet"),"quartz")
        self.assertEqual(process("/usr/bin/python3","/opt/weather/main.py"),"weather")
        self.assertEqual(process("/usr/bin/bash","-c","ignored"),"Tool")

    def test_words(self):
        self.assertEqual(shared_apps.words('one "two three" %U --at=%f 100%% %i'),["one","two three","--at=","100%"])
        self.assertEqual(shared_apps.words("a;b $(c) `d`"),["a;b","$(c)","`d`"])        # never a shell
        for bad in ("","%U",'"open','"" x',"a 'b\nc'"):
            with self.assertRaises(ValueError):
                shared_apps.words(bad)

    def test_offered(self):
        for name, argv in (("steam",["steam"]),("local.pacific.Finder",["x"]),("local.pacific.Native.GNOME",["x"]),("x",["/home/a/.local/bin/pacific-native","window"]),
                           ("x",["/a/native/start.py","icons"]),("x",["labwc","--exit"]),("x",["foot","--server"]),("x",["/usr/bin/gtklock","-d"])):
            self.assertFalse(shared_apps.offered(name,argv),name)
        self.assertFalse(shared_apps.offered("x",["htop"],True))
        self.assertTrue(shared_apps.offered("Game",["steam","steam://rungameid/1"]))
        self.assertTrue(shared_apps.offered("x",["foot"]))

    def test_answers_from_the_helper(self):
        good = '{"launcher":"a","name":"A","argv":["/bin/a"],"folder":"/"}'
        self.assertEqual([a.name for a in shared_apps.read(good.encode()).values()],["A"])
        for bad in ('{"launcher":"a","name":"A\\tyes","argv":["/bin/a"],"folder":"/"}','{"launcher":"a","name":"","argv":["/bin/a"],"folder":"/"}',
                    '{"launcher":"a","name":"A","argv":["a"],"folder":"/"}','{"launcher":"a","name":"A","argv":[],"folder":"/"}',
                    '{"launcher":"a","name":"A","argv":["/bin/a",1],"folder":"/"}'):
            self.assertEqual(shared_apps.read(bad.encode()),{})

    def test_keywords(self):
        self.assertEqual(shared_apps.keywords(["Mail\tx","\n","ZIP files"]),"mail x zip files")
        self.assertLessEqual(len(shared_apps.keywords(["ü"*900]).encode()),600)
        row = '{"launcher":"a","name":"A","argv":["/bin/a"],"folder":"/","words":%s}'
        self.assertEqual([a.words for a in shared_apps.read((row % '"mail zip"').encode()).values()],["mail zip"])
        for bad in ('"mail\\tzip"','"a\\nb"','["a"]','1'):
            self.assertEqual(shared_apps.read((row % bad).encode()),{},bad)

    def test_stay_waits_for_what_was_left_behind(self):
        with tempfile.TemporaryDirectory() as folder:
            subprocess.run([sys.executable,"-I",shared_apps.__file__,"stay",folder,"/bin/sh","-c","(sleep .4; touch late) & exit 0"],timeout=5,check=True)
            self.assertTrue(Path(folder,"late").exists())


class Service(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.home, self.channel, runtime = self.root/"home", self.root/"channel", self.root/"run"
        self.launchers = self.home/".local/share/applications"
        self.launchers.mkdir(parents=True); self.channel.mkdir(); runtime.mkdir()
        self.write("one.Garden",Name="Garden\tyes",Exec='/usr/bin/true --file=%f "two words" %U',Icon="../../../etc/passwd",Keywords="Plants;Tab\there;")
        self.write("one.Shell",Name="Shell; rm",Exec="/usr/bin/true ; touch /tmp/x")
        self.write("one.Top",Name="Top",Exec="/usr/bin/true",Terminal="true")
        self.write("one.Hidden",Name="Hidden",Exec="/usr/bin/true",NoDisplay="true")
        self.write("one.Gone",Name="Gone",Exec="/nowhere/at-all")
        self.write("one.Damaged",Name="Damaged",Exec='/usr/bin/true "open')
        self.write("steam",Name="Another Steam",Exec="/usr/bin/true")
        (self.root/"none").mkdir()
        for part in ("icons","mime","glycin-loaders"):                  # pictures, but no launchers of this computer
            (self.root/"none"/part).symlink_to("/usr/share/"+part)
        for mock in (patch.object(service,"audit"),patch.object(service,"fill_screen"),patch.object(service,"display",return_value="/private/wayland"),
                     patch.dict(os.environ,HOME=str(self.home),XDG_DATA_DIRS=str(self.root/"none"),XDG_RUNTIME_DIR=str(runtime),PACIFIC_TEST="0")):
            mock.start()
            self.addCleanup(mock.stop)
        self.controller = service.Controller()
        self.controller.open(self.channel)
        self.addCleanup(self.controller.close)

    def write(self, name, **values):
        (self.launchers/(name+".desktop")).write_text("[Desktop Entry]\nType=Application\n"+"".join(f"{k}={v}\n" for k,v in values.items()))

    def ask(self, packet):
        rows = [r.split("\t") for r in self.controller.handle(packet.encode(),lambda:False).splitlines()]
        return rows[0], {r[1]:r for r in rows[1:] if r[3:4] == ["Hybrid"]}

    def test_only_placeholders_get_a_process_name(self):
        self.write("one.Image",Name="Image",Exec="/usr/bin/true",Icon=str(Path(__file__).resolve().parents[1]/"icons/terminal.svg"))
        _, apps = self.ask("list")
        self.assertEqual(apps["Shell; rm"][8:],["true"])
        self.assertEqual(apps["Garden yes"][8:],["true"])
        self.assertEqual(apps["Image"][8:],[])
        self.controller.look()
        self.assertIn(apps["Shell; rm"][0],self.controller.generic)

    def test_new_launchers_appear_by_themselves(self):
        self.assertIsNone(self.controller.handle(b"timeout",lambda:False))      # nobody asked for the list yet
        self.ask("list")
        self.assertIsNone(self.controller.handle(b"timeout",lambda:False))
        self.assertEqual(self.controller.timeout(),5)
        self.write("one.New",Name="New",Exec="/usr/bin/true")
        self.assertIsNone(self.controller.handle(b"timeout",lambda:False))      # still being written, perhaps
        os.utime(self.launchers,(1,1))
        first, apps = self.ask("timeout")
        self.assertEqual((first,"New" in apps),(["refresh"],True))
        self.assertIsNone(self.controller.handle(b"timeout",lambda:False))

    def test_the_whole_way(self):
        _, apps = self.ask("list")
        self.assertEqual(sorted(apps),["Garden yes","Shell; rm"])
        key = apps["Garden yes"][0]
        self.assertEqual(apps["Garden yes"][2],"yes")
        self.assertEqual((apps["Garden yes"][7],apps["Shell; rm"][7]),("plants tab here",""))
        self.assertRegex(key,"^shared-[0-9a-f]{16}$")
        self.assertEqual({p.name for p in (self.channel/"icons").iterdir()},{a[0]+".png" for a in apps.values()})
        self.assertTrue((self.channel/"icons"/(key+".png")).read_bytes().startswith(b"\x89PNG"))
        for bad in ("open shared-0000000000000000","open one.Garden","open "+key+" x","allow "+key):
            self.assertEqual(self.ask(bad)[0][0],"denied")
        _,stamp=self.controller.spec(key,self.controller.shared[key])
        self.controller.grants.change(key,stamp,stamp,"account")
        with patch.object(service.subprocess,"Popen") as spawn:
            spawn.return_value.poll.return_value = None
            with patch.object(shared_apps,"scan",return_value=self.controller.shared), patch.object(service,"stop"):
                self.assertEqual(self.ask("open "+key)[0][0],"started")
                args, more = spawn.call_args
                self.controller.close()
        self.assertIn("stay "+str(self.home)+" /usr/bin/true --file= 'two words'",shlex.join(args[0]))
        self.assertIn("DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/"," ".join(args[0]))
        self.assertEqual((more["env"]["XDG_CURRENT_DESKTOP"],more["env"]["WAYLAND_DISPLAY"]),("Pacific:wlroots","/private/wayland"))
        # What the launcher says now counts, not what it said when the list was made. A removed one doesn't open.
        with patch.object(self.controller,"spawn") as spawn, patch.object(service,"stop"):
            spawn.return_value.poll.return_value = None
            self.controller.next_launch = 0
            self.controller.grants.change(key,stamp,stamp,"account")
            self.write("one.Garden",Name="Garden\tyes",Exec="/usr/bin/false")
            self.assertEqual(self.ask("open "+key)[0][0],"started")
            import json
            args,_,runtime=spawn.call_args.args
            self.assertEqual(args[0],str(service.HERE/"windowserver/labwc"))
            self.assertEqual(json.loads((runtime/"plan.json").read_text())["args"],["/usr/bin/false"])
            self.controller.close()
            self.controller.next_launch = 0
            spawn.reset_mock()
            (self.launchers/"one.Garden.desktop").unlink()
            self.assertEqual(self.ask("open "+key)[0][0],"denied")
            spawn.assert_not_called()


@unittest.skipUnless(Path("/usr/share/icons/hicolor").is_dir(),"needs icons")
class Icons(unittest.TestCase):
    def test_tern_desktop_icon(self):
        import hashlib
        from host.media import app_icons
        with tempfile.TemporaryDirectory() as tmp:
            compass = Path(tmp)/"tern.png"
            stock = b"stock letter"
            with patch.object(app_icons,"COMPASS",compass), patch.object(app_icons,"TERN_TILE",hashlib.sha256(stock).hexdigest()):
                for name in ("Tern","Tern WebKit"):
                    path = Path(tmp)/(name+".app")/"Contents/Resources/AppIcon.png"
                    self.assertEqual(app_icons.desktop_icon(path,stock),stock)
                    compass.write_bytes(b"compass")
                    self.assertEqual(app_icons.desktop_icon(path,stock),b"compass")
                    self.assertEqual(app_icons.desktop_icon(path,b"custom"),b"custom")
                    self.assertEqual(app_icons.desktop_icon(path.with_name("Other.png"),stock),stock)
                    self.assertEqual(app_icons.desktop_icon(Path(tmp)/"Other.app/Contents/Resources/AppIcon.png",stock),stock)
                    compass.unlink()

    def test_an_app_shows_its_own_artwork(self):
        """Not that of the account's icon theme, which may draw every app as the same plain sign."""
        import gi
        gi.require_version("Gtk","3.0")
        gi.require_version("GdkPixbuf","2.0")
        from gi.repository import GdkPixbuf, Gio, GLib, Gtk
        with tempfile.TemporaryDirectory() as root:
            for theme, colour in (("hicolor",0xff0000ff),("Plain",0x0000ffff)):
                folder = Path(root)/"icons"/theme/"96x96/apps"
                folder.mkdir(parents=True)
                (folder.parents[1]/"index.theme").write_text(f"[Icon Theme]\nName={theme}\nDirectories=96x96/apps\n[96x96/apps]\nSize=96\nType=Fixed\n")
                for name in ("own-artwork","only-plain") if theme == "Plain" else ("own-artwork",):
                    picture = GdkPixbuf.Pixbuf.new(GdkPixbuf.Colorspace.RGB,True,8,96,96)
                    picture.fill(colour)
                    picture.savev(str(folder/(name+".png")),"png",[],[])
            plain = Gtk.IconTheme.new()
            plain.set_custom_theme("Plain")
            plain.prepend_search_path(root+"/icons")
            make = Gtk.IconTheme.new
            def new():
                theme = make()
                theme.prepend_search_path(root+"/icons")
                return theme
            with patch.object(Gtk.IconTheme,"new",new), patch.object(Gtk.IconTheme,"get_default",lambda:plain):
                find = shared_apps.originals(Gtk,Gio,GLib)
                first = lambda name:tuple(find(Gio.ThemedIcon.new(name)).get_pixels()[:3])
                self.assertEqual(first("own-artwork"),(255,0,0))
                self.assertEqual(first("only-plain"),(0,0,255))         # better than nothing
                self.assertIsNone(find(Gio.ThemedIcon.new("nobody-has-this-icon")))
                self.assertIsNone(find(None))
                icon = Gio.ThemedIcon.new("empty")
                with patch.object(Gio.ThemedIcon,"get_names",return_value=[]):
                    self.assertIsNone(find(icon))


if __name__ == "__main__":
    unittest.main()
