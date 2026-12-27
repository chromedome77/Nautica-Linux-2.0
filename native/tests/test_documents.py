"""Exercise the actual offline renderer against generated documents in a temporary volume."""
from pathlib import Path
from unittest import TestCase
import io,sys,tempfile
import cairo,gi
gi.require_version("Poppler","0.18")
from gi.repository import Poppler,GLib
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.files import document_service, variants_service


class Documents(TestCase):
    def setUp(self):
        temp=tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        home=Path(temp.name)
        self.files=variants_service.Controller(home,True)
        self.root=self.files.own.root
        self.docs=self.root/"Documents"
        self.docs.mkdir(parents=True)
        self.shared=home/"Documents"
        self.shared.mkdir()
        self.controller=document_service.Controller(self.files)
        self.folder=home/"output"
        self.folder.mkdir()
        self.controller.open(self.folder)
        out=io.BytesIO()
        page=cairo.PDFSurface(out,320,500)
        page.show_page()
        page.set_size(250,200)
        page.show_page()
        page.finish()
        self.pdf=out.getvalue()
        (self.docs/"Pages.pdf").write_bytes(self.pdf)

    def run_command(self,op):
        return self.controller.handle(("1\t"+op).encode(),lambda:False).strip().split("\t")[1:]

    def test_pages(self):
        self.assertEqual(self.run_command("pdf\tDocuments/Pages.pdf"),["pdf","2","0","0","0"])
        self.assertEqual(self.run_command("prev"),["error"])
        self.assertEqual(self.run_command("right")[1:],["2","0","1","1"])
        self.assertEqual(self.run_command("later")[1:3],["2","1"])
        self.assertEqual(self.run_command("remove")[1:3],["1","0"])
        self.assertEqual(self.run_command("remove"),["error"])
        self.assertEqual(self.run_command("undo")[1:3],["2","1"])
        self.assertEqual(self.run_command("export")[-1],"0")
        data=(self.folder/"copy.pdf").read_bytes()
        doc=Poppler.Document.new_from_bytes(GLib.Bytes.new(data),None)
        self.assertEqual([doc.get_page(i).get_size() for i in range(doc.get_n_pages())],[(250,200),(500,320)])
        self.assertEqual((self.docs/"Pages.pdf").read_bytes(),self.pdf)
        self.controller.close()
        self.assertFalse(any(self.folder.iterdir()))

    def test_boundaries(self):
        (self.shared/"Other.pdf").write_bytes(self.pdf)
        (self.docs/"Alias.pdf").symlink_to(self.shared/"Other.pdf")
        (self.docs/"Broken.pdf").write_bytes(b"bad")
        for item in ["Alias.pdf","Broken.pdf","../../Other.pdf","Pages.txt"]:
            self.assertEqual(self.run_command("pdf\tDocuments/"+item),["error"])
        self.assertEqual(self.run_command("shared\tDocuments/Other.pdf"),["error"])
        self.files.mode="read"
        self.assertEqual(self.run_command("shared\tDocuments/Other.pdf")[0],"shared")
        self.files.mode="off"
        self.assertEqual(self.run_command("right"),["error"])

    def test_web_css_and_script(self):
        page=self.root/".web-source"
        page.write_text("""<!DOCTYPE html><style>
        body { margin:0; height:1300px; background:#0055bb }
        div { width:100px; height:100px; background:#ff0000 }
        </style><div></div><script>document.body.innerHTML=""</script>""")
        self.assertEqual(self.run_command("web\t600\t400")[0],"web")
        self.assertFalse(page.exists())
        image=cairo.ImageSurface.create_from_png(str(self.folder/"page.png"))
        self.assertEqual((image.get_width(),image.get_height()),(600,1300))
        data=image.get_data()
        self.assertEqual(bytes(data[396:399]),bytes.fromhex("0000ff"))
        self.assertEqual(bytes(data[400:403]),bytes.fromhex("bb5500"))
