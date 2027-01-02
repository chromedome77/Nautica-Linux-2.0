"""Preview's host side. Drawn photos in temporary homes only."""
import asyncio
import io
import json
import threading
import os
from pathlib import Path
import struct
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import naut
from host.media import photo_service as service

try:
    import numpy
    from PIL import Image
except ImportError:
    numpy = Image = None


class Recipes(unittest.TestCase):
    def test_round_trip_and_damage(self):
        recipe = {**service.fresh(), "exposure": .25, "look": "noir", "curve": [[0, .1], [.4, .6], [1, 1]], "quarters": 3,
                  "flip": True, "angle": -12.3, "crop": [.1, .2, .9, .8]}
        self.assertEqual(service.unpack(service.pack(recipe)), recipe)
        self.assertEqual(service.pack(service.fresh()), "0,0,0,0,0,0,0,0,0,0,0,0,0,0;none;0:0,1000:1000;0;0;0;0,0,1000000,1000000")
        for text in ("", "1;2", "0;none;0:0,1000:1000;0;0;0;0,0,1,1", "x"):
            with self.assertRaises(ValueError):
                service.unpack(text)
        odd = service.clean({"exposure": float("nan"), "contrast": 9, "look": "x", "curve": [[0, 0]], "crop": [1, 1, 0, 0]})
        self.assertEqual((odd["exposure"], odd["contrast"], odd["look"], odd["crop"]), (0, 1, "none", [0, 0, 1, 1]))
        self.assertEqual(service.clean(None), service.fresh())


