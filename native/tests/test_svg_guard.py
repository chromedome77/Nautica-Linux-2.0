import sys,unittest,tempfile
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
import naut
from host.files import svg_guard as guard
from host.ai import ai_files

class StaticSVG(unittest.TestCase):
    def test_static_and_preview(self):
        data=(ROOT/"icons/github.svg").read_bytes()
        self.assertIn(b"url(#g)",guard.static(data))
        with tempfile.TemporaryDirectory() as d:
            folder=Path(d)
            src=folder/"renamed.png"
            src.write_bytes(data)
            path=guard.preview(src,folder,"image/png")
            self.assertTrue(path.read_bytes().startswith(guard.PNG))
            self.assertEqual(src.read_bytes(),data)

    def test_blocked(self):
        for bad in ('<script/>','<image href="photo"/>','<path onload="x"/>','<style/>','<foreignObject/>',
                    '<use href="#other"/>','<path fill="url(other)"/>','<animate/>','<path style="color:red"/>',
                    '<g>'*25+'</g>'*25,'<g/>'*3001,'<rect fill="ur&#108;(other)"/>'):
            with self.assertRaises(ValueError):guard.static(("<svg>"+bad+"</svg>").encode())
        for bad in (b'<?xml-stylesheet href="other"?><svg/>',b"<!DOCTYPE svg><svg/>",b"x"*524289,b"\x1f\x8b"):
            with self.assertRaises(ai_files.Problem):ai_files.decode("svg",bad)
