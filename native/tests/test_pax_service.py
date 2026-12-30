"""What Pacific allows, remembers and takes back. The sandbox is a stand-in here; test_pax_box.py tries the real one."""
import json
import os
from pathlib import Path
import plistlib
import socket
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

sys.path[:0] = [str(Path(__file__).resolve().parents[1]), str(Path(__file__).resolve().parent)]
import naut
from host.extensions import pax_service as service
from host.system import governor
from host.extensions import pax_format as pax
from pax_samples import make


class FakeBox:
    """Plays one extension. The test speaks through its socket and decides how it ends."""
    made = []

    def __init__(self, code, entry, folders=(), output=None):
        self.code, self.entry = code, entry
        self.folders = [(name, os.readlink(f"/proc/self/fd/{fd}"), write) for name, fd, write in folders]
        self.socket, self.other = socket.socketpair(socket.AF_UNIX, socket.SOCK_SEQPACKET)
        self.socket.setblocking(False)
        self.other.settimeout(2)
        self.pidfd, self.ending = os.pipe()
        self.why, self.closed, self.load, self.memory, self.paused, self.number = "", False, 0.5, 9*2**20, False, 0
        FakeBox.made.append(self)

    def watch(self, now): return 2
    def listen(self): return ""
    def reason(self): return self.why

    def close(self):
        if not self.closed:
            self.closed = True
            self.socket.close()
            os.close(self.pidfd)
            os.close(self.ending)
            self.other.close()

    def crash(self, why="ValueError: oops"):
        self.why = why
        os.write(self.ending, b"x")

    def say(self, do, **more):
        self.number += 1
        self.other.send(json.dumps({"id": self.number, "do": do, **more}).encode())

    def hear(self):
        return json.loads(self.other.recv(65536))


class Base(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)/"home"
        self.home.mkdir()
        self.sources = Path(tmp.name)/"sources"
        self.examples = Path(tmp.name)/"none"
        FakeBox.made = []
        for mock in (patch.object(service, "audit"), patch.object(service, "TRIAL", 60)):
            mock.start()
            self.addCleanup(mock.stop)
        self.count = 0
        self.service = None
        self.begin()
        self.addCleanup(lambda: self.service and self.service.close())

    def begin(self):
        if self.service:
            self.service.close()
        self.count += 1
        folder = self.home.parent/f"channel{self.count}"
        folder.mkdir()
        self.service = service.Service(folder, self.home, "0.4.0", self.examples, FakeBox)
        self.service.open()

    def turn(self, until=lambda: False, seconds=0.3):
        end = time.monotonic()+seconds
        while time.monotonic() < end and not until():
            self.service.step(0.02)

    def ask(self, *fields):
        self.service.requests(("\t".join(fields)+"\n").encode())

    def rows(self, kind):
        return [row.split("\t")[1:] for row in self.service.text().splitlines() if row.split("\t")[0] == kind]

    def offer(self, path):
        self.service.ticket = None
        said = self.service.said
        self.service.offer(path)
        self.turn(lambda: self.service.ticket or self.service.said != said, 3)
        return self.rows("ask")

    def install(self, version="1.0", permissions=None, **more):
        path = make(self.sources/f"{version}-{time.monotonic_ns()}", permissions=permissions, Version=version, **more)
        asked = self.offer(path)
        self.assertTrue(asked, self.service.said)
        self.ask("confirm", asked[0][0])
        return FakeBox.made[-1] if FakeBox.made else None

    def item(self):
        return self.service.store.items["org.example.sample"]



class Places(Base):
    def test_the_desktops_own_files_are_never_offered(self):
        own = self.home/".local/share/pacific-native"
        for name in ("Documents", "Preferences", "Unsaved", "Trash", "Later"):
            (own/name).mkdir(parents=True)
        for name in ("Pictures", "Trash", "bin", ".ssh", "Desktop"):
            (self.home/name).mkdir()
        self.assertEqual(set(self.service.store.places(True)), {"home:Pictures", "home:Trash", "native:Documents"})
        self.assertEqual(set(self.service.store.places()), {"home:Pictures", "home:Trash", "home:Desktop", "native:Documents"})
        self.install(permissions={"Folders": {"Reason": "Sorts your files.", "Access": "ReadWrite"}})
        self.ask("folder", "org.example.sample", "add", "native:Preferences")
        self.assertEqual(self.item()["Folders"], [])


