"""One clipboard for Native and other apps, with a stand-in for the desktop's."""
import os
from pathlib import Path
import sys
import tempfile
import time
from unittest import TestCase

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import clipboard_service as c

PNG = b"\x89PNG\r\n\x1a\n" + b"x"*20


class Watcher:
    def __init__(self):
        read, self.write = os.pipe()
        self.stdout = os.fdopen(read, "rb", 0)

    def poll(self):
        return None

    def kill(self):
        os.close(self.write)


class Desktop:
    def __init__(self):
        self.offer, self.puts = {}, []

    def watch(self):
        self.watcher = Watcher()
        return self.watcher

    def types(self):
        return list(self.offer)

    def get(self, kind, most):
        return self.offer.get(kind)

    def put(self, kind, data):
        self.puts.append((kind, data))
        self.copy({kind: data})

    def copy(self, offer, state="data"):
        self.offer = offer
        os.write(self.watcher.write, state.encode()+b"\n")


class Clipboard(TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.place, self.data = Path(folder.name)/"run", Path(folder.name)/"data"
        self.place.mkdir()
        self.data.mkdir()
        self.desk = Desktop()
        self.service = c.Controller(self.desk, self.data)
        self.service.open(self.place)
        self.addCleanup(self.service.finish)

    def status(self, count):
        for _ in range(200):
            text = (self.place/"status").read_text() if (self.place/"status").exists() else ""
            if text.split("\t")[1:2] == [str(count)]:
                return text
            time.sleep(.01)
        self.fail("no message")

    def native(self, kind, data):
        with open(self.place/"text", "wb", 0) as pipe:
            pipe.write(b"%s %d\n" % (kind, len(data))+data)

    def puts(self, count):
        for _ in range(200):
            if len(self.desk.puts) >= count:
                break
            time.sleep(.01)
        time.sleep(.05)
        self.assertEqual(len(self.desk.puts), count)
        return self.desk.puts[-1]

    def test_text_from_an_app(self):
        self.desk.copy({c.TEXT: "Grüße\r\n2".encode(), "text/html": b"<b>"})
        self.assertEqual(self.status(1), "text\t1\t\nGrüße\n2")

    def test_no_orders_for_a_terminal(self):
        self.desk.copy({c.TEXT: b"ls\x1b[201~\x07\tok"})
        self.assertEqual(self.status(1), "text\t1\t\nls[201~\tok")

    def test_text_from_native_comes_back_only_once(self):
        self.native(b"text", b"a"*300000)
        self.assertEqual(self.puts(1), (c.TEXT, b"a"*300000))
        self.assertFalse((self.place/"status").exists())

    def test_what_was_copied_stays_when_its_app_quits(self):
        self.desk.copy({c.TEXT: b"kept"})
        self.status(1)
        self.desk.copy({}, "nil")
        self.assertEqual(self.puts(1), (c.TEXT, b"kept"))

    def test_a_password_goes_with_its_app(self):
        self.desk.copy({c.TEXT: b"secret", "x-kde-passwordManagerHint": b"secret"})
        self.status(1)
        self.desk.copy({}, "nil")
        self.assertEqual(self.status(2), "clear\t2\t\n")
        self.assertEqual(self.desk.puts, [])

    def test_a_picture_becomes_a_file_and_replaces_the_last(self):
        self.desk.copy({"image/png": PNG})
        first = self.status(1).strip().split("\t")[2]
        self.assertEqual((self.data/first).read_bytes(), PNG)
        self.assertEqual((self.data/first).stat().st_mode & 0o777, 0o600)
        self.desk.copy({"image/png": PNG+b"2"})
        self.status(2)
        self.assertEqual(len(list((self.data/"Clipboard").iterdir())), 1)

    def test_files_from_native(self):
        (self.data/"Documents").mkdir()
        for name in ("a b.txt", "c.txt"):
            (self.data/"Documents"/name).write_text("x")
        self.native(b"files", b"Documents/a b.txt\nDocuments/c.txt")
        kind, data = self.puts(1)
        self.assertEqual(kind, "text/uri-list")
        self.assertTrue(data.decode().split("\r\n")[0].endswith("/Documents/a%20b.txt"))

    def test_one_picture_from_native(self):
        (self.data/"shot.png").write_bytes(PNG)
        self.native(b"files", b"shot.png")
        self.assertEqual(self.puts(1), ("image/png", PNG))

    def test_nothing_outside_natives_folder(self):
        (self.data/"link").symlink_to("/etc/hostname")
        for name in (b"../run", b"/etc/hostname", b"link", b"missing"):
            self.native(b"files", name)
        self.native(b"text", b"after")
        self.assertEqual(self.puts(1), (c.TEXT, b"after"))

    def test_nonsense_is_skipped(self):
        with open(self.place/"text", "wb", 0) as pipe:
            pipe.write(b"what is this, a very long line without an end")
        time.sleep(.5)
        self.native(b"text", b"after")
        self.assertEqual(self.puts(1), (c.TEXT, b"after"))
