"""The lock of a login session. Real locking and unlocking is tried in a virtual computer, see README."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock

HERE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE))
import naut
from host.desktop import lock_service as l
from host.core import settings_channel

# Stands in for gtklock: says that the lock is up (-L), then does what the file “plan” asks for next.
# KILL, unlike SEGV, does not record a fake locker crash in the system journal.
SCREEN = """#!/bin/bash
echo "$*" >> "$XDG_RUNTIME_DIR/calls"
plan=$(head -n 1 "$XDG_RUNTIME_DIR/plan"); sed -i 1d "$XDG_RUNTIME_DIR/plan"
[[ $plan == never ]] && exit 1
while [[ $1 != -L ]]; do shift; done; sh -c "$2"
[[ $plan == crash ]] && kill -KILL $$
while [[ ! -e $XDG_RUNTIME_DIR/password ]]; do sleep .01; done
"""


class Watch:
    def __init__(self, args, **_): self.args, self.ended = args, False
    def wait(self): time.sleep(30)
    def terminate(self): self.ended = True


class Lock(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.run = Path(temp.name)
        (self.run/"wayland-9").touch()
        (self.run/"gtklock").write_text(SCREEN)
        (self.run/"gtklock").chmod(0o755)
        change = mock.patch.dict(os.environ, {"XDG_RUNTIME_DIR": str(self.run), "WAYLAND_DISPLAY": "wayland-9", "PACIFIC_NATIVE_SEAT": "1"})
        change.start()
        self.addCleanup(change.stop)

    def keeper(self, *plan):
        (self.run/"plan").write_text("".join(p+"\n" for p in plan))
        code = f"import sys; sys.path.insert(0,{str(HERE)!r}); import naut; from host.desktop import lock_service as l; l.LOCKER={str(self.run/'gtklock')!r}; sys.exit(l.keep())"
        process = subprocess.Popen([sys.executable, "-I", "-B", "-c", code])
        self.addCleanup(process.wait)
        self.addCleanup((self.run/"password").touch)
        return process

    def until(self, what):
        end = time.monotonic()+10
        while not what() and time.monotonic() < end:
            time.sleep(.01)
        self.assertTrue(what())

    def test_locks_until_the_password(self):
        process = self.keeper("up")
        self.until(l.locked)
        self.assertTrue(l.lock())                # a second wish finds it locked
        self.assertIsNone(process.poll())
        (self.run/"password").touch()
        self.assertEqual(process.wait(5), 0)
        self.assertFalse(l.locked())

    def test_a_crash_brings_the_password_field_back(self):
        process = self.keeper("crash", "crash", "up")
        self.until(lambda: (self.run/"calls").exists() and len((self.run/"calls").read_text().splitlines()) == 3)
        self.assertTrue(l.locked())              # never open in between, and never given up
        self.assertIsNone(process.poll())

    def test_never_pretends(self):
        self.assertEqual(self.keeper("never", "never", "never").wait(10), 1)
        self.assertFalse(l.locked())

    def test_only_in_a_login_session(self):
        del os.environ["PACIFIC_NATIVE_SEAT"]
        with mock.patch.object(l.subprocess, "Popen") as start:
            self.assertFalse(l.lock())
            c = l.Controller(start)
            c.open(self.run)
            c.handle(b"now;after 5;", lambda: False)
        start.assert_not_called()
        self.assertEqual((self.run/"status").read_text(), "lock\thost\t10\n")

    def test_the_key_is_only_in_a_login_session(self):
        import xml.etree.ElementTree as ET
        from host.desktop import session, front_service
        made = ET.parse(session.seat_settings(self.run)/"rc.xml")
        starts = made.findall(".//action[@name='Execute']")
        self.assertEqual(starts[0].get("command"), f"/usr/bin/python3 -I {HERE}/naut.py {HERE}/host/desktop/lock_service.ndesk lock")
        self.assertEqual(len(starts), 1+len(front_service.KEYS)+len(front_service.OTHERS))
        shared = ET.parse(HERE/"labwc/rc.xml")
        self.assertEqual(len(made.findall(".//keybind")), len(shared.findall(".//keybind"))+1+len(front_service.KEYS))
        self.assertFalse(shared.findall(".//action[@name='Execute']"))

    def test_appearance(self):
        control=l.Controller()
        control.process=Watch([])
        for tone in "012":
            for size,px in enumerate([68,92,112]):
                for clock,fmt in enumerate([None,"%I:%M %p","%H:%M"]):
                    code=f"{tone}{size}{clock}"
                    control.handle(f"look {code};".encode(),lambda:False)
                    opts=l.look()
                    self.assertEqual(opts[2:],["-t",fmt] if fmt else [])
                    css=Path(opts[1]).read_text()
                    self.assertIn(f"font-size: {px}px",css)
                    self.assertIn(["LumenOS-Wallpaper-Dark.png","#125d75","#723957"][int(tone)],css)
                    self.assertFalse(control.process.ended)
                    self.assertEqual(control.minutes,l.USUAL)
        for request in (b"look 0000",b"look 003",b"look xyz",b"look -p",b"look \xff",b"look 00"):
            control.handle(request,lambda:False)
        file=l.folder()/"appearance"
        self.assertEqual(file.read_bytes(),b"222")
        file.write_bytes(b"unexpected CSS")
        self.assertEqual(l.look()[2:],[])
        self.assertIn("font-size: 92px",Path(l.look()[1]).read_text())
        with mock.patch.object(l,"write_setting",side_effect=OSError):
            self.assertEqual(l.look(),[])

    def test_library_picture_and_unsafe_parent(self):
        with mock.patch.dict(os.environ,{"HOME":str(self.run)}):
            root=self.run/".local/share/pacific-native"
            saved=root/"Library/Application Support/org.pacific.desktop/Lock Screen/Background.rgba"
            saved.parent.mkdir(parents=True)
            saved.write_bytes(bytes((240*135+1920*1080)*4))
            saved.chmod(0o600)
            l.apply_look(b"321")
            self.assertTrue((l.folder()/"background.png").exists())
            (root/"Library").rename(root/"moved")
            (root/"Library").symlink_to(root/"moved")
            l.apply_look(b"321")
            self.assertFalse((l.folder()/"background.png").exists())
            self.assertEqual((l.folder()/"appearance").read_bytes(),b"021")

    def test_private_picture_and_fallback(self):
        from PIL import Image
        control=l.Controller()
        control.process=Watch([])
        file=self.run/".local/share/pacific-native/.art-lock"
        file.parent.mkdir(parents=True)
        cached=l.folder()/"background.png"
        with mock.patch.dict(os.environ,{"HOME":str(self.run)}):
            file.write_bytes(bytes(240*135*4)+bytes((37,66,211,4))*1920*1080)
            control.handle(b"look 321;",lambda:False)
            self.assertIn("background.png",Path(l.look()[1]).read_text())
            self.assertEqual(l.look()[2:],["-t","%I:%M %p"])
            self.assertEqual(cached.stat().st_mode & 0o777,0o600)
            with Image.open(cached) as pic:
                self.assertEqual(pic.size,(1920,1080))
                self.assertEqual(pic.getpixel((0,0)),(21,38,120))
            control.handle(b"look 100;",lambda:False)
            self.assertFalse(cached.exists())
            file.write_bytes(b"truncated")
            for failure in ("truncated","link","missing"):
                if failure=="link":
                    file.unlink()
                    file.symlink_to(self.run/"plan")
                elif failure=="missing":
                    file.unlink()
                control.handle(b"look 322;look 412;",lambda:False)
                self.assertEqual((l.folder()/"appearance").read_bytes(),b"022")
                self.assertNotIn("background.png",Path(l.look()[1]).read_text())
                self.assertFalse(cached.exists())
            self.assertFalse(control.process.ended)

    def test_times(self):
        made = []
        c = l.Controller(lambda *a, **k: made.append(Watch(*a)) or made[-1])
        with mock.patch.object(l.os, "access", return_value=True):
            c.open(self.run)
        for word in (b"after 10;", b"after 0;", b"after 9999;", b"after 5 before-sleep true;", b"after -5;", "after \u0665;".encode(), b"off;", b"\xff;", b"timeout", b""):
            c.handle(word, lambda: False)
        self.assertEqual(len(made), 1)           # nothing of that changes the watch
        c.handle(b"after 5;", lambda: False)
        self.assertEqual([made[1].args[i+1] for i, w in enumerate(made[1].args) if w == "timeout"], ["300"])
        self.assertTrue(made[0].ended)
        self.assertFalse(made[1].ended)
        for m in made:
            self.assertIn("before-sleep", m.args)

    def test_nonsense_does_not_end_the_watch(self):
        made = []
        c = l.Controller(lambda *a, **k: made.append(Watch(*a)) or made[-1])
        command = ["bwrap", "--"]
        with mock.patch.object(l.os, "access", return_value=True), mock.patch.object(settings_channel, "audit"):
            with settings_channel.channel(command, "lock", c):
                pipe = Path(command[command.index("--ro-bind")+1])/"request"
                for packet in (b"a\nb", b"\0", b"x"*4096):
                    fd = os.open(pipe, os.O_WRONLY|os.O_NONBLOCK)
                    os.write(fd, packet)
                    os.close(fd)
                    time.sleep(.35)
                self.assertFalse(made[-1].ended)
        self.assertEqual(len(made), 1)


if __name__ == "__main__":
    unittest.main()