class Looks(Base):
    def test_finder_only_learns_about_its_own_files(self):
        downloads = self.home/".local/share/pacific-native/Downloads"
        downloads.mkdir(parents=True)
        make(downloads, name="A.pax", Symbol="Sun", Color="Teal")
        make(self.home, name="B.pax", Symbol="Moon", Color="Red")
        (downloads/"Up").symlink_to(self.home)
        self.ask("files", "Downloads/A.pax", "Downloads/Up/B.pax", "../../../B.pax", "/etc/passwd", "Downloads/../A.pax", "Downloads/None.txt")
        self.turn(lambda: self.service.faces, 3)
        self.assertEqual(self.rows("file"), [["Downloads/A.pax", "Sun", "Teal"]])
        self.assertFalse(FakeBox.made)
        self.ask("files")
        self.turn(lambda: not self.service.faces, 3)
        self.assertEqual(self.rows("file"), [])


class Longest(Base):
    def test_nothing_that_is_agreed_to_is_cut_off(self):
        """The longest texts that the format allows, in letters of four bytes."""
        hosts = [f"{n}{'a'*60}.{'b'*30}.example"[:100].strip(".") for n in range(5)]
        hosts = [host+"x"*(100-len(host)) for host in hosts]
        wide = "\U00020000"
        permissions = {"Network": {"Reason": wide*160, "Hosts": hosts}, "Folders": {"Reason": wide*160, "Access": "ReadWrite"},
                       "Notifications": wide*160}
        settings = [{"Key": "K"+"k"*31, "Title": wide*60, "Type": "Choice", "Default": f"{wide*39}0", "Choices": [f"{wide*39}{n}" for n in range(8)]}]
        path = make(self.sources, permissions=permissions, settings=settings, Name=wide*40, Description=wide*160, Author=wide*60)
        asked = self.offer(path)
        self.assertTrue(asked, self.service.said)
        grants = self.rows("grant")
        self.assertEqual(len(grants), 3)
        self.assertTrue(all(len(row) == 4 and row[2] == wide*160 for row in grants))
        self.assertTrue(any(row[0].endswith(", ".join(hosts)) for row in grants))
        self.ask("confirm", asked[0][0])
        (self.home/"Downloads").mkdir()
        self.item()["Note"] = wide*260
        rows = [row.split("\t") for row in self.service.text().splitlines()]
        self.assertLess(max(len("\t".join(row).encode()) for row in rows), 2000)
        self.assertEqual({row[0]: len(row) for row in rows}, {"state": 3, "say": 3, "extension": 15, "permission": 3, "setting": 16, "folder": 4})
        setting = next(row for row in rows if row[0] == "setting")
        self.assertIn(setting[4], setting[8:])


