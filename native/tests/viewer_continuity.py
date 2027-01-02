"""python3 -IB native/tests/viewer_continuity.py Desktop Native/native"""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from PIL import Image
import io,json,subprocess,sys,tempfile,time

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

blue=(33,85,175)
green=(37,166,124)
orange=(215,83,38)

def matches(pixel,color):
    return sum(abs(a-b) for a,b in zip(pixel,color))<14

def check(desk):
    def key(keys):desk("key",keys=keys)
    def click(x,y,count=1):desk("click",x=x,y=y,count=count)
    def layer(name):
        until=time.monotonic()+3
        while True:
            state=json.loads((desk.run/"pacific-pilot/navigation").read_text())
            if state["overlay"]==name:return
            assert time.monotonic()<until,(name,state)
            time.sleep(.05)

    def blank():
        layer("none")
        assert json.loads((desk.run/"pacific-pilot/navigation").read_text())["app"]=="preview"
        data=subprocess.check_output(["grim","-g","420,285 360x230","-t","ppm","-"],env=desk.env,timeout=3)
        assert all(high-low<=2 for low,high in Image.open(io.BytesIO(data)).getextrema())

    def sample(x=600,y=400):
        data=subprocess.check_output(["grim","-g",f"{x-4},{y-4} 8x8","-t","ppm","-"],env=desk.env,timeout=3)
        return Image.open(io.BytesIO(data)).getpixel((4,4))

    def expect(color):
        until=time.monotonic()+8
        while not matches(pixel:=sample(),color):
            assert time.monotonic()<until,(color,pixel)
            time.sleep(.05)

    def transition(name,action,start,finish,chooser=False):
        # Pilot waits for settling after each key, so capture the compositor concurrently.
        pixels=[]
        until=time.monotonic()+8
        with ThreadPoolExecutor(1) as pool:
            run=pool.submit(action)
            while time.monotonic()<until:
                pixel=sample()
                if chooser and not pixels and not matches(pixel,start) and not matches(pixel,finish):continue
                pixels.append(pixel)
                if matches(pixel,finish):break
            run.result()
        assert pixels and matches(pixels[-1],finish),(name,pixels[-5:])
        assert all(matches(p,start) or matches(p,finish) for p in pixels),(name,pixels[:30])
        print(name,len(pixels),"samples, no intervening background",flush=True)

    docs=desk.home/".local/share/pacific-native/Documents"
    docs.mkdir(exist_ok=True)
    for name,color in [("Alpine.jpg",blue),("Cove.png",green),("Zenith.png",orange)]:
        path=docs/name
        Image.new("RGB",(5400,3800) if color==orange else (740,510),color).save(path)
        (desk.home/"Pictures"/name).write_bytes(path.read_bytes())
    (docs/"Zulu.png").write_bytes(b"not an image")
    click(38,300);layer("launcher")
    desk("type",text="Preview");click(200,183);blank()
    key("super+o");layer("previewOpen")
    key("Escape");blank()
    key("super+w")
    key("super+shift+o");key("super+r")
    time.sleep(.6)
    click(481,233);key("space");layer("quick");expect(green)
    transition("Quick Look",lambda:key("Right"),green,orange)
    click(835,87);layer("info")
    assert matches(sample(340),orange) and not matches(sample(),orange)
    key("Left");layer("info")
    click(510,272);layer("tags")
    key("Escape");layer("info")
    key("super+w");layer("quick");expect(orange)
    key("super+i");layer("info")
    key("ctrl+super+space")
    time.sleep(.4)
    key("Escape");layer("info")
    click(450,168);layer("quick");expect(orange)
    click(865,87);layer("titleActions")
    key("Escape");layer("quick");expect(orange)
    key("super+i");layer("info")
    click(340,400);layer("quick");expect(orange)
    key("Right");time.sleep(.4);layer("quick")
    assert not matches(sample(340),orange)
    key("Left");expect(orange)
    key("Escape");layer("none")
    key("super+i");layer("info")
    key("Escape");layer("none")
    key("space");layer("quick");expect(orange)
    key("Left");expect(green)
    desk("key",keys="Right",times=2)
    key("Left");expect(orange)
    key("Escape");layer("none")
    print("Info, Tags, Share, keyboard, outside click, failed decode and reopening passed.",flush=True)
    key("super+4");expect(orange)
    transition("Finder Gallery",lambda:click(485,565),orange,green)
    key("super+1")

    desk.app("preview");blank()
    key("super+o");layer("previewOpen");time.sleep(.5)
    click(413,229,2);layer("none");expect(blue)
    key("super+o");layer("previewOpen");time.sleep(.5)
    transition("Preview",lambda:click(654,198,2),blue,orange,chooser=True)
    layer("none");expect(orange)
    key("super+w")
    desk.app("preview");blank()
    key("super+w")
    desk.app("imagecapture");time.sleep(1)
    key("Right");key("space");layer("cameraPeek");expect(blue)
    transition("Image Capture",lambda:key("Right"),blue,green)
    key("Left");expect(blue)
    key("Escape");layer("none")
    assert (docs/"Zulu.png").read_bytes()==b"not an image"
    for path in (desk.home/"Pictures").iterdir():
        assert path.read_bytes()==(docs/path.name).read_bytes()

with tempfile.TemporaryDirectory() as card:
    dcim=Path(card)/"DCIM/100MSDCF"
    dcim.mkdir(parents=True)
    for i,color in enumerate([blue,green,orange]):
        Image.new("RGB",(2304,1536),color).save(dcim/f"DSC0000{i+1}.JPG")
    settings=dict(reduceMotion=1,titleBarTheme="GrayAcrylic",noPreview=1,aiNoWeekly=1,do_not_disturb=1,logoStill=1)
    with NativeSandbox(Path(sys.argv[2]).resolve(),1200,800,dark=False,settings=settings,extra={"PACIFIC_CAMERA":card}) as desk:
        try:check(desk)
        finally:
            logs=desk.logs()
            assert "Pacific-Native is running." in logs and "Traceback" not in logs,logs
