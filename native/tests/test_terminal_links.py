"""Terminal links must never grant a general path, command or custom URL handler."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import app_service
import variants_service


class Links(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home=Path(tmp.name)
        self.enterContext(patch.dict(os.environ,HOME=tmp.name,XDG_RUNTIME_DIR=tmp.name,PACIFIC_TEST="0"))
        self.enterContext(patch.object(app_service,"display",return_value="/test/display"))
        self.controller=app_service.Controller()
        self.spawn=self.enterContext(patch.object(self.controller,"spawn"))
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
            args,env,_=self.spawn.call_args.args
            self.assertEqual(args,["/usr/bin/gio","open",str(self.file)])
            self.assertEqual(env["WAYLAND_DISPLAY"],"/test/display")
            self.spawn.reset_mock()

    def test_native_files_use_finder(self):
        image=self.desktop/"Title bars.png"
        image.write_bytes(b"test")
        for link in [image.as_uri(),"~/.local/share/pacific-native/Desktop/Title bars.png","/run/native-data/Desktop/Title bars.png"]:
            self.assertEqual(self.controller.link(link),"linked\tlocal:Desktop/Title bars.png")
        self.assertEqual(self.controller.link(self.desktop.as_uri()),"linked\tgroup:Desktop")
        self.spawn.assert_not_called()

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
        self.assertEqual(self.spawn.call_args.args[0],["/usr/bin/gio","open","https://example.com/?a=1&b=2"])
        self.controller.next_launch=0
        self.spawn.reset_mock()
        reply=subprocess.CompletedProcess([],0,"standard::content-type: application/x-executable")
        with patch.object(app_service.subprocess,"run",return_value=reply):
            self.assertEqual(self.controller.link(str(self.file)),"program")
        self.spawn.assert_not_called()
