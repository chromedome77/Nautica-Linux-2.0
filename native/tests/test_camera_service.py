"""Invented cards and temporary homes only. No real camera, card or Pictures folder is opened."""
import io
import json
import os
from datetime import datetime
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import naut
from host.media import camera_files as media
from host.media import camera_service as service

try:
    from PIL import Image
except ImportError:
    Image = None


def raw(when, preview=b"\xff\xd8preview\xff\xd9", turn=1):
    """Only what a Sony header has to say, with a preview behind it."""
    text = when.strftime("%Y:%m:%d %H:%M:%S").encode()+b"\0"
    entry = lambda tag, kind, count, value: struct.pack("<HHII", tag, kind, count, value)
    exif = 8+2+5*12+4
    words = exif+2+12+4
    body = b"II*\0"+struct.pack("<IH", 8, 5)
    body += entry(274, 3, 1, turn)+entry(306, 2, 20, words)+entry(513, 4, 1, words+20)+entry(514, 4, 1, len(preview))
    body += entry(34665, 4, 1, exif)+struct.pack("<I", 0)
    body += struct.pack("<H", 1)+entry(36867, 2, 20, words)+struct.pack("<I", 0)
    return body+text+preview+b"sensor"*50


def mask(kept, count):
    return "".join(service.ALPHABET[sum(1 << b for b in range(6) if n+b in kept and n+b < count)] for n in range(0, count, 6))


