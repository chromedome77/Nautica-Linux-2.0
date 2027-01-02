"""Exercise the real Native channel, substituting only the Wayland seat."""
import asyncio
from pathlib import Path
import sys
import tempfile
import time
from unittest import TestCase

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import naut
from host.desktop import clipboard_service as c
from host.desktop import clipboard_styles as styles
from host.files.variants_service import Controller as Variants

PNG = b"\x89PNG\r\n\x1a\n" + b"x"*20
CELL = "org.example.cell"


class Offer:
    def __init__(self, forms):
        self.forms, self.types, self.requests = forms, list(forms), []
        self.sensitive = "x-kde-passwordManagerHint" in forms

    async def get(self, mime, limit):
        self.requests.append(mime)
        value = self.forms[mime]
        return await value() if callable(value) else value


class Desktop:
    def open(self, changed):
        self.loop, self.changed, self.puts = asyncio.get_running_loop(), changed, []

        # Some test sandboxes block asyncio's socketpair wakeup across threads.
        def tick():
            self.timer = self.loop.call_later(.01, tick)
        tick()

    def copy(self, forms):
        offer = Offer(forms) if forms is not None else None
        self.loop.call_soon_threadsafe(self.changed, offer)
        return offer

    def put(self, forms):
        self.puts.append(forms)

    def request(self, value):
        return asyncio.run_coroutine_threadsafe(value(), self.loop)

    def finish(self):
        self.timer.cancel()


