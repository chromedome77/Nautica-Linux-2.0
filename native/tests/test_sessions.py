"""The Wayland session entry uses the Native launcher and a distinct ID."""
import configparser
import xml.etree.ElementTree as ET
from pathlib import Path
from unittest import TestCase
from unittest.mock import Mock, patch
import tempfile
import sys

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'native'))
import naut
from host.network import ufw_model
from host.core.appearance import appearance
import json
import os


class Sessions(TestCase):
    def test_the_patched_window_server_is_only_used_when_it_can_be_trusted(self):
        from host.desktop import session
        with tempfile.TemporaryDirectory() as folder:
            home, program = Path(folder)/"home", Path(folder)/"labwc"
            home.mkdir()
            with patch.object(session, "PATCHED", program), patch.object(session, "HERE", Path(folder)):
                def used(name):
                    seat = Path(folder)/name
                    seat.mkdir()
                    return session.window_server(home, seat), session.panes(seat)
                self.assertIsNone(used("none")[0])                  # not there
                program.write_text("#!/bin/sh\nexit 0\n")
                program.chmod(0o755)
                server, pipe = used("good")
                self.assertEqual(server, str(program))
                self.assertTrue(pipe.is_fifo())
                program.chmod(0o777)
                self.assertIsNone(used("open")[0])                  # others could change it
                program.chmod(0o755)
                session.remember_crash(home)
                self.assertIsNone(used("crashed")[0])               # not again until there is a new build
                program.write_text("#!/bin/sh\nexit 0 # newer\n")
                self.assertEqual(used("newer")[0], str(program))
                program.write_text("#!/bin/sh\nexit 127\n")
                self.assertIsNone(used("broken")[0])                # a library is missing

    def test_nested_server_respects_the_login_fallback(self):
        from host.desktop import session
        with patch.object(session,"usable_server",return_value=True) as probe, patch.dict(os.environ, PACIFIC_NATIVE_SEAT="1", PACIFIC_PANES=""):
            self.assertIsNone(session.nested_server(ROOT))
            os.environ["PACIFIC_PANES"]="/ignored"
            self.assertEqual(session.nested_server(ROOT), session.PATCHED)
            probe.assert_not_called()
            del os.environ["PACIFIC_NATIVE_SEAT"]
            self.assertEqual(session.nested_server(ROOT), session.PATCHED)
            probe.assert_called_once_with(ROOT)

    def test_labels_and_launchers(self):
        entries=configparser.ConfigParser()
        entries.read(ROOT/"native/pacific-native-session.desktop")
        entry=entries["Desktop Entry"]
        self.assertEqual(entry["Name"], "Nautica OS Native")
        self.assertEqual(entry["TryExec"], "/usr/bin/pacific-native")
        self.assertEqual(entry["Exec"], "/usr/bin/pacific-native login")
        self.assertEqual(entry["DesktopNames"], "PacificNative;wlroots;")
        recipe=(ROOT/"native/PKGBUILD").read_text()
        self.assertIn("wayland-sessions/pacific-native.desktop", recipe)
        self.assertNotIn("wayland-sessions/pacific-shell.desktop", recipe)

    def test_firewall_actions_require_admin_for_each_change(self):
        policy=ET.parse(ROOT/"native/local.pacific.native.firewall.policy")
        verbs=set()
        for action in policy.findall("action"):
            notes={a.get("key").split(".")[-1]:a.text for a in action.findall("annotate")}
            self.assertEqual(notes["path"], ufw_model.TOOL)
            self.assertEqual(notes["path"], "/usr/lib/pacific-native/pacific-firewall")
            self.assertEqual(action.get("id"), "local.pacific.native.firewall."+notes["argv1"])
            self.assertEqual({d.tag:d.text for d in action.find("defaults")},
                             {"allow_any":"no","allow_inactive":"no","allow_active":"auth_admin"})
            verbs.add(notes["argv1"])
        self.assertEqual(verbs, {"on","off","close","allow","remove"})

    def test_copy_presentation_without_launch_targets(self):
        with tempfile.TemporaryDirectory() as tmp:
            home=Path(tmp)
            folder=home/'.config/pacific-shell'
            folder.mkdir(parents=True)
            (folder/'settings.json').write_text(json.dumps({
                'dock_size':44,'dock':['firefox','fake.desktop','local.pacific.Finder','pacific:apps','local.pacific.Calculator','local.pacific.Finder'],'bar_background':False,
                'wallpaper':'/etc/passwd','bar_hidden':[]}))
            with patch.dict(os.environ,PACIFIC_TEST='1'):
                args=appearance(home,ROOT/'assets',models=('local','lmstudio'))
            fd=int(args[-2])
            try:
                data=os.read(fd,65536).decode()
            finally:
                os.close(fd)
                for i,arg in enumerate(args):
                    if arg=="--ro-bind-fd": os.close(int(args[i+1]))
            self.assertIn("name\tGuest\n",data)
            self.assertIn("installedModels\tlocal,lmstudio\n",data)
            self.assertIn("dock_size\t44",data)
            self.assertIn("bar_background\t0",data)
            self.assertIn("pins\tfiles\tlauncher\tmath\n",data)
            self.assertNotIn("firefox",data)
            self.assertNotIn("fake.desktop",data)
            self.assertNotIn("/etc/passwd",args)
            self.assertIn("active\t2",data)

    def test_private_storage(self):
        from host.core.isolation import native_storage
        with tempfile.TemporaryDirectory() as tmp:
            home=Path(tmp)
            folder=home/'.local/share/pacific-native'
            self.assertEqual(native_storage(home),['--bind',str(folder),'/run/native-data'])
            self.assertEqual(folder.stat().st_mode & 0o777,0o700)
            folder.chmod(0o755)
            with self.assertRaises(PermissionError):
                native_storage(home)
            folder.rmdir()
            folder.symlink_to(home)
            with self.assertRaises(PermissionError):
                native_storage(home)


class Fallback(TestCase):
    """A card without Vulkan must not send the person back to the login screen."""
    def starts(self, *results, software=False):
        from host.desktop import session
        asked, results = [], list(results)
        def call(command, env, cwd, **_):
            asked.append(("--software" in command[-1], env.get("WLR_RENDERER")))
            result = results.pop(0)
            if result is not None:
                (Path(cwd)/"ended").write_text(f"{result}\n")
            return 0
        class Installed(type(Path())):
            def stat(self, **_):
                return Mock(st_uid=0)
        with tempfile.TemporaryDirectory() as runtime, \
                patch.dict(os.environ, {"XDG_RUNTIME_DIR": runtime, "HOME": runtime}, clear=True), \
                patch.object(session, "HERE", Installed("/usr/lib/pacific-native")), \
                patch.object(session, "executable", lambda entry: "/usr/bin/labwc"), \
                patch.object(session.subprocess, "call", call):
            session.login(software)
        return asked

    def test_works_at_once(self):
        self.assertEqual(self.starts(0), [(False, None)])

    def test_without_vulkan_the_processor_draws(self):
        self.assertEqual(self.starts(1, 0), [(False, None), (True, None)])

    def test_without_any_graphics(self):
        self.assertEqual(self.starts(None, None, 0), [(False, None), (True, None), (True, "pixman")])

    def test_safe_session(self):
        self.assertEqual(self.starts(0, software=True), [(True, None)])
