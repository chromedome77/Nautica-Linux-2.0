"""Reading a .pax. Nothing in it runs."""
import os
from pathlib import Path
import sys
import tempfile
import unittest
import zipfile

sys.path[:0] = [str(Path(__file__).resolve().parents[1]), str(Path(__file__).resolve().parent)]
import naut
from host.extensions import pax_format as pax
from pax_samples import make

LIMIT = dict(Key="Limit", Title="Warn above", Type="Number", Default=85, Minimum=40, Maximum=110, Unit="°C")


class Format(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.count = 0

    def made(self, *args, **more):
        self.count += 1
        return make(self.root/str(self.count), *args, **more)

    def wrong(self, path, *expected, code=False):
        with self.assertRaises(pax.Problems) as caught:
            pax.read(path, "0.4.0", code)
        for text in expected:
            self.assertIn(text, str(caught.exception))
        return caught.exception.found

    def test_complete(self):
        path = self.made(permissions={"MenuBar": "Shows the temperature.", "Folders": {"Reason": "Reads your notes.", "Access": "Read"},
                                      "Network": {"Reason": "Loads the weather.", "Hosts": ["api.example.org"]}},
                         settings=[LIMIT, dict(Key="Unit", Title="Unit", Type="Choice", Default="C", Choices=["C", "F"]),
                                   dict(Key="Loud", Title="Loud", Type="Switch", Default=False), dict(Key="Name", Title="Name", Type="Text", Default="")],
                         files={"Resources/a/b.png": b"\0", ".DS_Store": "x", "__pycache__/x.pyc": "x"})
        made = pax.read(path, "0.4.0", True)
        self.assertEqual(made.grants, {"MenuBar", "Folders:Read", "Network:api.example.org"})
        self.assertEqual(sorted(made.files), ["Info.plist", "Main.py", "Permissions.plist", "Resources/a/b.png", "Settings.plist"])
        self.assertEqual(made.values({"Limit": 200, "Unit": "F", "Loud": 1, "Old": 3}), {"Limit": 85, "Unit": "F", "Loud": False, "Name": ""})
        self.assertEqual(made.settings[0].parse("90"), 90)
        for bad in ("39", "x", "1e3", ""):
            with self.assertRaises(ValueError):
                made.settings[0].parse(bad)

    def test_packed_is_the_same(self):
        path = self.made(files={"Resources/x.txt": "hello"})
        made = pax.read(path, "0.4.0")
        packed = self.root/"Sample.pax"
        pax.pack(made.files, packed, "Sample")
        self.assertEqual(pax.read(packed, "0.4.0").digest, made.digest)
        again = self.root/"Again.pax"
        pax.pack(made.files, again, "Sample")
        self.assertEqual(packed.read_bytes(), again.read_bytes())

    def test_messages_for_people(self):
        found = self.wrong(self.made(Name=None, Version="one", Verison="1", SandboxEnabled=False), "“Name” is missing",
                           "“Version” must be a text such as 1.0", "Did you mean “Version”?", "Nothing in these files can switch that off")
        self.assertEqual(len(found), 4)
        self.wrong(self.made(NeedsPacific="9.1"), "needs Pacific-Native 9.1. This computer has 0.4.0.")
        self.wrong(self.made(EntryPoint="Other.py"), "there is no such file")
        self.wrong(self.made(EntryPoint="../Main.py"), "“EntryPoint” must be")
        self.wrong(self.made(permissions={"MenuBar": ""}), "one sentence that tells the user why")
        self.wrong(self.made(permissions={"Camera": "Films you all day."}), "“Camera” isn't known here")
        self.wrong(self.made(settings=[{**LIMIT, "Default": 5}]), "isn't a value that this setting allows")
        self.wrong(self.made(settings=[LIMIT, LIMIT]), "another setting with the key")
        self.wrong(self.made(settings=[{**LIMIT, "Minimum": 200}]), "must be smaller")
        self.wrong(self.made(files={"run.sh": "x"}), "has no place in an extension")
        self.wrong(self.made(code="while True print(1)\n"), "Python doesn't understand line 1", code=True)
        pax.read(self.made(code="while True print(1)\n"), "0.4.0")      # the desktop doesn't parse foreign code
        path = self.made()
        (path/"Permissions.plist").unlink()
        self.wrong(path, "Permissions.plist is missing")
        (path/"Permissions.plist").write_text("<plist><dict><key>MenuBar</key>")
        self.wrong(path, "isn't a readable property list")

    def test_no_property_switches_the_sandbox_off(self):
        for key in ("SandboxEnabled", "NoSandbox", "Unsafe", "RunAsRoot", "Entitlements", "Command", "Environment"):
            self.wrong(self.made(**{key: True}), f"“{key}” isn't known here")

    def test_hosts(self):
        for host in ("localhost", "127.0.0.1", "10.0.0.1", "router.local", "nas.lan", "https://example.org", "example.org/x", "a_b.org",
                     "*.example.org", "example.org:22", "EXAMPLE.org", "[::1]", "", "org", "x.home.arpa", "user@example.org", "a..org"):
            self.wrong(self.made(permissions={"Network": {"Reason": "Loads a page.", "Hosts": [host]}}), "one to five internet addresses")
        self.wrong(self.made(permissions={"Network": {"Reason": "Loads a page.", "Hosts": [["x"]]}}), "one to five")

    def test_hostile_files(self):
        path = self.made()
        (path/"Resources").mkdir()
        (path/"Resources/key").symlink_to("/etc/passwd")
        self.wrong(path, "is a link to another place")
        (path/"Resources/key").unlink()
        os.mkfifo(path/"Resources/pipe")
        self.wrong(path, "isn't an ordinary file")
        (path/"Resources/pipe").unlink()
        with (path/"Resources/big").open("wb") as file:
            file.truncate(9*1024*1024)
        self.wrong(path, "at most 8 MB")
        link = self.root/"Link.pax"
        link.symlink_to(path)
        self.wrong(link, "This is a link")
        for data in (b"", b"PK\5\6", b"not a zip", b"\0"*100):
            (self.root/"bad.pax").write_bytes(data)
            self.wrong(self.root/"bad.pax")

    def test_hostile_archives(self):
        good = pax.collect(self.made())
        def archive(change):
            path = self.root/"evil.pax"
            path.unlink(missing_ok=True)
            with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as file:
                for name, data in good.items():
                    file.writestr(name, data)
                change(file)
            return path
        for name in ("../../.bashrc", "/etc/passwd", "Resources/../../x", "a\\b"):
            self.wrong(archive(lambda f: f.writestr(name, "x")), "can't be unpacked safely")
        link = zipfile.ZipInfo("Resources/key")
        link.external_attr = 0o120777 << 16
        self.wrong(archive(lambda f: f.writestr(link, "/etc/passwd")), "is a link")
        self.wrong(archive(lambda f: f.writestr("Resources/bomb", b"\0"*(64*1024*1024))), "at most 8 MB")

    def test_texts_stay_one_clean_line(self):
        self.assertEqual(pax.clean("a\tb\nc\x1b[1m\u202ed\u200b", 20), "a b c[1md")
        self.wrong(self.made(Name="Pacific\u202e"), "“Name” must be")
        self.wrong(self.made(Name="a\nb"), "“Name” must be")

    def test_looks(self):
        plain, chosen = self.made(), self.made(Symbol="Thermometer", Color="Orange")
        self.assertEqual(pax.face(plain), ("None", "Blue"))
        self.assertEqual(pax.face(chosen), ("Thermometer", "Orange"))
        for path in (plain, chosen):
            made = pax.read(path, "0.4.0", False)
            self.assertEqual((made.symbol, made.color), pax.face(path))
        self.wrong(self.made(Symbol="../x"), "“Symbol”", "Thermometer")
        self.wrong(self.made(Color="Black"), "“Color”", "Orange")
        packed = self.root/"packed.pax"
        pax.pack(pax.collect(chosen), packed, "Sample")
        self.assertEqual(pax.face(packed), ("Thermometer", "Orange"))

    def test_looks_of_hostile_files(self):
        """Finder asks this before anybody has opened the file."""
        usual = ("None", "Blue")
        self.assertEqual(pax.face(self.made(Symbol=["Clock"], Color={"a": 1})), usual)
        chosen = self.made(Symbol="Clock", Color="Red")
        link = self.root/"link.pax"
        link.symlink_to(chosen/"Info.plist")
        self.assertEqual(pax.face(link), usual)
        inside = self.made(Symbol="Clock")
        (inside/"Info.plist").rename(self.root/"secret")
        (inside/"Info.plist").symlink_to(self.root/"secret")
        self.assertEqual(pax.face(inside), usual)
        pipe = self.root/"pipe.pax"
        os.mkfifo(pipe)
        self.assertEqual(pax.face(pipe), usual)          # and it doesn't wait for somebody to write
        for data in (b"", b"PK\x03\x04 no archive", b"\0"*4096):
            wrong = self.root/"wrong.pax"
            wrong.write_bytes(data)
            self.assertEqual(pax.face(wrong), usual)
        bomb = self.root/"bomb.pax"
        with zipfile.ZipFile(bomb, "w", zipfile.ZIP_DEFLATED) as file:
            file.writestr("Info.plist", b" "*(64*1024*1024))
        self.assertEqual(pax.face(bomb), usual)
        self.assertEqual(pax.face(self.root/"missing.pax"), usual)

    def test_more_is_more(self):
        read = pax.Permission("Folders", "Reads them.")
        write = pax.Permission("Folders", "Reads them.", write=True)
        self.assertTrue(read.grants < write.grants)
        self.assertIn("change", write.words[0])
        self.assertEqual(pax.number("1.10") > pax.number("1.9.5"), True)


if __name__ == "__main__":
    unittest.main()
