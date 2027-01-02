"""Nautica's own mouse pointers."""
import importlib.util
from pathlib import Path
import struct
import tempfile
from unittest import TestCase, main

spec = importlib.util.spec_from_file_location("pointers",Path(__file__).resolve().parents[1]/"generators/pointers.py")
pointers = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pointers)


def images(path):
    """(size, width, height, x, y, pixels) of each picture in a pointer file."""
    data = path.read_bytes()
    magic, _, _, count = struct.unpack_from("<4sIII",data)
    assert magic == b"Xcur"
    for n in range(count):
        _, size, at = struct.unpack_from("<III",data,16+12*n)
        _, _, _, _, wide, high, x, y, _ = struct.unpack_from("<9I",data,at)
        yield size, wide, high, x, y, data[at+36:at+36+4*wide*high]


class Pointers(TestCase):
    @classmethod
    def setUpClass(cls):
        folder = tempfile.TemporaryDirectory()
        cls.addClassCleanup(folder.cleanup)
        cls.root = Path(folder.name)
        pointers.build(cls.root)

    def largest(self, style, name):
        return next(one for one in images(self.root/f"Nautica-{style}/cursors"/name) if one[0] == 96)

    def test_every_style_has_every_name(self):
        for style in pointers.STYLES:
            files = self.root/f"Nautica-{style}/cursors"
            for name in ("default pointer text vertical-text move grab grabbing openhand closedhand wait progress help crosshair copy alias not-allowed no-drop context-menu "
                         "zoom-in zoom-out all-scroll ew-resize ns-resize nwse-resize nesw-resize col-resize row-resize left_ptr xterm hand1 hand2 watch dnd-move").split():
                found = list(images(files/name))
                self.assertEqual({one[0] for one in found},set(pointers.SIZES),(style,name))
                for size, wide, high, x, y, pixels in found:
                    self.assertTrue(len(pixels) == 4*wide*high and x < wide and y < high and any(pixels),(style,name,size))
            self.assertTrue((self.root/f"pointer-{style}.png").is_file())

    def test_the_hands_are_white_gloves(self):
        """The middle of the palm is white and closed in, with the outline of the measured size around it."""
        for style in pointers.STYLES:
            for name, box in (("grab",(31,25,98,103)),("grabbing",(35,36,93,93)),("pointer",(30,24,97,103))):
                _, wide, high, _, _, pixels = self.largest(style,name)
                inside = 4*(80*wide+52)          # beside the seams
                self.assertEqual(pixels[inside:inside+4],b"\xff"*4,(style,name))
                there = [(x,y) for y in range(high) for x in range(wide) if pixels[4*(y*wide+x)+3] > 20]
                found = (min(x for x,_ in there),min(y for _,y in there),max(x for x,_ in there)+1,max(y for _,y in there)+1)
                self.assertTrue(all(abs(a-b) <= 2 for a,b in zip(found,box)),(name,found))

    def test_the_hand_points_with_its_finger(self):
        _, wide, _, x, y, pixels = self.largest("Classic","pointer")
        self.assertGreater(pixels[4*(y*wide+x)+3],200)
        self.assertFalse(any(pixels[4*(row*wide+x)+3] for row in range(y-5)))

    def test_styles_differ(self):
        self.assertEqual(len({self.largest(style,"default")[-1] for style in pointers.STYLES}),len(pointers.STYLES))


if __name__ == "__main__":
    main()