class Clipboard(TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.place, self.data = Path(folder.name)/"run", Path(folder.name)/"data"
        self.place.mkdir()
        (self.data/"Documents").mkdir(parents=True)
        self.home = Path(folder.name)/"home"
        (self.home/"Documents").mkdir(parents=True)
        self.other = Variants(self.home, True)
        self.other.mode = "read"
        self.desk = Desktop()
        self.service = c.Controller(self.other, self.desk, self.data)
        self.service.open(self.place)
        self.addCleanup(self.service.finish)
        self.revision = self.version = self.requests = 0

    def wait(self, check):
        for _ in range(300):
            if check():
                return
            time.sleep(.005)
        self.fail("No reply from the clipboard")

    def status(self, expected):
        def ready():
            try:
                header, body = (self.place/"status").read_bytes().split(b"\n", 1)
            except FileNotFoundError:
                return False
            revision = int(header.split()[1])
            forms = c.unpack(body)
            if revision <= self.revision or expected not in forms and not (expected is None and not forms):
                return False
            self.revision, self.forms = revision, forms
            return True
        self.wait(ready)
        return self.forms

    def frame(self, kind, data):
        with (self.place/"text").open("wb", 0) as pipe:
            pipe.write(b"\n%s %d\n" % (kind, len(data))+data)

    def publish(self, forms):
        self.version += 1
        self.frame(b"board", f"{self.version}\n".encode()+c.pack(forms))

    def puts(self, count):
        self.wait(lambda: len(self.desk.puts)>=count)
        self.assertEqual(len(self.desk.puts), count)
        return self.desk.puts[-1]

    def read(self, name):
        self.requests += 1
        request = f"{self.revision} {self.requests} "
        self.frame(b"read", (request+name).encode())
        file = self.place/"answer"
        self.wait(lambda: file.exists() and file.read_bytes().startswith(request.encode()))
        header, data = file.read_bytes().split(b"\n",1)
        return data if header.endswith(b" 1") else None

    def test_legacy_and_repeated_copy(self):
        (self.place/"text").write_bytes(b"text 300000\n"+b"a"*300000)
        self.assertEqual(self.puts(1)[c.TEXT], b"a"*300000)
        (self.place/"text").write_bytes(b"text 300000\n"+b"a"*300000)
        self.assertEqual(self.puts(2)["UTF8_STRING"], b"a"*300000)
        self.assertFalse((self.place/"status").exists())

    def rows(self):
        now, *rows = (self.place/"history").read_text().split("\n")[:-1]
        return now, [row.split("\t") for row in rows]

    def test_history(self):
        owner = self.desk.copy({"text/plain": b"one\ttab\nline", c.HTML: b"<b>one</b> tab<br>line", c.CUSTOM+CELL:b"\0cell"})
        self.status(c.STRING)
        self.assertEqual(owner.requests, ["text/plain"])
        self.assertEqual(self.read(c.MARKS), b"3:1 9:0")
        self.assertEqual(self.read(CELL), b"\0cell")
        self.desk.copy({c.PNG: PNG})
        self.status("public.png")
        self.publish({c.STRING:b"three"})
        self.puts(1)
        self.desk.copy({c.TEXT: b"password", "x-kde-passwordManagerHint": b"secret"})
        self.status(c.STRING)
        now, rows = self.rows()
        self.assertEqual((now, [r[:3] for r in rows]), ("secret", [["3", "text", "Text"], ["2", "picture", "Picture"], ["1", "text", "Text, Styled text"]]))
        self.assertEqual(rows[2][3], "one    tab\x1fline")
        self.assertNotIn("password", str(rows))
        self.frame(b"pick", b"1")
        restored = self.puts(2)
        self.assertEqual(restored[c.HTML], owner.forms[c.HTML])
        self.assertEqual(restored[c.CUSTOM+CELL], b"\0cell")
        self.assertEqual(self.status(c.STRING)[c.STRING], b"one\ttab\nline")
        self.assertEqual((self.rows()[0], [r[0] for r in self.rows()[1]]), ("1", ["1", "3", "2"]))
        for bad in (b"99", b"x"):
            self.frame(b"pick", bad)
        self.frame(b"pick", b"2")
        self.assertEqual(self.puts(3)[c.PNG], PNG)
        self.status("public.png")
        self.assertEqual(self.read("public.png"),PNG)
        self.frame(b"wipe", b"1")
        self.wait(lambda: len(self.rows()[1])==1)
        self.assertEqual((self.rows()[0], [r[0] for r in self.rows()[1]]), ("2", ["2"]))

    def test_history_native_styles_survive_unrequested_promise(self):
        self.publish({c.STRING:b"one", c.MARKS:b"3:1", "public.html":None})
        self.assertNotIn(c.MARKS, self.puts(1))
        self.assertFalse((self.place/"provide").exists())
        self.publish({c.STRING:b"two"})
        self.puts(2)
        self.frame(b"pick", b"1")
        self.assertIn(b"<b>one</b>",self.puts(3)[c.HTML])
        self.assertEqual(self.status(c.STRING)[c.STRING], b"one")
        self.assertEqual(self.read(c.MARKS), b"3:1")

    def test_history_rechecks_sharing(self):
        (self.home/"Documents/a").write_text("x")
        self.publish({c.PATHS:b"Pacific-Hybrid/Documents/a"})
        self.puts(1)
        self.publish({c.STRING:b"second"})
        self.puts(2)
        self.other.mode = "off"
        self.frame(b"pick", b"1")
        self.publish({c.STRING:b"after"})
        self.assertEqual(self.puts(3)[c.TEXT],b"after")

    def test_history_ends_somewhere(self):
        for n in range(c.KEPT+5):
            self.desk.copy({c.TEXT: ("é"*3000+str(n)).encode()})
            self.status(c.STRING)
        now, rows = self.rows()
        self.assertEqual((now, len(rows)), (str(c.KEPT+5), c.KEPT))
        self.assertLess(max(len("\t".join(row).encode()) for row in rows), 2000)

    def test_audio_in_both_directions(self):
        from host.media import audio_clip as ac
        from host.media import recorder_service
        rec=recorder_service.Controller(self.service,self.home,True)
        data=b"\x03\0\x42\0"*4800
        rec.replace(data)
        rec.command(["copy","5","55"])
        live=self.puts(1)
        self.assertEqual(self.status("com.microsoft.waveform-audio")[c.AUDIO_PATH],None)
        self.assertEqual(ac.decode(ac.WAV,live[ac.WAV]),data[960:10560])
        self.assertTrue(callable(live[ac.OGG]))
        self.assertEqual(ac.decode(ac.NATIVE,self.desk.request(live[ac.NATIVE]).result(2)),data[960:10560])
        self.assertEqual(self.rows()[1][0][1],"audio")
        self.assertEqual((self.data/self.read(c.AUDIO_PATH).decode()).read_bytes(),live[ac.WAV])
        self.desk.copy({"audio/x-wav":ac.wav(data)})
        self.status("com.microsoft.waveform-audio")
        rec.command(["paste"])
        self.assertEqual(rec.clip,data)
        self.desk.copy({c.TEXT:b"secret",ac.WAV:ac.wav(data),"x-kde-passwordManagerHint":b"x"})
        self.assertEqual(self.status(c.STRING),{c.STRING:b"secret"})
        with self.assertRaises(ValueError):rec.command(["paste"])
        self.frame(b"pick",b"1")
        self.status("com.microsoft.waveform-audio")
        self.assertEqual(self.puts(2)[ac.WAV],live[ac.WAV])

    def test_one_copy(self):
        owner = self.desk.copy({c.TEXT: "Grüße\r\n2".encode(), c.HTML: "<b>Grüße</b><br>2".encode(),
                                c.PNG: PNG, c.CUSTOM+CELL:b"\0\x01", "text/rtf":b"rtf"})
        self.assertEqual(self.status(c.STRING), {c.STRING:"Grüße\n2".encode(), "public.html":None, c.MARKS:None,
                         "public.png":None, c.PICTURE_PATH:None, "public.rtf":None, CELL:None})
        self.assertEqual(owner.requests, [c.TEXT])
        self.assertEqual(self.read(c.MARKS), b"5:1 2:0")
        self.assertEqual(self.read("public.html"), owner.forms[c.HTML])
        self.assertEqual(self.read(CELL), b"\0\x01")
        self.assertEqual(owner.requests, [c.TEXT,c.HTML,c.CUSTOM+CELL])
        self.assertFalse((self.data/"Clipboard").exists())
        self.desk.copy(None)
        self.assertEqual(self.puts(1), {kind:owner.forms[kind] for kind in owner.requests})
        self.assertNotIn("public.png",self.status(c.STRING))

    def test_no_orders_for_a_terminal(self):
        self.desk.copy({"UTF8_STRING": b"ls\x1b[201~\x07\tok"})
        self.assertEqual(self.status(c.STRING), {c.STRING: b"ls[201~\tok"})

    def test_cannot_forge_internal_representations(self):
        self.desk.copy({c.CUSTOM+c.PATHS:b"Desktop/x", c.CUSTOM+c.MARKS:b"1:2", c.CUSTOM+"x\ny":b"a", c.TEXT:b"hello"})
        self.assertEqual(self.status(c.STRING), {c.STRING:b"hello"})

    def test_password_not_retained(self):
        owner = self.desk.copy({c.TEXT:b"secret", c.HTML:b"secret", c.PNG:PNG, "x-kde-passwordManagerHint":b"secret"})
        self.assertEqual(self.status(c.STRING), {c.STRING:b"secret"})
        self.assertEqual(owner.requests, [c.TEXT])
        self.assertFalse(self.service.cache)
        self.desk.copy(None)
        self.status(None)
        self.assertFalse(self.desk.puts)

    def test_unknown_or_invalid_replaces_previous(self):
        self.desk.copy({c.TEXT:b"old"})
        self.status(c.STRING)
        self.desk.copy({"application/unknown":b"?"})
        self.status(None)
        self.desk.copy(None)
        self.wait(lambda: self.service.source is None)
        self.assertFalse(self.desk.puts)

    def test_promises_cached_and_serialized(self):
        self.publish({c.STRING:b"42", "public.html":None, CELL:None, "com.adobe.pdf":b"\0pdf"})
        forms = self.puts(1)
        self.assertEqual(forms[c.TEXT], b"42")
        self.assertEqual(forms["application/pdf"], b"\0pdf")
        ask = self.place/"provide"
        self.assertFalse(ask.exists())
        a,b = (self.desk.request(forms[c.HTML]) for _ in range(2))
        self.wait(ask.exists)
        self.assertEqual(ask.read_bytes(), b"1 1 public.html\n")
        self.frame(b"supply", b"1 2 1\nwrong")
        self.frame(b"supply", b"1 1 1\n<b>42</b>")
        self.assertEqual(a.result(2), b"<b>42</b>")
        self.assertEqual(b.result(2), a.result())
        custom = self.desk.request(forms[c.CUSTOM+CELL])
        self.wait(lambda: ask.read_bytes() == b"1 2 org.example.cell\n")
        self.frame(b"supply", b"1 2 1\n\0\xff")
        self.assertEqual(custom.result(2), b"\0\xff")
        self.publish({})
        self.assertEqual(self.puts(2), {})
        self.assertIsNone(self.desk.request(forms[c.HTML]).result(2))

    def test_seat_clear_revokes_native_selection(self):
        self.publish({c.STRING:b"local"})
        self.puts(1)
        self.desk.copy(None)
        self.status(None)
        self.assertEqual(len(self.desk.puts),1)

    def test_password_status_is_erased_on_native_copy(self):
        self.desk.copy({c.TEXT:b"secret","x-kde-passwordManagerHint":b"secret"})
        self.status(c.STRING)
        self.publish({c.STRING:b"safe"})
        self.puts(1)
        self.assertFalse((self.place/"status").exists())

    def test_stale_promise_and_late_supply(self):
        self.publish({"public.png":None})
        old = self.desk.request(self.puts(1)[c.PNG])
        self.wait((self.place/"provide").exists)
        self.publish({c.STRING:b"new"})
        self.frame(b"supply", b"1 1 1\nold")
        self.assertEqual(self.puts(2)[c.TEXT],b"new")
        self.wait(old.done)
        self.assertTrue(old.cancelled() or old.result() is None)

    def test_new_offer_cancels_slow_owner(self):
        async def delayed():
            await asyncio.sleep(30)
        first = self.desk.copy({c.TEXT:delayed})
        self.wait(lambda: first.requests)
        self.desk.copy({c.TEXT:b"new"})
        self.assertEqual(self.status(c.STRING), {c.STRING:b"new"})

    def test_preview_copy_preserves_a_newer_selection(self):
        def put(data, version):
            asyncio.run_coroutine_threadsafe(self.service.copy_picture(data,version),self.desk.loop).result(2)
        version=self.service.count
        put(PNG,version)
        self.status("public.png")
        self.assertEqual(self.puts(1),{c.PNG:PNG})
        self.assertEqual(self.read("public.png"),PNG)
        put(PNG+b"late",version)
        with self.assertRaises(ValueError):
            put(b"bad",self.service.count)
        self.assertEqual(self.puts(1),{c.PNG:PNG})

    def test_picture_is_a_file_only_when_pasted(self):
        for png in (PNG, PNG+b"2"):
            self.desk.copy({c.PNG:png})
            self.status("public.png")
            self.assertEqual(self.read("public.png"),png)
            path = self.data/self.read(c.PICTURE_PATH).decode()
            self.assertEqual(path.read_bytes(),png)
            self.assertEqual(path.stat().st_mode & 0o777,0o600)
            self.assertEqual(list(path.parent.iterdir()), [path])

    def test_files_both_ways(self):
        (self.data/"Documents/a b.txt").write_text("x")
        (self.home/"Documents/Grüße.txt").write_text("x")
        (self.home/"Documents/Folder").mkdir()
        names = "Documents/a b.txt\nPacific-Hybrid/Documents/Grüße.txt\nPacific-Hybrid/Documents/Folder".encode()
        self.publish({c.PATHS:names})
        forms = self.puts(1)
        self.assertEqual(forms[c.TEXT],"a b.txt\nGrüße.txt\nFolder".encode())
        self.assertTrue(self.desk.request(forms[c.FILES]).result(1).decode().split("\r\n")[0].endswith("/Documents/a%20b.txt"))
        self.assertTrue(self.desk.request(forms[c.COPIED]).result(1).startswith(b"copy\nfile:///"))
        self.desk.copy(forms)
        self.assertEqual(self.status(c.PATHS), {c.PATHS:names})

    def test_clipboard_rechecks_permission_and_replacement_at_paste(self):
        file = self.home/"Documents/a"
        file.write_text("x")
        self.publish({c.PATHS:b"Pacific-Hybrid/Documents/a"})
        forms = self.puts(1)
        self.other.mode = "off"
        for mime in (c.FILES,c.COPIED,c.PORTAL):
            with self.assertRaises(c.v.Problem):
                self.desk.request(forms[mime]).result(1)
        self.other.mode = "read"
        file.rename(file.with_suffix(".old"))
        file.write_text("y")
        for mime in (c.FILES,c.COPIED,c.PORTAL):
            with self.assertRaises(ValueError):
                self.desk.request(forms[mime]).result(1)

    def test_history_uses_a_new_transfer_per_paste(self):
        (self.data/"Documents/one").write_text("x")
        self.publish({c.PATHS:b"Documents/one"})
        self.puts(1)
        self.publish({c.STRING:b"second"})
        self.puts(2)
        self.frame(b"pick", b"1")
        forms = self.puts(3)
        self.assertEqual(self.status(c.PATHS)[c.PATHS],b"Documents/one")
        self.assertNotIn(c.PORTAL, self.service.history[0][2])
        keys = iter([b"first",b"second"])
        self.service.exports.register = lambda fds:next(keys)
        for expected in [b"first",b"second"]:
            self.assertEqual(self.desk.request(forms[c.PORTAL]).result(1), expected)

    def test_no_files_of_hybrid_without_sharing(self):
        (self.home/"Documents/a").write_text("x")
        self.other.mode = "off"
        self.publish({c.PATHS:b"Pacific-Hybrid/Documents/a"})
        self.publish({c.STRING:b"after"})
        self.assertEqual(self.puts(1)[c.TEXT],b"after")

    def test_restricted_paths_are_only_text(self):
        (self.home/"secret").write_text("x")
        (self.home/"Documents/.hidden").write_text("x")
        (self.home/"Documents/link").symlink_to("/etc/hostname")
        for path in ("/etc/hostname", self.home/"secret", self.home/"Documents/.hidden", self.home/"Documents/link",
                     self.home/"Documents/../secret",self.home,self.data):
            uri = f"file://{path}\r\n".encode()
            self.desk.copy({c.FILES:uri,c.TEXT:b"name"})
            self.assertEqual(self.status(c.STRING),{c.STRING:b"name"})
        self.desk.copy(None)
        self.assertEqual(self.puts(1)[c.FILES],uri)

    def test_saved_screenshot_offers_both_pixels_and_file(self):
        for count,folder in enumerate(("Screenshots","Desktop"),1):
            (self.data/folder).mkdir(exist_ok=True)
            name=folder+"/Screenshot at 9.00 PM.png"
            shot=self.data/name
            shot.write_bytes(PNG)
            self.publish({c.PATHS:name.encode()})
            forms=self.puts(count)
            self.assertEqual(forms[c.PNG],PNG)
            self.assertEqual(self.desk.request(forms[c.FILES]).result(1), (shot.as_uri()+"\r\n").encode())
            self.assertEqual(shot.read_bytes(),PNG)

    def test_one_picture_from_native(self):
        (self.data/"Clipboard").mkdir()
        (self.data/"Clipboard/shot.png").write_bytes(PNG)
        self.frame(b"files",b"Clipboard/shot.png")
        self.assertEqual(self.puts(1),{c.PNG:PNG})

    def test_nothing_outside_natives_folder(self):
        (self.data/"Documents/link").symlink_to("/etc/hostname")
        for name in (b"../run", b"/etc/hostname", b"Documents/link", b"missing", b"Preferences.txt"):
            self.publish({c.PATHS:name})
        self.publish({c.STRING:b"after"})
        self.assertEqual(self.puts(1)[c.TEXT], b"after")

    def test_nonsense_is_skipped(self):
        for payload in (b"text/plain 0\n",b"id 2\nx",b"bad -2\n",b"x 1\nyx 0\n"):
            with self.assertRaises(ValueError):
                c.unpack(payload)
        packet = b"1\n"+c.pack({c.STRING:b"after"})
        (self.place/"text").write_bytes(b"what is this, a very long line without an end\nboard 6\nbroken\nboard %d\n" % len(packet)+packet)
        self.assertEqual(self.puts(1)[c.TEXT],b"after")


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