class Consent(Base):
    def test_nothing_runs_before_the_answer(self):
        path = make(self.sources, permissions={"Sensors": "Reads the temperature."})
        nonce = self.offer(path)[0][0]
        self.assertEqual(self.rows("grant"), [["Read the temperatures of this computer", "", "Reads the temperature.", "0"]])
        self.assertFalse(FakeBox.made)
        self.ask("confirm", "0"*24)
        self.assertFalse(FakeBox.made)
        self.assertIn("no longer valid", self.rows("say")[0][1])
        self.ask("confirm", nonce)                      # a wrong answer uses the question up
        self.assertFalse(FakeBox.made)
        nonce = self.offer(path)[0][0]
        (path/"Main.py").write_text("changed after the question")
        self.ask("confirm", nonce)
        self.assertEqual((FakeBox.made[0].code/"Main.py").read_text(), "import pacific\npacific.wait()\n")
        self.ask("confirm", nonce)
        self.assertEqual(len(FakeBox.made), 1)

    def test_an_update_that_wants_more_says_so(self):
        self.install("1.0", {"MenuBar": "Shows the temperature."})
        self.offer(make(self.sources/"new", Version="1.1", permissions={"MenuBar": "Shows the temperature.", "Network": {
            "Reason": "Loads the weather.", "Hosts": ["api.example.org"]}}))
        self.assertEqual(self.rows("ask")[0][2:4], ["1.1", "1.0"])
        self.assertEqual([row[3] for row in self.rows("grant")], ["0", "1"])
        self.assertEqual(self.item()["Versions"][self.item()["Current"]]["Allowed"], ["MenuBar"])
        self.ask("cancel")
        self.assertFalse(self.rows("ask"))

    def test_changed_files_do_not_start(self):
        box = self.install()
        (box.code/"Main.py").write_text("import os")
        self.ask("off", "org.example.sample")
        self.ask("on", "org.example.sample")
        self.assertEqual(len(FakeBox.made), 1)
        self.assertIn("Its files were changed", self.rows("extension")[0][4])

    def test_a_forged_consent_is_not_enough(self):
        self.install(permissions={"MenuBar": "Shows the temperature."})
        self.service.close()
        store, self.service = self.service.store, None
        doc = plistlib.loads(store.file.read_bytes())
        item = doc["Extensions"]["org.example.sample"]
        item["Versions"][item["Current"]]["Allowed"] = []
        store.file.write_bytes(plistlib.dumps(doc, fmt=plistlib.FMT_BINARY))
        self.begin()
        self.assertEqual(len(FakeBox.made), 1)
        self.assertIn("more than you allowed", self.rows("extension")[0][4])

    def test_private_files(self):
        self.install()
        store = self.service.store
        self.assertEqual(store.file.stat().st_mode & 0o777, 0o600)
        self.assertEqual(store.copies.stat().st_mode & 0o777, 0o700)
        os.chmod(store.file, 0o644)
        self.begin()
        self.assertEqual(self.rows("state")[0][0], "error")
        self.ask("on", "org.example.sample")
        self.assertFalse(self.service.running)

    def test_one_session_at_a_time(self):
        folder = self.home.parent/"second"
        folder.mkdir()
        other = service.Service(folder, self.home, "0.4.0", self.examples, FakeBox)
        self.addCleanup(other.close)
        other.open()
        self.assertEqual(other.state, "busy")

    def test_nonsense_from_the_desktop(self):
        for packet in (b"\n", b"on\n", b"on\torg.other\n", b"\xff\xfe\n", b"ask\t../x\n", b"open\t../../x.pax\n", b"open\tDownloads/.x.pax\n",
                       b"confirm\n", b"set\ta\tb\n", b"folder\ta\tadd\tx\n", b"button\tx\t0\n", b"unknown\n", b"close\n", b"a"*9000):
            self.service.requests(packet+b"\n")
        self.assertFalse(FakeBox.made)
        self.assertEqual(self.service.state, "ready")


