"""Copies of the person's own Hybrid apps. All apps and homes here are invented."""
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.apps import app_service as service
from host.apps import own_apps
from host.apps.shared_apps import Shared


class Copies(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)/"home"
        self.bundle = self.home/"Applications/Games/My Game.app"
        for name, text, mode in (("MacOS/My Game","#!/bin/sh\necho one\n",0o755),("Resources/main.py","1",0o644),("Resources/__pycache__/main.pyc","x",0o644)):
            path = self.bundle/"Contents"/name
            path.parent.mkdir(parents=True,exist_ok=True)
            path.write_text(text)
            path.chmod(mode)
        for path in [self.home/"Applications",*(self.home/"Applications").rglob("*")]:
            if path.is_dir():
                path.chmod(0o755)
        self.app = self.shared("games.me.Game",str(self.bundle))
        self.icon = Path(temp.name)/"icon.png"
        self.icon.write_bytes(b"\x89PNG")

    def shared(self, launcher, path, name="My Game"):
        return Shared(launcher,name,("/usr/bin/pacific","open",path),str(self.home))

    def test_only_own_standalone_apps(self):
        self.assertEqual(own_apps.source(self.home,self.app),(self.bundle,"Contents/MacOS/My Game"))
        for launcher in ("local.app.OpenNative","local.pacific.Adaptive","org.pacific.Browser","local.swift.CitrixDesk","../up",".hidden"):
            self.assertIsNone(own_apps.source(self.home,self.shared(launcher,str(self.bundle))),launcher)
        for path in ("/usr/lib/Other.app",str(self.home/"Applications/../Elsewhere/My Game.app"),str(self.home/"Downloads/My Game.app")):
            self.assertIsNone(own_apps.source(self.home,self.shared("games.me.Game",path)),path)
        for argv in (("/usr/bin/steam",),("/usr/bin/python3","-I","/usr/lib/pacific-shell/run.py"),("/usr/bin/pacific","open",str(self.bundle),"more")):
            self.assertIsNone(own_apps.source(self.home,Shared("x","X",argv,"/")),argv)

    def test_a_swift_program(self):
        folder = self.home/".local/lib/my-tool"
        folder.mkdir(parents=True)
        def app(launcher, native=True, path=folder/"Tool"):
            return own_apps.source(self.home,Shared(launcher,"Tool",(str(path),),"/",native=native))
        self.assertEqual(app("local.swift.Tool"),(folder,"Tool"))
        self.assertIsNone(app("local.swift.Tool",native=False))
        self.assertIsNone(app("local.pacific.SoftwareUpdate"))
        self.assertIsNone(app("local.swift.Tool",path=self.home/".local/bin/Tool"))

    def test_the_copy_stands_alone(self):
        own_apps.copy(self.home,self.app,self.icon)
        place = own_apps.store(self.home)/"games.me.Game"
        (self.bundle/"Contents/MacOS/My Game").unlink()
        copy = own_apps.copies(self.home)["games.me.Game"]
        self.assertEqual((copy.name,copy.key),("My Game",self.app.key))
        self.assertTrue(copy.argv[0].startswith(str(place)) and os.access(copy.argv[0],os.X_OK))
        self.assertEqual((place/"icon.png").read_bytes(),b"\x89PNG")
        self.assertEqual(list(place.rglob("__pycache__")),[])
        self.assertNotIn(".local/share/pacific-native/",str(place))
        self.assertEqual(place.stat().st_mode & 0o077,0)

    def test_copied_again(self):
        own_apps.copy(self.home,self.app)
        (self.bundle/"Contents/Resources/main.py").write_text("2")
        own_apps.copy(self.home,self.app)
        place = own_apps.store(self.home)
        self.assertEqual((place/"games.me.Game/files/My Game.app/Contents/Resources/main.py").read_text(),"2")
        self.assertEqual([p.name for p in place.iterdir()],["games.me.Game"])

    def test_links_and_open_files_are_refused(self):
        extra = self.bundle/"Contents/Resources/extra"
        extra.symlink_to("/etc/passwd")
        with self.assertRaises(PermissionError):
            own_apps.copy(self.home,self.app)
        extra.unlink(); extra.write_text(""); extra.chmod(0o666)
        with self.assertRaises(PermissionError):
            own_apps.copy(self.home,self.app)
        self.assertEqual(own_apps.copies(self.home),{})

    def test_a_damaged_copy_is_not_listed(self):
        own_apps.copy(self.home,self.app)
        note = own_apps.store(self.home)/"games.me.Game/app.json"
        for text in ("","[]","{}",'{"name":"A","start":"../../../../../../bin/sh","tool":false,"swift":false}','{"name":"A\\tb","start":"My Game.app/Contents/MacOS/My Game","tool":false,"swift":false}'):
            note.write_text(text)
            self.assertEqual(own_apps.copies(self.home),{},text)

    def test_package_listing(self):
        import plistlib
        path=str(self.bundle.relative_to(self.home))
        info=self.bundle/"Contents/Info.plist"
        info.write_bytes(plistlib.dumps(dict(CFBundleIdentifier="test.Game",Secret="hidden")))
        listing=own_apps.package_items(self.home,path,"Contents")
        self.assertIn("bundleField\tCFBundleIdentifier\ttest.Game",listing)
        self.assertNotIn("hidden",listing)
        info.write_bytes(b'<?xml version="1.0"?><plist><dict>')
        self.assertNotIn("bundleField",own_apps.package_items(self.home,path,"Contents"))
        info.write_bytes(b'<?xml version="1.0"?><plist><date>bad</date></plist>')
        self.assertNotIn("bundleField",own_apps.package_items(self.home,path,"Contents"))
        info.unlink()
        info.symlink_to(self.home)
        self.assertNotIn("bundleField",own_apps.package_items(self.home,path,"Contents"))
        with self.assertRaises(ValueError):own_apps.package_items(self.home,path,"a/"*33+"b")
        for n in range(1001):(self.bundle/str(n)).touch()
        self.assertIn("packageLimit",own_apps.package_items(self.home,path,""))

    def test_terminal_bundle_requires_a_current_launcher_and_never_runs_it(self):
        with patch.object(Path,"home",return_value=self.home),patch.object(service,"audit"), \
                patch.object(service.shared_apps,"scan",return_value={self.app.key:self.app}):
            c=service.Controller()
            c.look()
            key=self.app.key
            self.assertIn("bundleOffer\t"+key,c.status("refresh"))
            def drop(stamp):
                return c.handle(f"bundle {key}\t{stamp}\t38".encode(),lambda:False).splitlines()[0]
            stamp=c.spec(key,self.app)[1]
            self.assertEqual(drop(stamp),"bundle\t38\tApplications/Games/My Game.app")
            def browse(level,identity=stamp):
                return c.handle(f"bundle {key}\t{identity}\t39\t{level}".encode(),lambda:False)
            self.assertIn("member\tfolder\t",browse(""))
            self.assertIn("\tmain.py\n",browse("Contents/Resources"))
            self.assertTrue(browse("Contents","stale").startswith("bundleMissing"))
            (self.bundle/"jump").symlink_to(self.home)
            for level in ("..","/","Contents/..","jump","Contents/MacOS/My Game"):
                self.assertTrue(browse(level).startswith("bundleMissing"),level)
            (self.bundle/"jump").unlink()
            self.assertEqual(drop("old"),"bundleMissing")
            own_apps.copy(self.home,self.app)
            self.assertEqual(drop(stamp),"bundleMissing")
            self.assertEqual(drop(c.spec(key,c.shared[key])[1]),"bundle\t38\t.local/share/pacific-native-apps/games.me.Game/files/My Game.app")
            self.assertFalse(c.children)
            self.assertFalse(c.grants.allowed)
            other=self.bundle.with_name("Renamed.app")
            self.bundle.rename(other)
            self.bundle.symlink_to(other)
            c.copied.clear()
            with patch.object(own_apps,"copies",return_value={}):
                self.assertEqual(drop(stamp),"bundleMissing")
                self.bundle.unlink()
                self.assertEqual(drop(stamp),"bundleMissing")

    def test_through_the_service(self):
        channel = self.home.parent/"channel"
        channel.mkdir()
        other = Shared("one.Garden","Garden",("/usr/bin/true",),"/")
        with patch.object(Path,"home",return_value=self.home), patch.object(service,"audit"), \
                patch.object(service.shared_apps,"scan",return_value={a.key:a for a in (self.app,other)}):
            c = service.Controller()
            c.open(channel)
            def ask(packet):
                rows = [r.split("\t") for r in c.handle(packet.encode(),lambda:False).splitlines()]
                self.assertTrue(any(r[0]=="access" and len(r)==4 for r in rows[1:]))
                self.assertEqual([r for r in rows if r[0]=="webBrowser"],[["webBrowser","browser"]])
                rows=[r for r in rows if r[0] not in ("access","space","webBrowser","bundleOffer","directGPU","graphics","program","automaticGPU","shareClipboard","permission","busyApp","pages","trustedGPU")]
                self.assertTrue(all(len(r) == 8 for r in rows[1:]))
                return rows[0][0],{r[0]:r[6] for r in rows[1:]}
            self.assertEqual({k:v for k,v in ask("list")[1].items() if v},{self.app.key:"original"})
            self.assertEqual(ask("copy "+other.key)[0],"uncopied")
            self.assertEqual(ask("drop "+self.app.key)[0],"uncopied")
            self.assertEqual(ask("copy steam")[0],"uncopied")
            result, own = ask("copy "+self.app.key)
            self.assertEqual((result,own[self.app.key]),("copied","both"))
            self.assertIn("pacific-native-apps",c.shared[self.app.key].argv[0])
            with patch.object(own_apps,"output") as trash:
                self.assertEqual(ask("drop "+self.app.key)[0],"removed")
                self.assertEqual(trash.call_args.args[0][:2],["/usr/bin/gio","trash"])


if __name__ == "__main__":
    unittest.main()
