"""One clipboard for Native and other apps, with a stand-in for the desktop's."""
import os
from pathlib import Path
import sys
import tempfile
import time
from unittest import TestCase

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import clipboard_service as c
import clipboard_styles as styles
from variants_service import NAMES, Controller as Variants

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

    def put(self, forms):
        self.puts.append(forms)
        self.copy(forms)

    def finish(self):
        pass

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
        self.home = Path(folder.name)/"home"
        (self.home/"Documents").mkdir(parents=True)
        self.other = Variants(self.home, True)
        self.other.mode = "read"
        self.service = c.Controller(self.other, self.desk, self.data)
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
        self.assertEqual(self.puts(1)[c.TEXT], b"a"*300000)
        self.assertFalse((self.place/"status").exists())

    def test_what_was_copied_stays_when_its_app_quits(self):
        self.desk.copy({c.TEXT: b"kept"})
        self.status(1)
        self.desk.copy({}, "nil")
        self.assertEqual(self.puts(1)[c.TEXT], b"kept")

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
        forms = self.puts(1)
        self.assertTrue(forms[c.FILES].decode().split("\r\n")[0].endswith("/Documents/a%20b.txt"))
        self.assertTrue(forms[c.COPIED].startswith(b"copy\nfile:///"))
        self.assertEqual(forms[c.TEXT], b"a b.txt\nc.txt")

    def test_files_of_hybrid_both_ways(self):
        file = self.home/"Documents/Grüße 1.txt"
        file.write_text("x")
        (self.home/"Documents/Folder").mkdir()
        self.native(b"files", "Pacific-Hybrid/Documents/Grüße 1.txt\nPacific-Hybrid/Documents/Folder".encode())
        listed = self.puts(1)[c.FILES]
        self.assertEqual(listed.decode().split("\r\n")[:2], [file.as_uri(), (self.home/"Documents/Folder").as_uri()])
        self.desk.copy({c.FILES: listed, c.TEXT: b"names"})
        self.assertEqual(self.status(1), "files\t1\t\nPacific-Hybrid/Documents/Grüße 1.txt\nPacific-Hybrid/Documents/Folder")

    def test_files_from_an_app_that_finder_cannot_reach_are_text_and_stay_files_for_others(self):
        (self.home/"secret").write_text("x")
        (self.home/"Documents/.hidden").write_text("x")
        (self.home/"Documents/link").symlink_to("/etc/hostname")
        paths = "/etc/hostname", self.home/"secret", self.home/"Documents/.hidden", self.home/"Documents/link", self.home/"Documents/../secret", self.home
        for n, path in enumerate(paths, 1):
            uri = f"file://{path}\r\n".encode()
            self.desk.copy({c.FILES: uri, c.TEXT: b"name"})
            self.assertEqual(self.status(n), f"text\t{n}\t\nname")
        self.desk.copy({}, "nil")
        self.assertEqual(self.puts(1)[c.FILES], uri)

    def test_no_files_of_hybrid_without_sharing(self):
        (self.home/"Documents/a").write_text("x")
        self.other.mode = "off"
        self.native(b"files", b"Pacific-Hybrid/Documents/a")
        self.native(b"text", b"after")
        self.assertEqual(self.puts(1)[c.TEXT], b"after")

    def test_styles_both_ways_and_after_the_app_has_quit(self):
        self.desk.copy({c.TEXT: b"a bold word", "text/html": b"<p>a <b>bold</b> word</p>", "image/png": PNG})
        self.assertEqual(self.status(1), "text\t1\t2:0 4:1 5:0\na bold word")
        self.desk.copy({}, "nil")
        self.assertEqual(self.puts(1)["text/html"], b"<p>a <b>bold</b> word</p>")
        self.native(b"styled", b"1:0 1:3\n<b")
        forms = self.puts(2)
        self.assertEqual(forms[c.TEXT], b"<b")
        self.assertIn(b"&lt;<i><b>b</b></i>", forms["text/html"])

    def rows(self):
        now, *rows = (self.place/"history").read_text().split("\n")[:-1]
        return now, [row.split("\t") for row in rows]

    def test_history(self):
        self.desk.copy({c.TEXT: b"one\ttab\nline", "text/html": b"<b>one</b>"})
        self.status(1)
        self.desk.copy({"image/png": PNG})
        self.status(2)
        self.native(b"text", b"three")
        self.puts(1)
        self.desk.copy({c.TEXT: b"secret", "x-kde-passwordManagerHint": b"secret"})
        self.status(3)
        now, rows = self.rows()
        self.assertEqual((now, [r[:3] for r in rows]), ("secret", [["3", "text", "Text"], ["2", "picture", "Picture"], ["1", "text", "Text, Styled text"]]))
        self.assertEqual(rows[2][3], "one    tab\x1fline")
        self.assertNotIn("secret", str(rows))
        self.native(b"pick", b"1")
        self.assertEqual(self.puts(2)["text/html"], b"<b>one</b>")
        self.assertEqual(self.status(4), "text\t4\t\none\ttab\nline")
        self.assertEqual((self.rows()[0], [r[0] for r in self.rows()[1]]), ("1", ["1", "3", "2"]))
        for bad in (b"99", b"x"):
            self.native(b"pick", bad)
        self.native(b"pick", b"2")
        self.assertEqual(self.puts(3)["image/png"], PNG)
        self.assertTrue(self.status(5).startswith("picture\t5\tClipboard/Pasted "))
        self.native(b"wipe", b"1")
        time.sleep(.1)
        self.assertEqual((self.rows()[0], [r[0] for r in self.rows()[1]]), ("2", ["2"]))

    def test_history_ends_somewhere(self):
        for n in range(c.KEPT+5):
            self.desk.copy({c.TEXT: ("é"*3000+str(n)).encode()})
            self.status(n+1)
        now, rows = self.rows()
        self.assertEqual((now, len(rows)), (str(c.KEPT+5), c.KEPT))
        self.assertLess(max(len("\t".join(row).encode()) for row in rows), 2000)      # readRows takes lines up to 2047 bytes

    def test_a_password_has_no_other_forms(self):
        self.desk.copy({c.TEXT: b"secret", "text/html": b"<b>secret</b>"}, "sensitive")
        self.assertEqual(self.status(1), "text\t1\t\nsecret")
        self.assertEqual(self.service.held, {c.TEXT: b"secret"})

    def test_one_picture_from_native(self):
        (self.data/"Clipboard").mkdir()
        (self.data/"Clipboard/shot.png").write_bytes(PNG)
        self.native(b"files", b"Clipboard/shot.png")
        self.assertEqual({k: v for k, v in self.puts(1).items() if k != self.service.mark}, {"image/png": PNG})

    def test_nothing_outside_natives_folder(self):
        (self.data/"link").symlink_to("/etc/hostname")
        for name in (b"../run", b"/etc/hostname", b"link", b"missing"):
            self.native(b"files", name)
        self.native(b"text", b"after")
        self.assertEqual(self.puts(1)[c.TEXT], b"after")

    def test_nonsense_is_skipped(self):
        with open(self.place/"text", "wb", 0) as pipe:
            pipe.write(b"what is this, a very long line without an end")
        time.sleep(.5)
        self.native(b"text", b"after")
        self.assertEqual(self.puts(1)[c.TEXT], b"after")


