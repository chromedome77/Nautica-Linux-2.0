"""Exercise the actual offline renderer against generated documents in a temporary volume."""
from pathlib import Path
from unittest import TestCase
import io,json,sys,tempfile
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

    def test_long_html_windows(self):
        html=('<!doctype html><style>body{margin:0;height:40000px;background:#106090}'
              'footer{position:absolute;top:39600px;height:400px;width:100%;background:#da7308}</style>'
              '<header>First</header><footer>End 历史</footer><script>document.body.remove()</script>')
        for mode,y in (("map",0),("preview",9000),("map",39600),("preview",0)):
            (self.root/".web-source").write_text(html)
            result=self.run_command(f"web\t600\t400\t{mode}\t{y}")
            self.assertEqual(result[:2],["web","40000"])
            top=int(result[2])
            image=cairo.ImageSurface.create_from_png(str(self.folder/"page.png"))
            self.assertLessEqual(top,y)
            self.assertTrue(y+400-top<=image.get_height()<=8192)
            at=(y+250-top)*image.get_stride()+4
            color="0873da" if y==39600 else "906010"
            self.assertEqual(bytes(image.get_data()[at:at+3]),bytes.fromhex(color))
            if mode=="map":
                run,=self.view()
                self.assertEqual(run["text"],"First" if not y else "End 历史")
                self.assertTrue(y-top<=run["boxes"][3]<y-top+50)
        for bad in ("map\t-1","map\t999999999","map\t0\t1","unknown"):
            self.assertEqual(self.run_command("web\t600\t400\t"+bad),["error"])

    def test_web_text_in_source_order(self):
        html=('<style>body{margin:0;font:20px sans-serif}</style><script>document.body.remove()</script>'
              '<p title="Proof">Proof <b>café &amp; 🌊</b></p><p hidden>Proof</p><p>Proof</p>')
        (self.root/".web-source").write_text(html)
        self.assertEqual(self.run_command("web\t600\t400\tmap")[0],"web")
        runs=self.view()
        self.assertEqual([r["text"] for r in runs],["Proof ","café & 🌊","Proof"])
        self.assertEqual(runs[1]["marks"],1)
        self.assertEqual(runs[1]["points"],20)
        for run in runs:
            data=run["boxes"]
            self.assertEqual(len(data),len(run["text"])*6)
            for i in range(0,len(data),6):
                lo,hi,x,y,w,h=data[i:i+6]
                c=run["text"][i//6]
                self.assertEqual(html[lo:hi],"&amp;" if c=="&" else c)
                self.assertTrue(0<=x<600 and 0<=y<400 and w>0 and h>0)
        self.assertEqual(runs[-1]["boxes"][0],html.rindex("Proof"))
        self.controller.close()
        self.assertFalse(any(self.folder.iterdir()))

    def view(self):
        return json.loads((self.folder/"view.json").read_text())

    def text_pdf(self):
        doc=cairo.PDFSurface(str(self.docs/"Proof.pdf"),360,480)
        ctx=cairo.Context(doc)
        ctx.select_font_face("DejaVu Sans")
        ctx.set_font_size(22)
        for text in ("Lighthouse lane","Clear sky","Lighthouse shore"):
            ctx.move_to(40,100);ctx.show_text(text);ctx.show_page()
        doc.finish()
        self.assertEqual(self.run_command("pdf\tDocuments/Proof.pdf")[0],"pdf")

    def test_spreads_search_and_bookmarks(self):
        self.text_pdf()
        self.run_command("spread")
        self.assertEqual(len(self.view()["sizes"]),2)
        self.assertEqual(self.run_command("next")[2],"2")
        self.assertEqual(len(self.view()["sizes"]),1)
        self.run_command("bookmark")
        self.assertEqual(self.view()["marks"],[2])
        self.assertEqual(self.run_command("find\tlighthouse")[2],"0")
        self.assertEqual(self.view()["total"],2)
        i,x,y,w,h=self.view()["focus"]
        self.assertTrue(.08<x<.15 and .14<y<.22 and w>.18 and h>.01)
        self.assertEqual(self.run_command("forward")[2],"2")
        self.assertEqual(self.run_command("back")[2],"0")
        self.run_command("goto\t2");self.run_command("earlier")
        self.assertEqual(self.view()["marks"],[1])
        self.run_command("export")
        doc=Poppler.Document.new_from_bytes(GLib.Bytes.new((self.folder/"copy.pdf").read_bytes()),None)
        self.assertIsNotNone(Poppler.IndexIter.new(doc))
        self.run_command("pdf\tDocuments/Proof.pdf")
        self.assertEqual(self.view()["marks"],[2])
        self.run_command("goto\t2");self.run_command("bookmark")
        self.assertFalse(self.view()["marks"])
        self.assertEqual(self.run_command("goto\t-1"),["error"])
        self.assertEqual(self.run_command("find\t  "),["error"])

    def test_markup_and_print(self):
        self.text_pdf()
        self.assertEqual(self.run_command("mark\t0\tbox\tnan\t0\t1\t1"),["error"])
        self.assertEqual(self.run_command("print\t2\t1"),["error"])
        self.assertEqual(self.run_command("mark\t0\thighlight\t.1\t.1\t.4\t.2")[-1],"1")
        self.run_command("right")
        self.run_command("mark\t0\tnote\t.3\t.3\t0\t0\tSea level")
        self.run_command("mark\t0\tbox\t.2\t.2\t.6\t.4")
        self.run_command("undo")
        self.assertEqual(self.run_command("print\t0\t0")[-1],"1")
        data=(self.folder/"copy.pdf").read_bytes()
        doc=Poppler.Document.new_from_bytes(GLib.Bytes.new(data),None)
        self.assertEqual(doc.get_n_pages(),1)
        page=doc.get_page(0)
        self.assertEqual(page.get_size(),(480,360))
        self.assertIn("Sea level",page.get_text())
        image=cairo.ImageSurface(cairo.FORMAT_RGB24,480,360)
        page.render(cairo.Context(image))
        pixel=bytes(image.get_data()[(75*480+390)*4:][:3])
        self.assertLess(pixel[0],pixel[2])
        self.assertEqual(self.run_command("undo")[-1],"1")
        self.run_command("undo")
        self.assertEqual(self.run_command("undo")[-1],"0")

    def test_image_only_ocr(self):
        raster=cairo.ImageSurface(cairo.FORMAT_RGB24,1000,600)
        ink=cairo.Context(raster)
        ink.set_source_rgb(1,1,1);ink.paint()
        ink.set_source_rgb(0,0,0);ink.select_font_face("DejaVu Sans");ink.set_font_size(62)
        ink.move_to(120,230);ink.show_text("Pacific Lighthouse")
        doc=cairo.PDFSurface(str(self.docs/"Scan.pdf"),1000,600)
        ctx=cairo.Context(doc);ctx.set_source_surface(raster);ctx.paint();doc.finish()
        self.run_command("pdf\tDocuments/Scan.pdf")
        self.run_command("find\tlighthouse")
        self.assertEqual(self.view()["total"],0)
        reply=self.run_command("ocr\t0")
        if reply==["missing-ocr"]:
            self.assertFalse(Path("/usr/bin/tesseract").exists() and Path("/usr/share/tessdata/eng.traineddata").exists())
            self.assertFalse((Path.home()/".local/share/pacific-native-ocr/usr/bin/tesseract").exists())
            return
        self.assertEqual(reply[0],"ocr")
        self.assertIn("Lighthouse",self.view()["text"])
        self.run_command("right")
        self.run_command("find\tpacific lighthouse")
        self.assertEqual(self.view()["total"],1)
        i,x,y,w,h=self.view()["focus"]
        self.assertTrue(.58<x<.75 and .1<y<.14 and h>.4)
