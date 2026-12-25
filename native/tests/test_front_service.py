"""The key and the room that a login session shares with other apps. No window server is needed here."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
from unittest import TestCase, mock
import xml.etree.ElementTree as ET

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import front_service as f
import session


class Service(TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.run, self.place = Path(folder.name)/"run", Path(folder.name)/"place"
        self.run.mkdir()
        self.place.mkdir()
        self.said = []
        env = mock.patch.dict(os.environ, {"XDG_RUNTIME_DIR": str(self.run)})
        env.start()
        self.addCleanup(env.stop)

    def service(self, answer=None):
        c = f.Controller()
        read, write = os.pipe()
        self.addCleanup(os.close, write)
        out = os.fdopen(read, "rb", 0)
        self.addCleanup(out.close)

        def tell(word):
            self.said.append(word)
            if word == b"key" and answer:
                os.write(write, answer)
        c.watch, c.tell = lambda: None, tell
        c.helper = mock.Mock(stdout=out)
        c.open(self.place)
        return c

    def press(self):
        """What the window server runs for the key."""
        made = ET.parse(self.run/"labwc/rc.xml")
        command = made.find(".//keybind[@key='W-space']/action[@name='Execute']").get("command")
        subprocess.run(command, shell=True, check=True, timeout=5)
        for _ in range(200):
            if (self.place/"status").exists():
                return (self.place/"status").read_text()
            time.sleep(.01)
        return None

    def test_the_key_reaches_native(self):
        session.seat_settings(self.run)
        self.service(b"app\n")
        self.assertEqual(self.press(), "spotlight\tapp\t1\n")

    def test_without_the_helper_the_key_still_works(self):
        session.seat_settings(self.run)
        self.service()
        self.assertEqual(self.press(), "spotlight\tnative\t1\n")

    def test_the_key_never_waits_for_a_service_that_is_gone(self):
        session.seat_settings(self.run)
        os.mkfifo(f.pipe(self.run))
        self.assertIsNone(self.press())

    def test_requests(self):
        session.seat_settings(self.run)
        c = self.service()
        c.handle(b"room 83;back;", lambda: False)
        c.handle(b"room 999;room -1;room 1 2;quit;back now;", lambda: False)
        self.assertEqual(self.said, [b"room83", b"back", b"room200"])

    def test_nothing_in_a_window_on_another_desktop(self):
        c = self.service()
        self.assertFalse(f.pipe(self.run).exists())
        c.handle(b"room 83;back;", lambda: False)
        self.assertEqual(self.said, [])


class Fronts(TestCase):
    def test_the_app_comes_back_once(self):
        order, app = f.Order(), object()
        order.changed(app, False, 0)
        order.changed("native", True, 10)
        self.assertIs(order.key(10.1), app)
        self.assertIs(order.back(), app)
        self.assertIsNone(order.back())

    def test_native_was_in_front_already(self):
        order = f.Order()
        order.changed(object(), False, 0)
        order.changed("native", True, 10)
        self.assertIsNone(order.key(20))

    def test_the_key_can_be_faster_than_the_window(self):
        order, app = f.Order(), object()
        order.changed(app, False, 0)
        self.assertIs(order.key(5), app)
