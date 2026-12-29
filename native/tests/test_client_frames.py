import os,sys,tempfile,unittest
from pathlib import Path
from xml.etree import ElementTree as ET

sys.path.insert(0,str(Path(__file__).resolve().parents[2]/"tools"))
from client_frames import configure

class ClientFrames(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root=Path(tmp.name)
        self.css=[]
        for version in (3,4):
            (self.root/f"gtk-{version}.css").touch()
            path=self.root/f"gtk-{version}.0"/"gtk.css"
            path.parent.mkdir()
            path.write_bytes(b'/* existing */\nbutton {opacity: 0.8;}')
            self.css.append(path)

    def test_preserves_personal_rules_and_uninstalls(self):
        original=self.css[0].read_bytes()
        configure(self.root,True,self.root)
        for p in self.css:
            self.assertTrue(p.read_bytes().endswith(original))
            self.assertEqual(p.read_bytes().count(b"@import"),1)
        stamps=[p.stat().st_mtime_ns for p in self.css]
        configure(self.root,True,self.root)
        self.assertEqual(stamps,[p.stat().st_mtime_ns for p in self.css])
        configure(self.root,False,self.root)
        self.assertEqual([p.read_bytes() for p in self.css],[original]*2)

    def test_does_not_replace_links(self):
        original=self.css[0].read_bytes()
        self.css[1].unlink()
        self.css[1].symlink_to(self.css[0])
        with self.assertRaises(PermissionError):
            configure(self.root,True,self.root)
        self.assertEqual(self.css[0].read_bytes(),original)
        self.assertTrue(self.css[1].is_symlink())

    @unittest.skipUnless(os.getenv("PACIFIC_FRAME_THEMES"),"generated frame assets")
    def test_generated_controls(self):
        themes=Path(os.environ["PACIFIC_FRAME_THEMES"])
        art=themes.parent/"graphite"
        for v,hit in [(3,22),(4,25)]:
            css=(art/f"gtk-{v}.css").read_text()
            self.assertIn("window.maximized",css)
            marks=set()
            for role in ("close","minimize","zoom","restore"):
                svg=art/f"{role}-{v}.svg"
                self.assertIn(svg.name,css)
                shape=ET.parse(svg).getroot()
                self.assertEqual(shape.get("viewBox"),f"0 0 {hit} {hit}")
                marks.add(shape[-1].get("d"))
            self.assertEqual(len(marks),4)
        for shade in ("Light","Dark"):
            folder=themes/("PacificNativeGraphiteMonochrome"+shade)/"labwc"
            for role in ("close","iconify","max","max_toggled"):
                hover=ET.parse(folder/(role+"_hover-active.svg")).getroot()
                self.assertEqual(hover[0].get("fill"),"rgb(100%, 100%, 100%)")