class Camera(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name).resolve()
        self.home, self.card, self.run = root/"home", root/"card", root/"run"
        self.dcim = self.card/"DCIM/100MSDCF"
        for folder in (self.home, self.dcim, self.run):
            folder.mkdir(parents=True)
        self.when = datetime(2026, 12, 20, 9, 21)
        for number in (1, 2, 3):
            self.shoot(f"DSC0000{number}.ARW", raw(self.when))
        self.shoot("DSC00001.JPG", b"\xff\xd8 a photo without a date \xff\xd9")
        environment = patch.dict(os.environ, HOME=str(self.home), PACIFIC_TEST="1", PACIFIC_CAMERA=str(self.card))
        environment.start()
        self.addCleanup(environment.stop)
        self.camera = service.Controller()
        self.camera.open(self.run)
        self.addCleanup(self.camera.close)

    def shoot(self, name, data):
        path = self.dcim/name
        path.write_bytes(data)
        os.utime(path, (self.when.timestamp(),)*2)
        return path

    def ask(self, *values):
        return self.rows(self.camera.handle("\t".join(map(str, values)).encode(), lambda: False))

    @staticmethod
    def rows(text):
        found = {}
        for line in text.splitlines():
            key, *values = line.split("\t")
            found.setdefault(key, []).append(values)
        return found

    def until(self, test, seconds=10):
        limit = time.monotonic()+seconds
        while time.monotonic() < limit:
            state = self.rows(self.camera.status())
            if test(state):
                return state
            time.sleep(.01)
        self.fail("The service did not get there")

    def ready(self):
        self.ask("open")
        return self.until(lambda s: s["state"][0][1] == "ready" and s["state"][0][2] != "0" and self.camera.items)

    def listing(self):
        return self.rows((self.run/"list").read_text())

    def fingerprint(self):
        return {str(p): (p.stat().st_size, p.stat().st_mtime_ns) for p in sorted(self.card.rglob("*"))}

    def generation(self):
        return self.camera.generation

    def test_card_becomes_ready_after_open_and_eject_stays_ejected(self):
        block, udev = self.home/"block", self.home/"udev"
        (block/"sdx1").mkdir(parents=True)
        (block/"sdx1/dev").write_text("999:1")
        udev.mkdir()
        facts = udev/"b999:1"
        facts.write_text("E:ID_VENDOR=Sony\n")
        mounts = []
        scan = service.cards
        def mount(args, **kwargs):
            self.assertEqual(args, ["/usr/bin/udisksctl", "mount", "--no-user-interaction",
                                    "--options", "ro", "-b", "/dev/disk/by-diskseq/7-part1"])
            mounts.append((self.card, "999:1", "11"))
        def poll():
            self.camera.checked = 0
            self.camera.handle(b"timeout", None)
        with (patch.object(service, "testing", return_value=False),
              patch.object(service, "cards", lambda: scan(block, udev)),
              patch.object(service, "usb", return_value=("Sony ILCE-7C", 480)),
              patch.object(service, "mounted", lambda: iter(mounts)),
              patch.object(subprocess, "run", side_effect=mount) as call):
            self.ask("open")
            self.until(lambda s: self.camera.revision)
            self.assertFalse(self.camera.source)
            facts.write_text("E:ID_FS_TYPE=vfat\nE:ID_FS_LABEL=PMHOME\n")
            poll()
            call.assert_not_called()
            facts.write_text("S:disk/by-diskseq/7-part1\nE:ID_FS_TYPE=exfat\n")
            poll()
            self.until(lambda s: len(self.camera.items) == 4 and not self.camera.scanning)
            self.assertEqual(self.camera.source.name, "Sony ILCE-7C")
            poll()  # the mount appears in the next snapshot
            mounts.clear()
            poll()
            self.until(lambda s: self.camera.source is None)
            poll()
            call.assert_called_once()
            self.ask("refresh")
            self.until(lambda s: len(self.camera.items) == 4)
            self.assertEqual(call.call_count, 2)

    def test_denied_mount_and_manual_retry(self):
        with (patch.object(service, "disks", return_value=(frozenset({("999:1", "/dev/sdx1")}), ())),
              patch.object(service, "connect", side_effect=[False, True]),
              patch.object(service, "cameras", side_effect=[[], [service.Source(self.card, "Card", (self.dcim,))]])):
            self.ask("open")
            self.until(lambda s: "Refresh" in s["fault"][0][0])
            self.ask("refresh")
            state = self.until(lambda s: len(self.camera.items) == 4)
            self.assertFalse(state["fault"][0][0])

    def test_close_during_scan(self):
        paused, resume = threading.Event(), threading.Event()
        scan = media.scan
        threads = []
        def hold(*args):
            for batch in scan(*args):
                threads.append(threading.current_thread())
                paused.set()
                if not resume.wait(5):
                    raise TimeoutError
                yield batch
        with patch.object(media, "scan", hold), patch.object(threading, "excepthook") as error:
            self.ask("open")
            try:
                self.assertTrue(paused.wait(5))
                self.ask("close")
            finally:
                resume.set()
            threads[0].join(5)
            self.assertFalse(threads[0].is_alive())
            error.assert_not_called()
        self.assertFalse(self.camera.items)
        self.ready()
        self.assertEqual(len(self.camera.items), 4)

    def test_reopen_during_discovery(self):
        paused, resume = threading.Event(), threading.Event()
        threads = []
        def hold():
            threads.append(threading.current_thread())
            paused.set()
            resume.wait(5)
            return []
        with patch.object(service, "cameras", hold):
            self.ask("open")
            self.assertTrue(paused.wait(5))
        with self.camera.lock:
            workers = self.camera.workers
            self.ask("close")
            self.ask("open")
        try:
            self.ready()
        finally:
            resume.set()
        for thread in workers+threads:
            thread.join(2)
            self.assertFalse(thread.is_alive())
        self.assertEqual(len(self.camera.items), 4)

    def test_list(self):
        self.ready()
        rows = self.listing()
        self.assertEqual([r[0] for r in rows["shot"]], ["DSC00001", "DSC00002", "DSC00003"])
        self.assertEqual(rows["shot"][0][1:], ["9:21 AM", "20261220", "Sunday, December 20, 2026", "9", "0"])
        self.assertEqual([r[:2] for r in rows["file"]], [["0", "DSC00001.ARW"], ["0", "DSC00001.JPG"], ["1", "DSC00002.ARW"], ["2", "DSC00003.ARW"]])
        self.assertEqual(rows["file"][0][2:5], ["Sony RAW", "raw", "Dec 20, 2026 at 9:21 AM"])

    def test_import_checks_and_remembers(self):
        self.ready()
        before = self.fingerprint()
        self.ask("import", self.generation(), "review", "both", 0, mask({0, 2}, 3))
        state = self.until(lambda s: s["state"][0][1] == "ready" and s["summary"][0][0])
        saved = sorted(p.name for p in (self.home/"Pictures/2026-12-20").iterdir())
        self.assertEqual(saved, ["DSC00001.ARW", "DSC00001.JPG", "DSC00003.ARW"])
        self.assertTrue(state["summary"][0][0].startswith("3 downloaded, 0 already"))
        self.assertEqual(state["result"][0][0], "2 photos are in Pictures, in 2026-12-20.")
        self.assertEqual(self.fingerprint(), before)
        rows = self.listing()
        self.assertEqual([r[-1] for r in rows["file"]], ["1", "1", "0", "1"])
        self.assertEqual([r[-1] for r in rows["shot"]], ["0", "1", "0"])
        # A new session knows them, and there is nothing left to import.
        self.camera.close()
        self.ready()
        self.assertEqual([r[-1] for r in self.listing()["file"]], ["1", "1", "0", "1"])
        self.assertFalse(any(self.camera.offered(s, "both", False) for s in self.camera.shots))

    def test_never_replaces(self):
        folder = self.home/"Pictures/2026-12-20"
        folder.mkdir(parents=True)
        (folder/"DSC00002.ARW").write_text("another photo")
        self.ready()
        self.ask("import", self.generation(), "dated", "both", 0, mask({2}, 4))
        self.until(lambda s: s["summary"][0][0])
        self.assertEqual((folder/"DSC00002.ARW").read_text(), "another photo")
        self.assertEqual((folder/"DSC00002 2.ARW").read_bytes(), (self.dcim/"DSC00002.ARW").read_bytes())
        self.assertFalse([p for p in folder.iterdir() if p.name.startswith(".")])

    def test_old_and_damaged_requests(self):
        self.ready()
        old = self.generation()-1
        for request in (("import", old, "review", "both", 0, mask({0}, 3)), ("import", self.generation(), "review", "both", 0, "!"),
                        ("import", self.generation(), "review", "../x", 0, mask({0}, 3)), ("look", self.generation(), 420, "99"),
                        ("look", self.generation(), 420, "-1"), ("look", self.generation(), 9999, "0"), ("source", 7), ("choose",),
                        ("/etc/passwd",), ()):
            self.ask(*request)
        self.assertFalse(self.camera.busy or self.camera.queue)
        self.assertFalse((self.home/"Pictures").exists())
        self.assertIsNotNone(self.camera.handle(b"\xff\xfe", lambda: False))

    def test_history_is_shared(self):
        self.ready()
        file = self.home/".local/state/pacific-shell/camera-imports.json"
        file.parent.mkdir(parents=True)
        file.write_text(json.dumps({"written by Hybrid meanwhile": ["/x", 1]}))
        self.ask("import", self.generation(), "review", "both", 0, mask({1}, 3))
        self.until(lambda s: s["summary"][0][0])
        records = json.loads(file.read_text())
        self.assertIn("written by Hybrid meanwhile", records)
        self.assertEqual(sum(key.startswith("skip:") for key in records), 3)

    def test_stop_leaves_no_half_file(self):
        self.shoot("DSC00009.ARW", raw(self.when)+bytes(24*1024*1024))
        self.ready()
        gate, real = threading.Event(), media.fetch
        def slow(item, pictures, dated, stopped, progress):
            def held(part):
                gate.set()
                stopped.wait(5)
            return real(item, pictures, dated, stopped, held)
        with patch.object(media, "fetch", slow):
            self.ask("import", self.generation(), "dated", "both", 0, mask({4}, 5))
            self.assertTrue(gate.wait(5))
            self.ask("stop")
            state = self.until(lambda s: s["summary"][0][0])
        self.assertTrue(state["summary"][0][0].startswith("Stopped. 0 downloaded"))
        self.assertEqual([p for p in (self.home/"Pictures").rglob("*") if p.is_file()], [])

    def test_links_on_a_card(self):
        secret = self.home/"secret.jpg"
        secret.write_bytes(b"\xff\xd8 private")
        (self.dcim/"DSC00010.JPG").symlink_to(secret)
        self.ready()
        self.assertNotIn("DSC00010.JPG", [i.path.name for i in self.camera.items])
        with self.assertRaises(OSError):
            service.contents(self.dcim/"DSC00010.JPG")

    def test_every_answer_has_a_new_number(self):
        seen = [self.ask(command)["state"][0][-1] for command in ("open", "close", "open", "close", "open")]
        self.assertEqual(len(set(seen)), len(seen), seen)

    def test_names(self):
        self.shoot("bad\tname\nrow.JPG", b"\xff\xd8 x")
        self.ready()
        self.assertTrue(all(len(r) == 7 for r in self.listing()["file"]))
        self.assertEqual(len(self.listing()["file"]), 5)

    def test_folders(self):
        self.ready()
        self.ask("browse")
        self.assertEqual(self.rows((self.run/"folders").read_text()), {"at": [[""]], "folder": [["card"]]})
        self.ask("browse", 0)
        self.ask("browse", 0)
        self.assertEqual(self.rows((self.run/"folders").read_text()), {"at": [["DCIM"]], "folder": [["100MSDCF"]]})
        self.ask("choose")
        state = self.until(lambda s: s["state"][0][1] == "ready" and len(self.camera.items) == 4)
        self.assertEqual(state["source"][-1], ["DCIM", "folder", "1", "0"])
        self.ask("browse", "up")
        self.ask("browse", "up")
        self.assertIsNone(self.camera.place)

    def test_words(self):
        self.assertEqual([service.amount(n) for n in (1, 999, 1000, 458266, 10_400_000, 2_500_000_000)],
                         ["1 byte", "999 bytes", "1.0 kB", "458.3 kB", "10.4 MB", "2.5 GB"])
        self.assertEqual(service.chosen(mask({0, 5, 6, 12}, 13), 13), [0, 5, 6, 12])
        table = self.home/"mountinfo"
        name = service.pwd.getpwuid(os.getuid()).pw_name
        table.write_text(f"1 1 8:1 / /run/media/{name}/My\\040Card rw - exfat /dev/sda1 rw\n2 1 0:1 / /home rw - btrfs x rw\n")
        self.assertIn((Path(f"/run/media/{name}/My Card"), "8:1", "1"), list(service.mounted(table)))

    def test_pictures_folder(self):
        (self.home/".config").mkdir()
        for line, folder in (('"$HOME/Fotos"', "Fotos"), ('"/etc"', "Pictures"), ('"$HOME/../x"', "Pictures")):
            (self.home/".config/user-dirs.dirs").write_text("XDG_PICTURES_DIR="+line+"\n")
            self.assertEqual(service.pictures_folder(self.home), self.home/folder)

    @unittest.skipUnless(Image and Path("/usr/bin/bwrap").exists(), "needs Pillow and bubblewrap")
    def test_preview_is_new_and_sealed(self):
        out = io.BytesIO()
        Image.new("RGB", (900, 600), (200, 40, 40)).save(out, "JPEG", comment=b"private words")
        self.shoot("DSC00002.ARW", raw(self.when, out.getvalue(), turn=6))
        self.ready()
        self.ask("look", self.generation(), 420, "2,3")
        self.until(lambda s: s["state"][0][3] == "2", 20)
        data = (self.run/f"thumbs/{self.generation()}-2-420.jpg").read_bytes()
        with Image.open(io.BytesIO(data)) as image:
            self.assertEqual(image.size, (280, 420))
        self.assertFalse(b"private words" in data)
        self.assertEqual((self.run/f"thumbs/{self.generation()}-3-420.jpg").read_bytes(), b"")
        command = service.sealed()
        probe = command[:command.index("--")]+["--", "/usr/bin/python3", "-Ic",
            f"import os,socket;print(os.path.exists({str(self.home)!r}),os.listdir('/'));socket.create_connection(('127.0.0.1',9),1)"]
        result = subprocess.run(probe, capture_output=True, text=True, env={"PATH": "/usr/bin"})
        self.assertTrue(result.stdout.startswith("False"), result.stderr)
        self.assertNotIn("home", result.stdout)
        self.assertNotEqual(result.returncode, 0)


if __name__ == "__main__":
    unittest.main()