class Wishes(Base):
    def test_permission_not_given(self):
        box = self.install()
        for do, more in (("menu", {"text": "x"}), ("notify", {"title": "x"}), ("temperatures", {}), ("memory", {}),
                         ("load", {"url": "https://example.org/"})):
            box.say(do, **more)
            self.turn(seconds=0.05)
            answer = box.hear()
            self.assertEqual(answer.get("error"), "permission", do)
        self.assertFalse(self.rows("menu") or self.rows("notice"))

    def test_each_permission_opens_one_thing(self):
        box = self.install(permissions={"MenuBar": "Shows the temperature."})
        box.say("menu", text="52°\t\n"+"x"*50, lines=["a\tb"]*20, buttons=["Reset"])
        self.turn(seconds=0.05)
        self.assertNotIn("error", box.hear())
        self.assertEqual(self.rows("menu"), [["52° "+"x"*20]])
        self.assertEqual(self.rows("line"), [["a b"]]*8)
        self.ask("button", "org.example.sample", "0")
        self.assertEqual(box.hear(), {"event": "button", "value": "Reset"})
        self.ask("button", "org.example.sample", "7")
        box.say("memory")
        self.turn(seconds=0.05)
        self.assertEqual(box.hear()["error"], "permission")

    def test_sensors_and_memory(self):
        box = self.install(permissions={"Sensors": "Reads the temperature.", "Memory": "Reads the memory."})
        with (patch.object(service, "temperatures", return_value=[{"name": "x", "kind": "processor", "celsius": 50.0}]),
              patch.object(service, "graphics", return_value=[{"name": "nvidia", "kind": "graphics", "celsius": 41.0}])):
            box.say("temperatures")
            self.turn(seconds=0.2)
        self.assertEqual({t["kind"]: t["celsius"] for t in box.hear()["value"]}, {"processor": 50.0, "graphics": 41.0})
        box.say("memory")
        self.turn(seconds=0.05)
        value = box.hear()["value"]
        self.assertTrue(0 < value["available"] < value["total"])

    def test_the_temperature_of_nvidias_cards(self):
        cards = self.home/"cards"
        self.assertEqual(service.graphics(cards), [])
        state = cards/"0000:02:00.0/power/runtime_status"
        state.parent.mkdir(parents=True)
        for text, told, seen in (("active", 41, [41.0]), ("suspended", 41, []), ("active", -1, [])):
            state.write_text(text+"\n")
            with patch.object(governor.gpu,"sample",return_value=(["gpu",0,0,0,told],{})) as asked:
                self.assertEqual([t["celsius"] for t in service.graphics(cards)], seen)
            self.assertEqual(asked.called, text == "active")
        with patch.object(governor.gpu,"sample",return_value=(None,{})):
            state.write_text("active\n")
            self.assertEqual(service.graphics(cards), [])

    def test_addresses(self):
        hosts = ("api.example.org",)
        for url in ("https://api.example.org/x?y=1", "https://api.example.org:443/"):
            self.assertEqual(service.allowed_address(url, hosts), url)
        for url in ("http://api.example.org/", "https://example.org/", "https://api.example.org.evil.org/", "file:///etc/passwd", "",
                    "https://api.example.org@evil.org/", "https://evil.org/@api.example.org", "https://api.example.org:22/",
                    "https://user:secret@api.example.org/", "https://api.example.org/\r\nX: y", "https://[::1]/", "https://api.example.org\\@evil.org/",
                    "https://api.example.org/"+"x"*3000):
            with self.assertRaises(service.Refused, msg=url):
                service.allowed_address(url, hosts)

    def test_pages_arrive_as_files(self):
        box = self.install(permissions={"Network": {"Reason": "Loads the weather.", "Hosts": ["api.example.org"]}})
        with patch.object(service, "load", return_value=b"page"*100000) as load:
            box.say("load", url="https://evil.org/")
            self.turn(seconds=0.1)
            load.assert_not_called()
            self.assertEqual(box.hear()["error"], "permission")
            box.say("load", url="https://api.example.org/")
            self.turn(seconds=0.2)
        _, files, _, _ = socket.recv_fds(box.other, 65536, 1)
        with open(files[0], "rb") as file:
            self.assertEqual(len(file.read()), 400000)

    def test_too_many_notifications(self):
        box = self.install(permissions={"Notifications": "Warns you."})
        answers = []
        for _ in range(5):
            box.say("notify", title="Hot", text="Very")
            self.turn(seconds=0.03)
            answers.append(box.hear().get("error"))
        self.assertEqual(answers, [None, None, None, "often", "often"])
        self.assertEqual(self.rows("notice")[0][1:], ["Sample", "Hot – Very"])

    def test_a_flood_waits_and_nonsense_is_refused(self):
        box = self.install()
        for data in (b"x", b"[]", b"{}", b'{"id":[],"do":"hello"}', b'{"id":1,"do":5}', b'{"id":1,"do":"exec"}', b"["*9000, b"x"*20000,
                     b'{"id":1,"do":"hello","interface":9}'):
            box.other.send(data)
            self.turn(seconds=0.03)
            self.assertEqual(box.hear()["error"], "form")
        with patch.object(self.service, "wish", return_value=None) as wish:
            for n in range(60):
                box.say("memory")
            self.turn(seconds=0.5)
            self.assertLess(wish.call_count, 30)
        self.assertIn("org.example.sample", self.service.running)

    def test_one_that_does_not_listen_is_stopped(self):
        box = self.install(settings=[dict(Key="N", Title="N", Type="Number", Default=1, Minimum=0, Maximum=9)])
        for n in range(3000):
            self.ask("set", "org.example.sample", "N", str(n % 10))
            if box.closed:
                break
        self.assertTrue(box.closed)
        self.assertIn("didn't listen", self.rows("extension")[0][4])


