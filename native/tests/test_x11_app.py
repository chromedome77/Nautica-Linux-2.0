"""The X server beside an app. A small stand-in plays the bridge."""
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time
from unittest import TestCase, mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import naut
from host.apps import x11_app

BRIDGE = """#!/usr/bin/python3 -I
import os, signal, socket, sys
path = "/tmp/.X11-unix/X"+sys.argv[1][1:]
signal.signal(signal.SIGTERM, lambda *_: (os.unlink(path), os._exit(0)))
s = socket.socket(socket.AF_UNIX); s.bind(path); s.listen()
socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM).sendto(b"READY=1", os.environ["NOTIFY_SOCKET"])
while True: s.accept()
"""


class Apps(TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.run = Path(folder.name)
        self.bridge = self.run/"bridge"
        self.bridge.write_text(BRIDGE)
        self.bridge.chmod(0o700)
        if not os.path.isdir("/tmp/.X11-unix"):
            self.skipTest("no place for X servers here")

    def start(self, script):
        """x11_app.py in a process of its own, with the stand-in."""
        code = f"import sys; sys.path.insert(0, {str(Path(x11_app.__file__).resolve().parents[2])!r}); import naut; from host.apps import x11_app; x11_app.SATELLITE = {str(self.bridge)!r}; sys.exit(x11_app.main(*sys.argv[1:]))"
        return subprocess.Popen([sys.executable, "-I", "-c", code, "config", "Title", "/bin/sh", "-c", script], stdout=subprocess.PIPE, text=True,
                                env={"PATH": "/usr/bin", "XDG_RUNTIME_DIR": str(self.run), "WLR_BACKENDS": "wayland"})

    def test_each_app_has_its_own_server_and_takes_it_along(self):
        apps = [self.start('echo "$DISPLAY$WLR_BACKENDS$NOTIFY_SOCKET"; exit 3') for _ in range(2)]
        said = [app.communicate(timeout=20)[0].strip() for app in apps]
        self.assertEqual([app.returncode for app in apps], [3, 3])
        for display in said:
            self.assertRegex(display, r"^:\d+$")
            self.assertFalse(os.path.exists("/tmp/.X11-unix/X"+display[1:]))

    def test_stopping_ends_what_the_app_started(self):
        app = self.start('sleep 60 & echo $!; wait')
        child = int(app.stdout.readline())
        began = time.monotonic()
        app.send_signal(signal.SIGTERM)
        self.assertEqual(app.wait(5), 143)
        app.stdout.close()
        self.assertLess(time.monotonic()-began, 2)          # isolation.stop() would kill it then
        time.sleep(.1)
        self.assertFalse(Path(f"/proc/{child}/exe").exists())

    def test_without_the_bridge_there_is_a_frame(self):
        with mock.patch.object(x11_app, "SATELLITE", "/nonexistent"), mock.patch.object(x11_app.os, "execv", side_effect=SystemExit) as frame:
            with self.assertRaises(SystemExit):
                x11_app.main("config", "Pacific Exception · Steam", "/usr/bin/steam", "a b")
        self.assertEqual(frame.call_args.args[1], ["/usr/bin/labwc", "-C", "config", "-t", "Pacific Exception · Steam", "-S", "/usr/bin/steam 'a b'"])
