"""Run with the Desktop pilot source, extracted Native installation and an evidence folder."""
from pathlib import Path
import hashlib,json,sys,time
from PIL import Image,ImageChops
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3])
out.mkdir(exist_ok=True,parents=True)
options=dict(titleBarTheme="Graphite",windowControls="Monochrome",reduceMotion=1,logoStill=1,dock_hide=1,aiNoWeekly=1)
options["frame.Graphite.buttonSize"]=13
for paper in ("#24537A",hashlib.sha256(b"Pacific.png").hexdigest()):
    with NativeSandbox(Path(sys.argv[2]),1280,800,dark=False,settings=dict(options,paper=paper)) as desk:
        def sample(mode):
            desk("wait",seconds=3,quiet=.5)
            assert json.loads((desk.run/"pacific-pilot/navigation").read_text())["pane"]=="appearance"
            path=out/(("solid" if paper.startswith("#") else "photo")+"-"+mode+".png")
            desk("look",path=str(path),cursor=False)
            with Image.open(path) as image:
                assert (image.getpixel((745,131))[0]<128)==(mode=="dark")
                return image.convert("RGB").crop((725,265,995,355))
        time.sleep(.7)
        desk("key",keys="super+space")
        desk("type",text=":s appearance")
        desk("key",keys="Return")
        time.sleep(.7)
        first=sample("light")
        if paper.startswith("#"):
            assert all(v-1<=lo<=hi<=v+1 for (lo,hi),v in zip(first.getextrema(),(36,83,122))),first.getextrema()
        else:
            assert first.getcolors(100) is None
        desk("click",x=942,y=419)
        time.sleep(.8)
        delta=ImageChops.difference(first,sample("dark")).getextrema()
        assert all(hi<=1 for lo,hi in delta),delta
print("Quick Look retained the selected picture and the solid wallpaper across light and dark appearance.")