class Versions(Base):
    def crash(self, box, why="ValueError: oops"):
        box.crash(why)
        self.turn(lambda: box.closed, 1)

    def test_three_crashes(self):
        with patch.object(service, "DELAYS", (0.01, 0.01)):
            box = self.install()
            for n in range(3):
                self.crash(FakeBox.made[-1])
                self.turn(lambda: len(FakeBox.made) == n+2, 0.3)
        self.assertEqual(len(FakeBox.made), 3)
        self.assertFalse(self.item()["On"])
        self.assertEqual(self.item()["Note"], "Stopped after three crashes. ValueError: oops")
        self.assertIn("three crashes", self.rows("notice")[0][2])
        self.begin()
        self.assertEqual(len(FakeBox.made), 3)          # nor at the next login
        self.ask("on", "org.example.sample")
        self.assertEqual(len(FakeBox.made), 4)

    def test_a_proper_end_is_no_crash(self):
        self.crash(self.install(), "")
        self.assertEqual(self.rows("extension")[0][3:5], ["off", "It has finished its work."])
        self.assertTrue(self.item()["On"])

    def test_a_bad_update_goes_back_once(self):
        self.install("1.0")
        self.crash(self.install("1.1"))
        self.assertEqual(self.rows("extension")[0][2:4], ["1.0", "running"])
        self.assertIn("Version 1.1 failed right after the update, so 1.0 is back", self.rows("extension")[0][4])
        self.assertEqual(self.item()["Previous"], "")
        self.assertEqual(len(list(self.service.store.copies.iterdir())), 1)
        self.crash(FakeBox.made[-1])                    # the old one crashes too: an ordinary crash, no going to and fro
        self.assertEqual(self.rows("extension")[0][2:4], ["1.0", "waiting"])

    def test_after_a_minute_an_update_is_trusted(self):
        self.install("1.0")
        with patch.object(service, "TRIAL", 0.05):
            box = self.install("1.1")
            self.turn(seconds=0.15)
        self.assertFalse(self.item()["Trial"])
        self.crash(box)
        self.assertEqual(self.rows("extension")[0][2:4], ["1.1", "waiting"])

    def test_restore_and_settings(self):
        number = dict(Key="N", Title="N", Type="Number", Default=1, Minimum=0, Maximum=9)
        self.install("1.0", settings=[number])
        self.ask("set", "org.example.sample", "N", "7")
        self.ask("set", "org.example.sample", "N", "70")
        self.assertIn("doesn't fit", self.rows("say")[0][1])
        box = self.install("1.1", settings=[number])
        self.assertEqual(self.rows("setting")[0][3], "7")
        self.assertEqual(self.rows("extension")[0][7], "1.0")
        self.ask("restore", "org.example.sample")
        self.assertTrue(box.closed)
        self.assertEqual(self.rows("extension")[0][2:4], ["1.0", "running"])
        self.assertEqual(self.rows("extension")[0][7], "1.1")
        self.ask("restore", "org.example.sample")
        self.assertEqual(self.rows("extension")[0][2], "1.1")
        self.begin()
        self.assertEqual(self.rows("setting")[0][3], "7")

    def test_login(self):
        self.install(RunsAtLogin=False)
        self.begin()
        self.assertEqual(len(FakeBox.made), 1)
        self.install("1.1", RunsAtLogin=True)
        with patch.dict(os.environ,PACIFIC_SAFE_MODE="gpu"):
            self.begin()
            self.assertEqual(len(FakeBox.made),2)
        self.begin()
        self.assertEqual(len(FakeBox.made), 3)

    def test_remove(self):
        box = self.install()
        self.ask("remove", "org.example.sample")
        self.assertTrue(box.closed)
        self.assertFalse(self.rows("extension") or list(self.service.store.copies.iterdir()))


