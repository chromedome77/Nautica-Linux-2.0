"""Use real desktop registration in an isolated account. No graphical app is started."""
from pathlib import Path
import os
import plistlib
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.apps import app_service
from host.files import variants_service


class Defaults(unittest.TestCase):
    def setUp(self):
        self.home = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.apps = self.home/".local/share/applications"
        self.apps.mkdir(parents=True)
        self.handlers = self.home/"Library/Preferences/org.pacific.LaunchServices.plist"
        self.config = self.home/".config/pacific-mimeapps.list"
        self.config.parent.mkdir()
        self.config.write_text("# keep\n[Default Applications]\ntext/csv=sheet.desktop\n")
        data = self.home/"data"
        data.mkdir()
        (data/"mime").symlink_to("/usr/share/mime")
        registry = {
            "browser":"x-scheme-handler/http x-scheme-handler/https text/html",
            "mail":"x-scheme-handler/mailto",
            "folder":"inode/directory",
            "viewer":"text/plain text/markdown image/png image/jpeg application/pdf audio/mpeg video/mp4 application/zip",
            "other":"application/pdf image/png",
            "terminal":"application/pdf","wine":"application/pdf","partial":"x-scheme-handler/https",
        }
        cache = {}
        for key,kinds in registry.items():
            name = key+".desktop"
            flags = "Categories=FileManager;\n" if key=="folder" else "Terminal=true\n" if key=="terminal" else ""
            types = ";".join(kinds.split())
            (self.apps/name).write_text(f"[Desktop Entry]\nType=Application\nName={key}\nExec=/usr/bin/true %U\nMimeType={types};\n"+flags)
            for kind in kinds.split():
                cache[kind] = cache.get(kind,"")+name+";"
        (self.apps/"mimeinfo.cache").write_text("[MIME Cache]\n"+"".join(f"{k}={v}\n" for k,v in cache.items()))
        self.enterContext(patch.dict(os.environ,HOME=str(self.home),PACIFIC_TEST="0",XDG_RUNTIME_DIR=str(self.home),XDG_DATA_DIRS=str(data)))
        self.enterContext(patch.object(app_service,"display",return_value="/test/display"))
        self.controller = app_service.Controller()
        self.spawn = self.enterContext(patch.object(self.controller,"target",return_value=None))
        self.docs = self.home/".local/share/pacific-native/Documents"
        self.docs.mkdir(parents=True)

    def ask(self,packet):
        self.controller.next_launch = 0
        return self.controller.handle(packet.encode(),lambda:False).splitlines()

    def choose(self,key,app):
        value = key+"\t"+app+".desktop"
        rows = self.ask("default "+value)
        self.assertEqual(rows[0],"defaults\t"+value)
        self.assertIn("category\t"+value+"\tsingle\t1",rows)

    def test_choices_and_reopening(self):
        rows = self.ask("defaults")
        self.assertEqual(len([r for r in rows if r.startswith("category\t")]),9)
        self.assertIn("choice\ttext\tviewer.desktop\tviewer\ttxt|md|markdown",rows)
        self.assertIn("choice\timages\tviewer.desktop\tviewer\tpng|jpg|jpeg",rows)
        self.assertIn("choice\timages\tother.desktop\tother\tpng",rows)
        self.assertIn("choice\tmusic\tviewer.desktop\tviewer\tmp3",rows)
        self.assertIn("choice\tvideo\tviewer.desktop\tviewer\tmp4|m4v",rows)
        for key in ("text","music","video","images","archives","pdf"):
            self.choose(key,"viewer")
        self.choose("pdf","other")
        self.assertIn("category\tpdf\tother.desktop\tsingle\t1",self.ask("defaults"))
        pdf = self.docs/"A file.pdf"
        pdf.write_bytes(b"%PDF-1.4")
        self.assertIn("opener\tother.desktop\tother\t1",self.ask("apps Documents/A file.pdf"))
        self.assertEqual(self.ask("file Documents/A file.pdf")[0],"refresh")
        self.assertEqual(self.spawn.call_args.args,(str(self.apps/"other.desktop"),pdf))
        self.assertIn("associated\tDocuments/A file.pdf",self.ask("always viewer.desktop\tDocuments/A file.pdf"))
        self.assertIn("category\tpdf\tviewer.desktop\tsingle\t1",self.ask("defaults"))
        self.choose("images","other")
        config = self.config.read_text()
        for line in ("# keep","text/csv=sheet.desktop","image/png=other.desktop","image/jpeg=viewer.desktop","text/markdown=viewer.desktop"):
            self.assertIn(line,config)
        self.assertFalse((self.config.parent/"mimeapps.list").exists())

    def test_reset_is_scoped_to_unchanged_pacific_choices(self):
        self.choose("browser","browser")
        self.choose("text","viewer")
        self.config.write_text(self.config.read_text().replace("text/markdown=viewer.desktop","text/markdown=other.desktop",1))
        rows = self.ask("default text\treset")
        self.assertEqual(rows[0],"defaults\ttext\treset")
        data = self.config.read_text()
        self.assertNotIn("text/plain=",data)
        self.assertIn("text/markdown=other.desktop",data)
        self.assertIn("text/csv=sheet.desktop",data)
        self.assertIn("x-scheme-handler/http=browser.desktop",data)
        self.assertEqual(self.ask("default unrelated\treset")[0],"defaultError")

    def test_invalid_or_stale_request_cannot_replace_preferences(self):
        before = self.config.read_bytes()
        for item in ("browser\tpartial.desktop","bad\tviewer.desktop","pdf\tmail.desktop","pdf\twine.desktop","pdf\tterminal.desktop",
                     "pdf\t../viewer.desktop","pdf\tviewer.desktop\tother","pdf","mail\t","image/png\tviewer.desktop"):
            self.assertEqual(self.ask("default "+item)[0],"defaultError",item)
        self.assertEqual(self.config.read_bytes(),before)
        (self.apps/"other.desktop").unlink()
        self.assertEqual(self.ask("default pdf\tother.desktop")[0],"defaultError")
        self.config.write_text("unreadable syntax")
        self.assertEqual(self.ask("default pdf\tviewer.desktop")[0],"defaultError")
        self.assertEqual(self.config.read_text(),"unreadable syntax")
        self.config.unlink()
        target = self.home/"untouched"
        target.write_bytes(before)
        self.config.symlink_to(target)
        self.assertEqual(self.ask("default pdf\tviewer.desktop")[0],"defaultError")
        self.assertEqual(target.read_bytes(),before)
        self.spawn.assert_not_called()

    def test_extension_overrides_one_suffix_and_survives_reopening(self):
        self.choose("images","viewer")
        before = self.config.read_bytes()
        self.assertIn("candidate\tpng\tother.desktop\tother",self.ask("default .png\tchoose"))
        self.assertEqual(self.config.read_bytes(),before)
        row = "association\tpng\tother.desktop\tother"
        self.assertIn(row,self.ask("default .png\tother.desktop"))
        self.assertIn(row,self.ask("list"))
        self.assertIn(row,self.ask("defaults"))
        self.assertIn("image/png=viewer.desktop",self.config.read_text())
        image = self.docs/"image.PNG"
        image.write_bytes(b"\x89PNG\r\n\x1a\n")
        self.assertIn("opener\tother.desktop\tother\t1",self.ask("apps Documents/image.PNG"))
        self.assertEqual(self.ask("file Documents/image.PNG")[0],"refresh")
        self.assertEqual(self.spawn.call_args.args[0],str(self.apps/"other.desktop"))
        self.assertIn("associated\tDocuments/image.PNG",self.ask("always viewer.desktop\tDocuments/image.PNG"))
        self.assertIn("association\tpng\tviewer.desktop\tviewer",self.ask("defaults"))
        self.assertIn(row,self.ask("default .png\tother.desktop"))
        (self.apps/"other.desktop").unlink()
        self.assertIn("association\tpng\tother.desktop\tApp unavailable",self.ask("defaults"))
        self.assertIn("opener\tviewer.desktop\tviewer\t1",self.ask("apps Documents/image.PNG"))
        self.assertNotIn("png=other.desktop",self.config.read_text().split("[Native Extensions]")[0])
        self.assertEqual(self.ask("default .png\treset")[0],"defaults\t.png\treset")
        self.assertNotIn("png=other.desktop",self.config.read_text())
        self.assertIn("image/png=viewer.desktop",self.config.read_text())

    def test_custom_extension_and_reset_all(self):
        self.choose("browser","browser")
        self.choose("text","viewer")
        self.config.write_text(self.config.read_text()+"[Native Extensions]\n"+"".join(f"note{i}=viewer.desktop\n" for i in range(100)))
        self.assertIn("candidate\tnotesxyz\tviewer.desktop\tviewer",self.ask("default .notesxyz\tchoose"))
        self.assertIn("association\tnotesxyz\tviewer.desktop\tviewer",self.ask("default .notesxyz\tviewer.desktop"))
        document = self.docs/"project.notesxyz"
        document.write_text("Some notes")
        self.assertEqual(self.ask("file Documents/project.notesxyz")[0],"refresh")
        self.assertEqual(self.spawn.call_args.args[0],str(self.apps/"viewer.desktop"))
        self.config.write_text(self.config.read_text().replace("text/markdown=viewer.desktop","text/markdown=other.desktop",1))
        self.assertNotIn("Native Extensions",self.config.read_text())
        self.assertEqual(len(plistlib.loads(self.handlers.read_bytes())["LSHandlers"]),101)
        rows = self.ask("defaults")
        self.assertEqual(sum(r.startswith("association\t") for r in rows),101)
        rows = self.ask("default all\treset")
        self.assertEqual(rows[0],"defaults\tall\treset")
        self.assertFalse(any(r.startswith("association\t") for r in rows))
        data = self.config.read_text()
        for item in ("Native Extensions","x-scheme-handler/http","text/plain="):
            self.assertNotIn(item,data)
        for item in ("# keep","text/csv=sheet.desktop","text/markdown=other.desktop"):
            self.assertIn(item,data)

    def test_invalid_extension_cannot_write(self):
        before = self.config.read_bytes()
        for item in (".",".foo.bar","../abc",".bad ext",".desktop",".sh",".py",".pax","."+"a"*33,"all"):
            self.assertEqual(self.ask("default "+item+"\tviewer.desktop")[0],"defaultError",item)
        for item in ("other.desktop","wine.desktop","terminal.desktop","../viewer.desktop","viewer.desktop\textra"):
            self.assertEqual(self.ask("default .notesxyz\t"+item)[0],"defaultError",item)
        self.assertEqual(self.config.read_bytes(),before)
        self.spawn.assert_not_called()

    def test_web_and_email(self):
        self.choose("browser","browser")
        self.choose("mail","mail")
        for scheme,app in (("https","browser"),("http","browser"),("mailto","mail")):
            url = "mailto:test@example.invalid?subject=A%20draft" if scheme=="mailto" else scheme+"://example.invalid"
            self.assertEqual(self.ask("link "+url)[0],"refresh")
            env=dict(os.environ,XDG_CURRENT_DESKTOP="Pacific:wlroots")
            self.assertEqual(self.spawn.call_args.args,("x-scheme-handler/"+scheme,url))
            default = subprocess.check_output(["/usr/bin/gio","mime","x-scheme-handler/"+scheme],env=env,text=True)
            self.assertTrue(default.splitlines()[0].endswith(app+".desktop"),default)
        self.spawn.reset_mock()
        for value in ("","abc","//host","test@example.invalid?attach=file.txt","test@example.invalid?subject=a%0Ab","test@example.invalid?body=x&bcc=b"):
            self.assertEqual(self.ask("link mailto:"+value)[0],"badlink")
        self.spawn.assert_not_called()

    def test_folders(self):
        packet = "folder folder.desktop\t"
        self.assertEqual(self.ask(packet+"Documents")[0],"folderError")
        self.choose("folders","folder")
        (self.docs/"real").mkdir()
        (self.docs/"alias").symlink_to(self.docs/"real")
        (self.docs/"file.txt").touch()
        for name in ("Documents/alias","Documents/../Documents","Documents/file.txt","Trash","Pacific-Hybrid/Documents","/etc"):
            self.assertEqual(self.ask(packet+name)[0],"folderError",name)
        self.assertEqual(self.ask("folder viewer.desktop\tDocuments")[0],"folderError")
        self.spawn.assert_not_called()
        self.assertEqual(self.ask(packet+"Documents/real")[0],"refresh")
        self.assertEqual(self.spawn.call_args.args,(str(self.apps/"folder.desktop"),self.docs/"real"))
        (self.home/"Documents").mkdir()
        other = self.controller.other = variants_service.Controller(self.home,True)
        other.allow("read")
        self.assertEqual(self.ask(packet+"Pacific-Hybrid/Documents")[0],"refresh")
        self.assertEqual(self.spawn.call_args.args[-1],self.home/"Documents")
        (self.home/"Projects").mkdir()
        other.allow("read","home")
        self.assertEqual(self.ask(packet+"Pacific-Hybrid/Projects")[0],"folderError")
        other.allow("write","home")
        self.assertEqual(self.ask(packet+"Pacific-Hybrid/Projects")[0],"refresh")
        self.assertEqual(self.spawn.call_args.args[-1],self.home/"Projects")

    def test_change_all_is_a_private_plist(self):
        self.ask("default .png\tother.desktop")
        rows=plistlib.loads(self.handlers.read_bytes())["LSHandlers"]
        self.assertEqual(rows,[dict(LSHandlerContentTagClass="public.filename-extension",LSHandlerContentTag="png",LSHandlerRoleAll="other")])
        self.assertEqual(self.handlers.stat().st_mode & 0o777,0o600)
        self.config.unlink()
        self.assertIn("association\tpng\tother.desktop\tother",self.ask("list"))
        self.assertEqual(self.ask("default .png\treset")[0],"defaults\t.png\treset")
        self.assertEqual(plistlib.loads(self.handlers.read_bytes())["LSHandlers"],[])
        self.handlers.unlink()
        self.handlers.symlink_to(self.config)
        before=self.config.read_bytes()
        self.assertEqual(self.ask("default .png\tother.desktop")[0],"defaultError")
        self.assertEqual(self.config.read_bytes(),before)

    def test_own_bundles_and_review_only_packages(self):
        for key,name in (("Installer","Pacific Installer"),("Roller","Roller"),("PlistExplorer","Plist Explorer")):
            bundle=self.home/"Applications"/(name+".app")
            executable=bundle/"Contents/MacOS"/name
            executable.parent.mkdir(parents=True)
            executable.touch(mode=0o700)
            item="local.nautica."+key
            (bundle/"Contents/Info.plist").write_bytes(plistlib.dumps(dict(CFBundleIdentifier=item,CFBundleExecutable=name)))
            (self.apps/(item+".desktop")).write_text(f'[Desktop Entry]\nType=Application\nName={name}\nExec=/usr/bin/pacific open "{bundle}" %F\nX-Pacific-Bundle={bundle}\n')
        for suffix,key in (("deb","Installer"),("rpm","Installer"),("pkg.tar.zst","Installer"),("pkg","Roller"),("tar.zst","Roller"),("plist","PlistExplorer")):
            document=self.docs/("example."+suffix)
            document.write_text("example")
            target=self.apps/("local.nautica."+key+".desktop")
            self.assertEqual(self.ask("file Documents/"+document.name)[0],"refresh",suffix)
            self.assertEqual(self.spawn.call_args.args,(str(target),document))
        self.spawn.reset_mock()
        launcher=self.apps/"local.nautica.Installer.desktop"
        launcher.write_text(launcher.read_text().replace("/usr/bin/pacific open","/usr/bin/true"))
        self.assertEqual(self.ask("file Documents/example.deb")[0],"program")
        (self.docs/"example.sh").write_text("#!/bin/sh\nexit 0")
        self.assertEqual(self.ask("file Documents/example.sh")[0],"program")
        self.spawn.assert_not_called()
