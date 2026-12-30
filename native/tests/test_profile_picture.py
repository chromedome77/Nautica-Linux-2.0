"""Exercise the actual isolated worker and the same file permissions as Finder, with a disposable home."""
from pathlib import Path
import io
import os
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import naut
from start import shared_folders
from host.media import profile_picture as profile
from PIL import Image, PngImagePlugin


def sample(kind="PNG", **kwargs):
    file = io.BytesIO()
    image = Image.new("RGB", (384, 128), "red")
    image.paste((7, 88, 169), (128, 0, 256, 128))
    image.save(file, kind, **kwargs)
    return file.getvalue()


class ProfilePicture(unittest.TestCase):
    def setUp(self):
        root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.home, self.run = root/"home", root/"run"
        self.local = self.home/".local/share/pacific-native/Pictures"
        self.local.mkdir(parents=True)
        (self.home/"Pictures").mkdir()
        self.run.mkdir()
        self.controller = shared_folders(self.home, there=True)
        self.controller.open(self.run)
        self.addCleanup(self.controller.finish)
        self.preview = self.run/"portrait"

    def ask(self, words):
        return self.controller.handle(words.encode(), lambda: False)

    def get(self, path, volume="own", number=7):
        reply = self.ask(f"portrait\t{number}\t{volume}\t{path}")
        return f"portrait\t{number}\t\n" in reply

    def test_background(self):
        source=self.local/"Wall.png"
        meta=PngImagePlugin.PngInfo()
        meta.add_text("Description","private note")
        original=sample(pnginfo=meta)
        source.write_bytes(original)
        for volume,ok in (("shared",False),("own",True)):
            self.ask(f"background\t56\t{volume}\tPictures/Wall.png")
            self.assertEqual(self.preview.exists(),ok)
        raw=self.preview.read_bytes()
        self.assertEqual(len(raw),(240*135+1920*1080)*4)
        self.assertNotIn(b"private note",raw)
        self.assertEqual(source.read_bytes(),original)
        for at,w,h in ((0,240,135),(240*135*4,1920,1080)):
            tile=Image.frombytes("RGBA",(w,h),raw[at:at+w*h*4])
            self.assertEqual(tile.getpixel((w//2,h//2)),(7,88,169,255))
        self.ask("discard\t56")
        self.assertFalse(self.preview.exists())
        source.write_bytes(b"not a picture")
        self.ask("background\t57\town\tPictures/Wall.png")
        self.assertFalse(self.preview.exists())

    def test_crop_metadata_repeat_and_shared_access(self):
        meta = PngImagePlugin.PngInfo()
        meta.add_text("Description", "private note")
        data = sample(pnginfo=meta)
        path = self.local/"Blue.PNG"
        path.write_bytes(data)
        self.assertTrue(self.get("Pictures/Blue.PNG"))
        self.assertEqual(self.preview.read_bytes(), bytes((7, 88, 169, 255))*128**2)
        self.assertEqual(path.read_bytes(), data)
        self.ask("discard\t6")
        self.assertTrue(self.preview.exists())
        self.ask("discard\t7")
        self.assertFalse(self.preview.exists())
        folder = self.home/"Pictures"
        (folder/"Blue.jpeg").write_bytes(sample("JPEG", quality=97, comment=b"private note"))
        self.assertFalse(self.get("Pictures/Blue.jpeg", "shared"))
        self.ask("mode\tread")
        self.assertTrue(self.get("Pictures/Blue.jpeg", "shared", 8))
        pixels = self.preview.read_bytes()
        self.assertEqual(len(pixels), 65536)
        self.assertNotIn(b"private note", pixels)
        self.assertEqual(pixels[3::4], b"\xff"*128**2)
        self.ask("mode\toff")
        self.assertFalse(self.preview.exists())
        self.assertFalse(self.get("Pictures/Blue.jpeg", "shared", 9))
        self.assertFalse(self.preview.exists())

    def test_reject_disguised_animated_broken_and_trailing_files(self):
        png, jpg = sample(), sample("JPEG")
        animated = sample(save_all=True, append_images=[Image.new("RGB",(384,128),"blue")])
        for name, data in (("a.png", b"plain text"), ("a.png", b"<svg/>"), ("a.png", jpg), ("a.jpg", png),
                           ("a.gif", png), ("a.png", animated), ("a.png", png[:-2]), ("a.jpg", jpg[:-2]),
                           ("a.png", png+b"trailer"+png[-12:]), ("a.jpg", jpg+b"trailer\xff\xd9"),
                           ("a.jpg", jpg+b"ending"), ("a.png", png+b"ending")):
            with self.subTest(name=name, size=len(data)):
                (self.local/name).write_bytes(data)
                self.assertFalse(self.get("Pictures/"+name))
                self.assertFalse(self.preview.exists())

    def test_path_mode_and_size_guards(self):
        path = self.local/"real.png"
        path.write_bytes(sample())
        path.chmod(0o700)
        self.assertFalse(self.get("Pictures/real.png"))
        path.chmod(0o600)
        (self.local/"link.png").symlink_to(path)
        (self.local/"alias").symlink_to(self.local)
        os.mkfifo(self.local/"pipe.png")
        with (self.local/"too-big.png").open("wb") as file:
            file.truncate(profile.LIMIT+1)
        with patch.object(profile.subprocess, "run") as run:
            for name in ["Pictures/link.png", "Pictures/alias/real.png", "Pictures/../Pictures/real.png",
                         "Pictures/pipe.png", "Pictures/too-big.png", str(path)]:
                self.assertFalse(self.get(name), name)
            os.link(path, self.local/"extra.png")
            self.assertFalse(self.get("Pictures/real.png"))
            run.assert_not_called()
        self.assertFalse(self.preview.exists())

    def test_shape_limit_and_transparency(self):
        for size in ((8200,1), (6000,4001)):
            buffer = io.BytesIO()
            Image.new("1", size).save(buffer, "PNG")
            (self.local/"limit.png").write_bytes(buffer.getvalue())
            self.assertFalse(self.get("Pictures/limit.png"))
        for color in ("red","blue"):
            file = io.BytesIO()
            image = Image.new("RGBA", (40,40), color)
            image.putalpha(0)
            image.save(file, "PNG")
            pixels = profile.decode(file.getvalue(),"PNG")
            self.assertEqual(pixels,bytes((94,132,182,255))*128**2)

    def test_worker_failure_has_no_fallback_or_stale_output(self):
        path = self.local/"pic.jpg"
        path.write_bytes(sample("JPEG"))
        self.assertTrue(self.get("Pictures/pic.jpg"))
        with patch.object(profile.subprocess,"run",side_effect=OSError):
            self.assertFalse(self.get("Pictures/pic.jpg",number=9))
        self.assertFalse(self.preview.exists())
        with patch.object(profile.subprocess,"run",side_effect=lambda *a, **kw:kw["stdout"].write(b"x"*(profile.SIZE+1))):
            self.assertFalse(self.get("Pictures/pic.jpg",number=10))
        self.assertFalse(self.preview.exists())