class Folders(Base):
    READ = {"Folders": {"Reason": "Reads your notes.", "Access": "Read"}}
    WRITE = {"Folders": {"Reason": "Sorts your notes.", "Access": "ReadWrite"}}

    def setUp(self):
        super().setUp()
        for name in ("Notes", "Desktop", "bin", ".ssh", "Applications", ".local/share/pacific-native/Documents", ".local/share/pacific-native/Trash"):
            (self.home/name).mkdir(parents=True, exist_ok=True)
        (self.home/"Link").symlink_to("/etc")

    def names(self):
        return {row[0] for row in self.rows("folder")}

    def test_only_what_the_user_chose(self):
        box = self.install(permissions=self.READ)
        self.assertEqual(box.folders, [])
        self.assertEqual(self.names(), {"home:Notes", "home:Desktop", "native:Documents"})
        for bad in ("home:.ssh", "home:../x", "home:Link", "home:bin", "home:", "/etc", "native:Trash"):
            self.ask("folder", "org.example.sample", "add", bad)
        self.assertEqual(self.item()["Folders"], [])
        self.ask("folder", "org.example.sample", "add", "home:Notes")
        self.assertTrue(box.closed)
        self.assertEqual(FakeBox.made[-1].folders, [("Notes", str(self.home/"Notes"), False)])
        self.ask("folder", "org.example.sample", "remove", "home:Notes")
        self.assertEqual(FakeBox.made[-1].folders, [])

    def test_a_folder_that_became_a_link_is_left_out(self):
        self.install(permissions=self.READ)
        self.ask("folder", "org.example.sample", "add", "home:Notes")
        (self.home/"Notes").rmdir()
        (self.home/"Notes").symlink_to(self.home/".ssh")
        self.begin()
        self.assertEqual(FakeBox.made[-1].folders, [])

    def test_reading_does_not_become_writing(self):
        self.install("1.0", self.READ)
        self.ask("folder", "org.example.sample", "add", "home:Desktop")
        self.install("1.1", self.WRITE)
        self.assertEqual(FakeBox.made[-1].folders, [])
        self.assertNotIn("home:Desktop", self.names())
        self.ask("folder", "org.example.sample", "add", "home:Notes")
        self.assertEqual(FakeBox.made[-1].folders[0][2], True)
        self.ask("restore", "org.example.sample")
        self.assertEqual(FakeBox.made[-1].folders[0][2], False)
        self.ask("restore", "org.example.sample")
        self.assertEqual(FakeBox.made[-1].folders, [])


class Offers(Base):
    def test_found_in_downloads_and_opened_from_finder(self):
        make(self.home/"Downloads", name="One.pax")
        make(self.home/".local/share/pacific-native/Documents", name="Two.pax", Name="Two", Identifier="org.example.two")
        make(self.home/"Downloads", name="Bad.pax", Name=None)
        self.ask("list")
        self.turn(lambda: self.service.found, 2)
        found = {row[1]: row for row in self.rows("found")}
        self.assertEqual({name: row[4] for name, row in found.items()}, {"Sample": "install", "Two": "install", "Bad.pax": "problem"})
        self.ask("open", "Documents/Two.pax")
        self.turn(lambda: self.service.ticket, 2)
        self.assertEqual(self.rows("ask")[0][1], "Two")
        self.ask("ask", found["Sample"][0])
        self.turn(lambda: self.rows("ask")[0][1] == "Sample", 2)
        self.ask("confirm", self.rows("ask")[0][0])
        self.turn(lambda: "Sample" not in {row[1] for row in self.rows("found")}, 2)
        self.assertNotIn("Sample", {row[1] for row in self.rows("found")})

    def test_figures_only_while_somebody_looks(self):
        self.install()
        self.assertEqual(self.rows("extension")[0][5:7], ["", ""])
        self.ask("watch", "on")
        self.assertEqual(self.rows("extension")[0][5:7], ["50", "9"])


if __name__ == "__main__":
    unittest.main()
