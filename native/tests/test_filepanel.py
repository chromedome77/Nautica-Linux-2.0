import os
from pathlib import Path
import plistlib
import sys
import tempfile
from unittest import TestCase, mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import naut
from host.files import filepanel_service as f
from host.files import variants_service as v
from host.files.file_transfer import Exports


class Finder(TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.sharing = v.Controller(self.home, True)
        self.sharing.open(self.home)
        self.addCleanup(self.sharing.finish)
        self.root = self.sharing.own.root
        self.docs = self.root/"Documents"
        (self.docs/"Projects").mkdir(parents=True)
        (self.docs/"Photo.PNG").write_bytes(b"png")
        (self.docs/"Test #1.txt").write_text("Hello")
        (self.docs/"Test #2.txt").write_text("Another")
        (self.home/"Documents").mkdir()
        (self.home/"Documents/Share.txt").write_text("From Hybrid")
        self.hybrid = f.HYBRID+"/Documents"

    def panel(self, method="OpenFile", **options):
        panel = f.Panel(self.sharing,method,"",options)
        panel.show(panel.config["location"],panel.format)
        return panel

    def test_selection_filter_preview_and_choices(self):
        text = ("Text",[(0,"*.TXT")])
        images = ("Images",[(1,"image/*")])
        p = self.panel(multiple=True, filters=[images,text],current_filter=text,
                       choices=[("opt","_Extra",[],"false")])
        self.assertEqual([row["enabled"] for row in p.rows],[False,True,True,True])
        self.assertEqual(p.preview(2,self.home),dict(text="Hello"))
        for selection in ([],[0],[1],[2,0],[2,2],[-1],[4]):
            with self.assertRaises(ValueError):
                p.answer(selection,"",False,[1])
        result = p.answer([2,3],"",False,[1])
        self.assertEqual(result["uris"].unpack(),[(self.docs/name).as_uri() for name in ("Test #1.txt","Test #2.txt")])
        self.assertFalse(result["writable"].unpack())
        self.assertEqual(result["current_filter"].unpack(),text)
        self.assertEqual(result["choices"].unpack(),[("opt","true")])
        self.assertEqual([r["enabled"] for r in p.show("Documents",0)["rows"]],[True,True,False,False])
        self.assertEqual((self.home/p.preview(0,self.home)["image"]).read_bytes(),b"png")

    def test_folder_and_single_selection(self):
        with self.assertRaises(ValueError):
            self.panel().answer([2,3],"",False,[])
        p = self.panel(directory=True)
        for selection,expected in (([],self.docs),([1],self.docs/"Projects")):
            result = p.answer(selection,"",False,[])
            self.assertEqual(result["uris"].unpack(),[expected.as_uri()])
            self.assertFalse(result["writable"].unpack())
        with self.assertRaises(ValueError):
            p.answer([2],"",False,[])
        self.assertFalse(p.show("Pacific",0)["destination"])
        with self.assertRaises(ValueError):
            p.answer([],"",False,[])

    def test_permission_rechecked_after_listing_and_before_transfer(self):
        opts = dict(current_folder=os.fsencode(self.home/"Documents")+b"\0")
        self.assertEqual(self.panel(**opts).location,"Documents")
        self.sharing.allow("read")
        p = self.panel(**opts)
        self.assertEqual(p.location,self.hybrid)
        shared = self.home/"Documents/Share.txt"
        self.assertEqual(p.answer([0],"",False,[])["uris"].unpack(),[shared.as_uri()])
        exports = Exports(self.root,self.sharing)
        names = ["Documents/Test #1.txt",self.hybrid+"/Share.txt"]
        self.assertEqual(exports.offer(names,False),((self.docs/"Test #1.txt").as_uri()+"\r\n"+shared.as_uri()+"\r\n").encode())
        save = self.panel("SaveFile",**opts)
        with self.assertRaises(v.Problem):
            save.answer([],"New.txt",False,[])
        self.sharing.allow("write")
        self.assertEqual(save.answer([],"New.txt",False,[])["uris"].unpack(),[(shared.parent/"New.txt").as_uri()])
        self.sharing.allow("off")
        with self.assertRaises(v.Problem):
            p.answer([0],"",False,[])
        with self.assertRaises(v.Problem):
            p.preview(0,self.home)
        with self.assertRaises(v.Problem):
            exports.offer(names,False)

    def test_links_and_swapped_files(self):
        p = self.panel()
        old = self.docs/"Test #1.txt"
        old.unlink()
        old.symlink_to(self.home/"Documents/Share.txt")
        with self.assertRaises(OSError):
            p.answer([2],"",False,[])
        with self.assertRaises(PermissionError):
            self.panel("SaveFile").answer([],old.name,True,[])
        for path in ("Preferences","Documents/..","Documents/../Preferences","/etc","Pacific-Hybrid/.ssh"):
            self.assertEqual(p.show(path,0)["rows"],[])

    def test_overwrite_applies_to_exact_name_and_version(self):
        target = self.docs/"Test #1.txt"
        p = self.panel("SaveFile",current_file=os.fsencode(target)+b"\0")
        self.assertEqual(p.config["name"],target.name)
        for name in ("", "..", "x/y", ".hidden", "/tmp/test"):
            with self.assertRaises(ValueError):
                p.answer([],name,False,[])
        self.assertEqual(p.answer([],target.name,True,[]),dict(replace=target.name))
        target.write_text("Changed while the question was visible")
        self.assertEqual(p.answer([],target.name,True,[]),dict(replace=target.name))
        self.assertEqual(p.answer([],target.name,True,[])["uris"].unpack(),[target.as_uri()])
        self.assertEqual(target.read_text(),"Changed while the question was visible")

    def test_appkit_checks_replacement_after_adding_extension(self):
        p = self.panel("SaveFile",pacific_extension="txt")
        self.assertEqual(p.answer([],"Test #1",False,[]),dict(replace="Test #1.txt"))
        self.assertEqual(p.answer([],"Test #1",True,[])["uris"].unpack(),[(self.docs/"Test #1.txt").as_uri()])

    def test_batch_duplicates_and_traversal(self):
        for names in ([],[b"../x"],[b"/x"],[b".."]):
            with self.assertRaises(ValueError):
                self.panel("SaveFiles",files=names)
        p = self.panel("SaveFiles",files=[b"Test #1.txt\0"]*2)
        self.assertEqual(p.answer([],"",False,[])["uris"].unpack(),
                         [(self.docs/f"Test #1 ({n}).txt").as_uri() for n in (1,2)])

    def test_privacy_preferences_and_removable_drive(self):
        (self.root/"Preferences").mkdir()
        for domain, prefs in (("privacy",dict(hideRecents=True)),("finder",dict(sidebarItems=["Documents"])),("appearance",dict(dark=False))):
            (self.root/f"Preferences/org.pacific.{domain}.plist").write_bytes(plistlib.dumps(dict(version=1,values=prefs),fmt=plistlib.FMT_BINARY))
        usb = self.home/"Card"
        usb.mkdir()
        (usb/"one.txt").write_text("1")
        with mock.patch.object(f,"drives",return_value=[usb]) as drives:
            p = self.panel()
            self.assertFalse(p.config["recent"])
            self.assertFalse(p.config["dark"])
            self.assertEqual(p.config["favorites"],["Documents"])
            self.assertFalse(p.show("Recents",0)["rows"])
            p.show("External/Card",0)
            self.assertEqual(p.answer([0],"",False,[])["uris"].unpack(),[(usb/"one.txt").as_uri()])
            drives.return_value = []
            with self.assertRaises(v.Problem):
                p.answer([0],"",False,[])


class Requests(TestCase):
    """A private bus and a controllable stand-in for the sheet. No account services are contacted."""
    def setUp(self):
        import subprocess
        from host.core.isolation import stop
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        address = "unix:path="+tmp.name+"/bus"
        daemon = subprocess.Popen(["dbus-daemon","--session","--address="+address,"--print-address=1","--nofork"],
                                  stdout=subprocess.PIPE,stderr=subprocess.DEVNULL)
        self.addCleanup(daemon.stdout.close)
        self.addCleanup(stop,daemon)
        self.assertTrue(daemon.stdout.readline())
        self.enterContext(mock.patch.dict(os.environ,XDG_RUNTIME_DIR=tmp.name))
        self.owner = self.connect(address)
        self.owner.call_sync("org.freedesktop.DBus","/org/freedesktop/DBus","org.freedesktop.DBus","RequestName",
                             f.V("(su)",("org.freedesktop.portal.Desktop",4)),None,0,2000,None)
        sharing = v.Controller(self.root,False)
        docs = sharing.own.root/"Documents"
        docs.mkdir(parents=True)
        (docs/"one.txt").write_text("one")
        with mock.patch.dict(os.environ,WAYLAND_DISPLAY="existing-seat"), mock.patch.object(f,"display") as display:
            self.enterContext(f.backend(sharing,tmp.name))
            display.assert_not_called()
        self.client = self.connect("unix:path="+tmp.name+"/panel-bus")
        self.handle = f.PATH+"/request/example/one"
        self.args = f.V("(osssa{sv})",(self.handle,"test","","Choose",{}))

    def connect(self,address):
        flags = f.Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT|f.Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION
        bus = f.Gio.DBusConnection.new_for_address_sync(address,flags,None,None)
        self.addCleanup(bus.close_sync,None)
        return bus

    def ask(self):
        return self.client.call_sync(f.BUS,f.PATH,f.FACE,"OpenFile",self.args,None,0,5000,None).unpack()

    def test_cancel_and_approve(self):
        import json
        with mock.patch.object(f,"command") as render:
            for answer in ("cancel",dict(pick=[0],choices=[],replace=False,name="")):
                render.return_value = [sys.executable,"-I","-c",f"print({json.dumps(answer)!r})"]
                code, results = self.ask()
                if answer=="cancel":
                    self.assertEqual((code,results),(1,{}))
                else:
                    self.assertEqual((code,results),(0,dict(writable=False,uris=[(self.root/".local/share/pacific-native/Documents/one.txt").as_uri()])))

    def test_close_is_scoped_to_one_sender(self):
        from concurrent.futures import ThreadPoolExecutor
        from threading import Event
        started = Event()
        def render(*_):
            started.set()
            return [sys.executable,"-I","-c","import sys;sys.stdin.read()"]
        def close(client):
            client.call_sync(f.BUS,self.handle,"org.freedesktop.impl.portal.Request","Close",None,None,0,2000,None)
        with mock.patch.object(f,"command",render), ThreadPoolExecutor(1) as pool:
            result = pool.submit(self.ask)
            self.assertTrue(started.wait(3))
            with self.assertRaises(f.GLib.Error):
                close(self.owner)
            self.assertFalse(result.done())
            close(self.client)
            self.assertEqual(result.result(),(2,{}))