@unittest.skipUnless(Image and Path("/usr/bin/bwrap").exists(), "needs python-numpy, python-pillow and bubblewrap")
class Preview(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name).resolve()
        self.home, self.run = root/"home", root/"run"
        self.day = self.home/"Pictures/2026-12-20"
        self.day.mkdir(parents=True)
        self.run.mkdir()
        self.photo = self.day/"One.jpg"
        ramp = numpy.linspace(40, 210, 320).astype(numpy.uint8)
        pixels = numpy.stack([numpy.tile(ramp, (200, 1)), numpy.full((200, 320), 90, numpy.uint8), numpy.tile(ramp[::-1], (200, 1))], 2)
        Image.fromarray(pixels).save(self.photo, quality=95, comment=b"kept by nobody")
        self.before = self.photo.read_bytes()
        environment = patch.dict(os.environ, HOME=str(self.home), PACIFIC_TEST="1", PACIFIC_PHOTO_CPU=os.getenv("PACIFIC_PHOTO_CPU", "1"))
        environment.start()
        self.addCleanup(environment.stop)
        os.environ.pop("XDG_DATA_HOME", None)
        self.preview = service.Controller()
        self.preview.open(self.run)
        self.addCleanup(self.preview.close)

    def ask(self, *values):
        self.assertIsNone(self.preview.handle("\t".join(map(str, values)).encode(), lambda: False))
        return self.status()

    def status(self):
        rows = {}
        for line in (self.run/"status").read_text().splitlines():
            name, *values = line.split("\t")
            rows.setdefault(name, []).append(values)
        return rows

    def until(self, true, seconds=20):
        end = time.monotonic()+seconds
        while time.monotonic() < end:
            found = self.status()
            if true(found):
                return found
            time.sleep(.01)
        self.fail(f"never happened: {self.status()}")

    def start(self, name="One.jpg"):
        self.ask("browse")
        self.ask("browse", "up")
        folders = (self.run/"folders").read_text().splitlines()
        self.assertEqual(folders[:2], ["at\t", "folder\t2026-12-20"])
        listing = self.ask("browse", 0)["state"][0][3]
        photos = [r.split("\t")[1] for r in (self.run/"folders").read_text().splitlines() if r.startswith("photo")]
        self.ask("open", listing, photos.index(name))
        return self.until(lambda s: s["state"][0][1] in ("ready", "failed"))

    recipe = {**service.fresh(), "exposure": .2, "crop": [0, 0, .5, 1], "quarters": 1}

    def test_picture_of_a_recipe(self):
        found = self.start()
        self.assertEqual(found["photo"][0], ["One.jpg", "320", "200", "0", "1", "0"])
        self.assertEqual(found["saved"][0][0], service.pack(service.fresh()))
        self.ask("show", 7, 0, service.pack(self.recipe))
        found = self.until(lambda s: "frame" in s)
        name, serial, sharp = found["frame"][0]
        self.assertEqual((serial, sharp, len(found["bars"])), ("7", "0", 3))
        data = (self.run/"frames"/name).read_bytes()
        self.assertEqual(struct.unpack("<4s3I", data[:16]), (b"PXF1", 320, 200, 0))
        self.assertEqual(len(data), 16+320*200*4)
        for n in range(8, 16):
            self.ask("show", n, 0, service.pack(self.recipe))
        self.until(lambda s: s["frame"][0][1] == "15")
        self.assertLessEqual(len(list((self.run/"frames"/name.split("/")[0]).iterdir())), 3)
        self.assertEqual(self.photo.read_bytes(), self.before)

    def test_copy_develops_current_edits_without_saving(self):
        class Board:
            count = 7
            loop = asyncio.new_event_loop()
            async def copy_picture(self, data, version):
                self.copied = data, version
        board = self.preview.board = Board()
        worker = threading.Thread(target=board.loop.run_forever)
        worker.start()
        self.addCleanup(board.loop.close)
        self.addCleanup(worker.join)
        self.addCleanup(board.loop.call_soon_threadsafe, board.loop.stop)
        generation = int(self.start()["state"][0][2])
        recipe = service.pack(self.recipe)
        self.ask("aside", recipe)
        self.assertEqual(self.ask("copy", generation-1, recipe)["copying"], [["0"]])
        self.ask("copy", generation, recipe)
        found = self.until(lambda s: s["copying"] == [["0"]])
        self.assertEqual(found["trouble"], [[""]])
        data, version = board.copied
        self.assertEqual(version, 7)
        with Image.open(io.BytesIO(data)) as image:
            self.assertEqual((image.format,image.size),("PNG",(100,320)))
            self.assertFalse(image.getexif())
        self.assertEqual(self.photo.read_bytes(), self.before)
        self.assertEqual(service.Keep(self.photo).unsaved(), self.recipe)
        self.assertEqual(list(self.day.iterdir()), [self.photo])

    def test_save_keeps_the_original_and_revert_brings_it_back(self):
        self.start()
        self.ask("aside", service.pack(self.recipe))
        self.assertEqual(service.Keep(self.photo).unsaved(), self.recipe)
        self.ask("save", "place", service.pack(self.recipe))
        found = self.until(lambda s: s["state"][0][4] == "0")
        self.assertEqual((found["note"][0][0], found["photo"][0][5], found["saved"][0][0]), ("Saved “One.jpg”", "1", service.pack(self.recipe)))
        with Image.open(self.photo) as image:
            self.assertEqual(image.size, (100, 320))
        keep = service.Keep(self.photo)
        self.assertEqual(keep.original.read_bytes(), self.before)
        self.assertIsNone(keep.unsaved())
        self.ask("close")
        found = self.start()            # goes on from the original with the settings
        self.assertEqual((found["photo"][0][1:3], found["saved"][0][0]), (["320", "200"], service.pack(self.recipe)))
        self.ask("revert")
        self.until(lambda s: s["state"][0][1] == "ready" and s["photo"][0][5] == "0")
        self.assertEqual(self.photo.read_bytes(), self.before)
        self.assertEqual([p.name for p in self.day.iterdir()], ["One.jpg"])

    def test_new_files_never_replace_one(self):
        self.start()
        (self.day/"One edited.png").write_bytes(b"mine")
        self.ask("aside", service.pack(self.recipe))
        for kind, name in (("png", "One edited 2.png"), ("tiff", "One edited.tif"), ("jpeg", "One edited.jpg")):
            self.ask("save", kind, service.pack(self.recipe))
            found = self.until(lambda s: s["state"][0][4] == "0")
            self.assertEqual(found["note"][0][0], f"Saved “{name}”")
            with Image.open(self.day/name) as image:
                self.assertEqual(image.size, (100, 320))
        self.assertEqual((self.day/"One edited.png").read_bytes(), b"mine")
        self.assertEqual(self.photo.read_bytes(), self.before)
        self.assertEqual(service.Keep(self.photo).unsaved(), self.recipe)       # the photo itself still has open changes
        self.assertFalse([p for p in self.day.iterdir() if p.name.startswith(".")])

    def test_closing_does_not_stop_a_save(self):
        self.start()
        self.ask("save", "place", service.pack(self.recipe))
        self.ask("close")
        self.start()
        self.assertEqual(self.status()["saved"][0][0], service.pack(self.recipe))
        with Image.open(self.photo) as image:
            self.assertEqual(image.size, (100, 320))

    def test_suggestions(self):
        self.start()
        self.ask("auto", 3, service.pack(service.fresh()))
        serial, recipe = self.until(lambda s: "offer" in s)["offer"][0]
        self.assertEqual((serial, service.unpack(recipe)["vibrance"]), ("3", .12))
        self.ask("balance", 4, 500000, 500000, service.pack(service.fresh()))
        self.assertLess(service.unpack(self.until(lambda s: s["offer"][0][0] == "4")["offer"][0][1])["tint"], 0)

    def test_refusals(self):
        (self.day/"Bad.jpg").write_bytes(b"no photo at all")
        (self.day/"Way out.jpg").symlink_to(self.home/"secret.jpg")
        (self.home/"Pictures/Elsewhere").symlink_to("/etc")
        self.ask("browse")
        self.assertNotIn("Elsewhere", (self.run/"folders").read_text())
        self.ask("browse", "up")
        self.assertEqual((self.run/"folders").read_text().splitlines()[0], "at\t")
        found = self.start("Bad.jpg")
        self.assertEqual((found["state"][0][1], found["trouble"][0][0]), ("failed", "This photo can’t be edited"))
        self.assertNotIn("Way out", (self.run/"folders").read_text())
        for request in (("open", 99, 0), ("open", 2, 77), ("show", 1, 0, "x"), ("save", "exe", "x"), ("browse", "../.."), ("nothing",), ("save", "place", service.pack(self.recipe))):
            self.ask(*request)
        self.assertEqual(self.photo.read_bytes(), self.before)

    def test_a_dropped_file(self):
        own = self.home/".local/share/pacific-native/Documents"
        own.mkdir(parents=True)
        (own/"Süß 1.jpg").write_bytes(self.before)
        (own/"Out.jpg").symlink_to(self.photo)
        (own/"Text.txt").write_text("x")
        for name in ("Documents/Out.jpg", "Documents/Text.txt", "Documents/Gone.jpg", "../../../Pictures/2026-12-20/One.jpg", "%2fetc%2fpasswd", str(self.photo), "%ff"):
            self.assertEqual(self.ask("file", name)["state"][0][1], "empty", name)
        self.ask("file", "Documents/S%c3%bc%c3%9f%201.jpg")
        self.assertEqual(self.until(lambda s: s["state"][0][1] in ("ready", "failed"))["photo"][0][0], "Süß 1.jpg")

    def test_a_false_result_replaces_nothing(self):
        result = self.run/"result"
        for prepare in (lambda: result.write_bytes(b"#!/bin/sh"), lambda: (result.unlink(), result.symlink_to("/etc/passwd"))):
            prepare()
            with self.assertRaises((OSError, ValueError)):
                service.replace(result, self.photo, self.recipe)
            with self.assertRaises((OSError, ValueError)):
                service.export(result, self.photo, "jpeg")
        self.assertEqual([p.name for p in self.day.iterdir()], ["One.jpg"])
        self.assertEqual(self.photo.read_bytes(), self.before)

    def test_thumbnails(self):
        self.ask("browse")
        listing = self.ask("browse", 0)["state"][0][3]
        self.ask("thumbs", listing, "0")
        picture = self.run/"thumbs"/f"{listing}-0-420.jpg"
        end = time.monotonic()+15
        while not picture.exists() and time.monotonic() < end:
            time.sleep(.01)
        with Image.open(picture) as image:
            self.assertEqual(image.size, (320, 200))


class Box(unittest.TestCase):
    def test_the_sealed_programs_find_each_other(self):
        """In the box the files have plain names. The card's helper starts the engine there, so both sides must mean the same one."""
        import re
        here = Path(service.__file__).parent
        inside = set(re.findall(r'"/engine/([a-z_]+\.py)"', (here/"photo_service.nmedia").read_text()))
        self.assertEqual(inside, {"photo_engine.py", "photo_gpu.py", "camera_files.py"})
        started = re.findall(r'HERE/"([a-z_.]+)"\),"--card"', (here/"photo_gpu.nmedia").read_text())
        self.assertEqual(started, ["photo_engine.py"])


if __name__ == "__main__":
    unittest.main()
