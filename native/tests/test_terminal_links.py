"""Terminal links must never grant a general path, command or custom URL handler."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.apps import app_service
from host.files import variants_service


class Links(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home=Path(tmp.name)
        self.enterContext(patch.dict(os.environ,HOME=tmp.name,XDG_RUNTIME_DIR=tmp.name,PACIFIC_TEST="0"))
        self.enterContext(patch.object(app_service,"display",return_value="/test/display"))
        self.controller=app_service.Controller()
        self.spawn=self.enterContext(patch.object(self.controller,"target"))
        self.file=self.home/"Projects"/"Field Notes"/"desktop.png"
        self.file.parent.mkdir(parents=True)
        self.file.write_bytes(b"fixture")
        self.desktop=self.home/".local/share/pacific-native/Desktop"
        self.desktop.mkdir(parents=True)

    def test_projects_use_the_registered_viewer(self):
        for link in [str(self.file),self.file.as_uri(),"~/Projects/Field Notes/desktop.png",
                     self.file.as_uri().replace("file:///","vscode://file/")+":4:1"]:
            self.controller.next_launch=0
            replies=[subprocess.CompletedProcess([],0,"standard::content-type: image/png"),
                     subprocess.CompletedProcess([],0,"Default application for image/png: Pictures.desktop")]
            with patch.object(app_service.subprocess,"run",side_effect=replies), patch.object(self.controller,"handlers",return_value=[]):
                self.assertEqual(self.controller.link(link),"fallback\timage/png")
            self.assertEqual(self.spawn.call_args.args,("image/png",self.file))
            self.spawn.reset_mock()

    def test_native_files_use_finder(self):
        image=self.desktop/"Title bars.png"
        image.write_bytes(b"test")
        for link in [image.as_uri(),"~/.local/share/pacific-native/Desktop/Title bars.png","/run/native-data/Desktop/Title bars.png"]:
            self.assertEqual(self.controller.link(link),"linked\tlocal:Desktop/Title bars.png")
        self.assertEqual(self.controller.link(self.desktop.as_uri()),"linked\tgroup:Desktop")
        self.spawn.assert_not_called()

    def test_project_html_reaches_registered_browser(self):
        page=self.file.with_name("Page #1.HTM")
        page.write_text("<!doctype html><title>Local</title>")
        with patch.object(self.controller,"handlers",return_value=[dict(file="web.desktop",chosen=True)]):
            self.assertEqual(self.controller.link(page.as_uri()),"refresh")
        self.spawn.assert_called_once_with("web.desktop",page)
        page.chmod(0o700)
        with self.assertRaises(ValueError):self.controller.link(page.as_uri())

    def test_review_links_prefer_finder_without_executing_scripts(self):
        sharing=variants_service.Controller(self.home,there=True)
        self.controller.other=sharing
        sharing.mode="read"
        docs=self.home/"Documents/Review files"
        docs.mkdir(parents=True)
        for name in ("Read me.md","Review.sh","Inventory.tsv","Report.CSV","Export.tab","Stock.psv","List.dsv"):
            p=docs/name
            p.write_text("example")
            self.assertEqual(self.controller.link(p.as_uri()),"linked\tother:Pacific-Hybrid/Documents/Review files/"+name)
        script=docs/"Review.sh"
        script.chmod(0o700)
        with self.assertRaises(ValueError):self.controller.link(script.as_uri())
        script.chmod(0o600)
        sharing.mode="off"
        with self.assertRaises(ValueError):self.controller.link(script.as_uri())
        self.spawn.assert_not_called()

    def test_chat_pictures_follow_finder_permissions(self):
        sharing=variants_service.Controller(self.home,there=True)
        self.controller.other=sharing
        sharing.mode="read"
        image=self.home/"Pictures"/"Trip One"/"Startup.png"
        image.parent.mkdir(parents=True)
        image.write_bytes(b"fixture")
        for target in ("~/Pictures/Trip One/Startup.png",image.as_uri()):
            self.assertEqual(self.controller.link(target),"linked\tother:Pacific-Hybrid/Pictures/Trip One/Startup.png")
        self.spawn.assert_not_called()
        with patch.object(self.controller,"open_outside") as outside:
            sharing.mode="off"
            self.controller.link(image.as_uri())
            outside.assert_called_once_with(image,document=True)
            image.unlink()
            with self.assertRaises((OSError,ValueError,variants_service.Problem)):
                self.controller.link(image.as_uri())
            self.assertEqual(outside.call_count,1)

    def test_denials(self):
        (self.desktop/"hidden.png").symlink_to(self.file)
        (self.file.parent/"alias.png").symlink_to(self.file)
        (self.file.parent/".secret.png").touch()
        (self.file.parent/"run.png").touch(mode=0o700)
        (self.file.parent/"launcher.desktop").touch()
        for target in ("file://server/etc/profile","file:///etc/passwd","https://user@host/test",
                       "sh:run","terminal:open","file:///tmp/.config","javascript:alert(1)",
                       "https://example.com/\nlaunch","/run/native-data/Desktop/hidden.png",
                       self.file.as_uri().replace("desktop","%2e%2e/desktop"),
                       *(str(self.file.parent/p) for p in ["alias.png",".secret.png","run.png","launcher.desktop"])):
            with self.subTest(target=target),self.assertRaises((OSError,ValueError,variants_service.Problem)):
                self.controller.link(target)
        self.spawn.assert_not_called()

    def test_no_shell_and_no_program(self):
        self.controller.link("https://example.com/?a=1&b=2")
        self.assertEqual(self.spawn.call_args.args,("x-scheme-handler/https","https://example.com/?a=1&b=2"))
        self.controller.next_launch=0
        self.spawn.reset_mock()
        reply=subprocess.CompletedProcess([],0,"standard::content-type: application/x-executable")
        with patch.object(app_service.subprocess,"run",return_value=reply):
            self.assertEqual(self.controller.link(str(self.file)),"program")
        self.spawn.assert_not_called()

    def test_site_access_applies_only_to_approved_launch(self):
        # Exercise the real dispatch with a dummy browser and no actual process.
        controller=app_service.Controller()
        controller.catalogue=lambda *args:dict(id="sample",name="Browser",argv=["/usr/bin/true"],folder="/")
        url="https://example.invalid/hello?text=1&extra=2"
        with patch.object(app_service.app_sandbox,"prepare",return_value=([],{})) as prepare, \
                patch.object(controller,"spawn") as start,patch.object(controller,"status",side_effect=lambda value:value):
            def click():
                controller.next_launch=0
                notice,token,title=controller.handle(("link "+url).encode(),lambda:False).split("\t")
                self.assertEqual((notice,title),("webPermission","Browser"))
                return ("openOnline "+token).encode()
            request=click()
            start.assert_not_called()
            self.assertEqual(controller.handle(request,lambda:False),"refresh")
            self.assertEqual(prepare.call_args.args[4],"network")
            self.assertEqual(prepare.call_args.args[-1],url)
            self.assertFalse(controller.grants.allowed)
            self.assertEqual(controller.handle(request,lambda:False),"badlink")
            request=click()
            with patch.object(app_service.time,"monotonic",return_value=controller.web_request[1]+1):
                controller.handle(b"timeout",lambda:False)
                self.assertIsNone(controller.web_request)
                self.assertEqual(controller.handle(request,lambda:False),"badlink")
            request=click()
            controller.catalogue=lambda *args:dict(id="other",name="Browser",argv=["/usr/bin/false"],folder="/")
            self.assertEqual(controller.handle(request,lambda:False),"badlink")
            self.assertEqual(start.call_count,1)
            for _,folder in controller.files.values():folder.cleanup()
