"""Checks that require no running display."""
import os
from pathlib import Path
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
import naut
from host.core.registry import Entry, Kind, classify, executable, native_views
from broker import resolve
from host.core.isolation import guest_command, snapshots


class Policy(unittest.TestCase):
    def test_three_classes_and_single_native_catalogue(self):
        self.assertEqual(len(Kind), 3)
        self.assertEqual(classify("files"), Kind.NATIVE)
        self.assertEqual(classify("portal"), Kind.UNKNOWN)
        self.assertEqual(classify("foot"), Kind.INTERNAL)
        self.assertEqual(classify("local.pacific.Browser"), Kind.UNKNOWN)
        self.assertEqual({item.id for item in native_views()}, {"imagecapture","preview","care","screenshot","player","recorder","activity","assistant","github","iconpreview","terminal","about","settings","files","pictures","math","textedit","stickies","widgets","weather","report"})
        for app in native_views():
            self.assertFalse(app.program)

    def test_info_plist_has_no_launch_authority(self):
        import plistlib
        from host.core import registry
        data=plistlib.loads((ROOT/"Info.plist").read_bytes())
        version=data["CFBundleShortVersionString"]
        self.assertIn("pkgver="+version,(ROOT/"PKGBUILD").read_text())
        self.assertIn("pkgrel="+data["CFBundleVersion"],(ROOT/"PKGBUILD").read_text())
        self.assertIn('nativeVersion = "'+version+'"',(ROOT/"Kit/Style/Style.swift").read_text())
        for update in ({"Identifier":"editor"},{"Icon":"../bad"},{"Exec":"untrusted"},{"DisplayName":"Bad\tLabel"}):
            bad=plistlib.loads((ROOT/"Info.plist").read_bytes())
            bad["PacificViews"][0].update(update)
            with patch.object(registry,"bounded_file",return_value=plistlib.dumps(bad)),self.assertRaises(ValueError):
                list(registry.bundled_views())

    def test_no_arbitrary_command_or_origin(self):
        for request in ("", "portal", "editor", "portal calculator", "portal images", "app editor", "terminal editor",
                        "autostart editor", "portal editor --version", "portal /usr/bin/true",
                        "portal editor\n", "portal labwc", "portal bwrap", "portal foot",
                        "portal files", "portal terminal", "portal org.gnome.Calculator.desktop",
                        "portal local.pacific.Fake", "portal editor;echo", "portal ../labwc"):
            with self.subTest(request=request), self.assertRaises(PermissionError):
                resolve(request)

    def test_only_the_isolated_shell_has_a_command(self):
        self.assertEqual(resolve("terminal")[1][0],"/usr/bin/foot")

    def test_missing_or_impersonated_program(self):
        forged=Entry("foot","Terminal host",Kind.INTERNAL,program="true")
        with self.assertRaises(PermissionError):
            executable(forged)

    def test_desktop_and_mime_records_are_not_inputs(self):
        before=tuple(native_views())
        with tempfile.TemporaryDirectory() as tmp:
            for folder in ("applications","autostart","Desktop","dbus-1/services"):
                place=Path(tmp)/folder
                place.mkdir(parents=True)
                (place/"local.pacific.Fake.desktop").write_text(
                    "[Desktop Entry]\nX-Pacific-Bundle=true\nExec=/usr/bin/gnome-calculator\n")
            (Path(tmp)/"mimeapps.list").write_text("[Default Applications]\ntext/plain=local.pacific.Fake.desktop\n")
            with patch.dict(os.environ,HOME=tmp,XDG_DATA_HOME=tmp,XDG_CONFIG_HOME=tmp):
                self.assertEqual(before,native_views())
                self.assertEqual(classify("local.pacific.Fake"),Kind.UNKNOWN)

    def test_chooser_only_supplies_bounded_detached_text(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            (root/"note.txt").write_text("Selected")
            (root/"link.txt").symlink_to("note.txt")
            (root/"app.desktop").touch()
            (root/"large.txt").write_bytes(b"A"*262145)
            os.mkfifo(root/"pipe.txt")
            files=dict(snapshots(root))
            self.assertEqual(list(files),["note.txt"])
            (root/"note.txt").write_text("Changed")
            fd=files["note.txt"]
            self.assertEqual(os.read(fd,30),b"Selected")
            os.close(fd)

    def test_no_ambient_activation(self):
        root=ET.parse(ROOT/"labwc/rc.xml")
        self.assertFalse(root.findall(".//default"))
        self.assertFalse(root.findall(".//action[@name='Execute']"))
        self.assertFalse([s for s in (ROOT/"labwc/autostart").read_text().splitlines() if not s.startswith("#")])
        bus=ET.parse(ROOT/"guest.conf")
        self.assertEqual({n.tag for n in bus.getroot()},{"type","listen","auth","policy"})
        args=guest_command("/isolated/socket",["/usr/bin/true"])
        for flag in ("--clearenv","--unshare-user","--unshare-net","--unshare-ipc",
                     "--unshare-pid","--disable-userns","--die-with-parent"):
            self.assertIn(flag,args)
        self.assertNotIn("--dev-bind",args)
        self.assertNotIn("--bind",args)
        self.assertIn("/etc/restrict.py",args)
        self.assertNotIn(str(Path.home()),args)


if __name__=="__main__":
    unittest.main()
