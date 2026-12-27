"""Run with Desktop and Native/native paths and a private evidence folder."""
from pathlib import Path
import cairo,sys,time,shutil,gi
from PIL import Image
gi.require_version("Poppler","0.18")
from gi.repository import Poppler
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]).resolve();out.mkdir(exist_ok=True)
def sample(path):
    doc=cairo.PDFSurface(str(path),520,690)
    for i,title in enumerate(("Northern light","The shoreline","Pacific Lighthouse")):
        raster=cairo.ImageSurface(cairo.FORMAT_RGB24,1040,1380)
        c=cairo.Context(raster if i==2 else doc)
        if i==2:c.scale(2,2)
        c.set_source_rgb(1,1,1);c.paint()
        def words(x,y,size,label):
            c.set_font_size(size);c.move_to(x,y);c.show_text(label)
        c.select_font_face("DejaVu Sans")
        c.set_source_rgb(.1,.43,.50)
        words(44,56,12,"FIELD NOTES    /    COASTAL SURVEY")
        words(449,56,12,"0"+str(i+1))
        c.select_font_face("DejaVu Serif")
        c.set_source_rgb(.08,.15,.22)
        words(43,124,38,title)
        c.select_font_face("DejaVu Sans")
        words(44,161,15,"A summer on the Pacific coast")
        c.set_source_rgb(.78,.89,.92);c.rectangle(44,204,432,229);c.fill()
        for j in range(3):
            c.set_source_rgb(.19-.04*j,.54-.13*j,.66-.12*j)
            c.move_to(44,269+48*j);c.curve_to(210,240+100*j,330,370-35*j,476,288+42*j)
            c.line_to(476,433);c.line_to(44,433);c.fill()
        c.set_source_rgb(.1,.18,.22)
        words(44,485,16,"Observations from the headland")
        words(44,525,13,"The sun rose behind the hills shortly after six. By midday")
        words(44,547,13,"the wind had turned, and the light was clear across the bay.")
        if i==2:
            c=cairo.Context(doc);c.scale(.5,.5);c.set_source_surface(raster);c.paint()
        c.show_page()
    doc.finish()

def check(desk,dark):
    docs=desk.home/".local/share/pacific-native/Documents";docs.mkdir(exist_ok=True)
    kit=Path.home()/".local/share/pacific-native-ocr"
    if kit.exists():(desk.home/".local/share/pacific-native-ocr").symlink_to(kit)
    source=docs/"Coast.pdf";sample(source);original=source.read_bytes()
    def key(keys):desk("key",keys=keys)
    def enter(s):desk("type",text=s)
    def click(x,y):desk("click",x=x,y=y)
    def color(name,box):
        with Image.open(out/(name+".png")) as im:
            return sum(r>195 and g>110 and b<175 for r,g,b in im.convert("RGB").crop(box).get_flattened_data())
    def shot(name,delay=.65):
        desk("move",x=33,y=200)
        time.sleep(delay)
        desk("look",path=str(out/(name+".png")),cursor=False)
        print(name,flush=True)
    key("super+shift+o");key("super+r");time.sleep(.45)
    key("super+space");enter("Coast");key("Return");shot("single" if dark else "light",1.6)
    if not dark:
        key("super+f");enter("Pacific");key("Return");shot("small-find")
        key("Escape");key("super+p");shot("small-print")
        return
    click(201,84);shot("spread")
    click(851,84);shot("bookmark")
    click(932,84);enter("Pacific");key("Return");shot("find",1.1)
    key("Return");shot("match")
    assert color("find",(200,270,284,302))>220 and color("match",(735,270,815,302))>220
    key("Escape");click(1000,84);shot("tools")
    desk("drag",x=115,y=226,to_x=340,to_y=257,seconds=.35)
    shot("highlight")
    assert color("highlight",(120,230,330,252))>1300
    click(196,119);enter("Check tide");click(312,445);shot("note")
    key("Escape");click(316,84);shot("rotate")
    key("super+p");shot("print");enter("1-2");key("Return");shot("printed",1)
    key("super+s");shot("saved",1)
    key("Right");shot("last")
    click(966,84);click(121,119);shot("ocr",2.4)
    key("super+f");enter("Lighthouse");key("Return");shot("recognized",1)
    if kit.exists() or Path("/usr/share/tessdata/eng.traineddata").exists():
        assert color("recognized",(480,220,690,280))>1200
    key("Escape");click(885,84);click(175,119);shot("bookmark-jump")
    key("Escape");key("Escape");shot("closed")
    assert source.read_bytes()==original
    for label,count in (("Printed",2),("Edited",3)):
        path=docs/("Coast "+label+".pdf")
        shutil.copy(path,out/path.name)
        pdf=Poppler.Document.new_from_file(path.as_uri(),None)
        assert pdf.get_n_pages()==count
        assert pdf.get_page(0).get_size()==(690,520)
        assert "Check tide" in pdf.get_page(0).get_text()
        assert Poppler.IndexIter.new(pdf) is not None
    print("PDF exports and original verified.")

for dark,w,h in [(True,1120,800),(False,820,640)]:
    with NativeSandbox(Path(sys.argv[2]).resolve(),width=w,height=h,dark=dark,settings={"loginApps":"finder","reduceMotion":1,"dock_hide":1}) as desk:
        try:check(desk,dark)
        finally:
            logs=desk.logs();print(logs[-450:])
            assert "Pacific-Native is running." in logs and "Traceback" not in logs