class Styles(TestCase):
    def test_what_apps_send(self):
        for text, html, runs in (
                ("a b c", "<u>a b</u> c", "3:4 2:0"),
                ("x y", '<b style="font-weight:normal"><span style="font-weight:700">x</span> <span style="font-style:italic;text-decoration:underline line-through">y</span></b>', "1:1 1:0 1:14"),
                ("a\nb", "<html><head><style>p {}</style></head><body><p>a<p><strong>b</body></html>", "2:0 1:1"),
                ("\u2022 one\n2. two", "<ul><li>one</li><li><i>two</i></li></ul>", "9:0 3:2"),
                ("& \U0001f469\u200d\U0001f467", "&amp; <b>\U0001f469\u200d\U0001f467</b>", "2:0 3:1"),
                ("plain", "<p>plain</p>", ""),
                ("one two", "<!DOCTYPE html>\n<html><head><title></title></head><body><p>\n<b>one\ntwo</b></p>\n</body>\n</html>\n\0", "7:1"),
                ("safe", "<b>safe</b> rm -rf", ""),
                ("safe", '<b>safe</b><span style="display:none">more</span>', "4:1")):
            self.assertEqual(styles.runs(text, html.encode()), runs, html)

    def test_marks_that_do_not_fit(self):
        for runs in ("1:1", "3:1", "2:16", "0:1 2:1", "x", "-1:1 3:0"):
            with self.assertRaises(ValueError):
                styles.html("ab", runs)

    def test_round_trip(self):
        text = "a\tb  c\n<d>&\u00e9"          # marks begin and end at words; a space between two marks has what they share
        self.assertEqual(styles.runs(text, styles.html(text, "2:0 4:3 1:0 5:12")), "2:0 4:3 1:0 5:12")
