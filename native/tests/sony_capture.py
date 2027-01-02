"""python3 -IB native/tests/sony_capture.py Desktop Native/native"""
from datetime import datetime
from io import BytesIO
import json,sys,tempfile,time
from pathlib import Path
from PIL import Image

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox
sys.path.insert(0,str(Path(__file__).resolve().parent))
from test_camera_service import raw

blue,green,orange=(33,85,175),(37,166,124),(215,83,38)

def photo(color):
    out=BytesIO()
    Image.new("RGB",(900,600),color).save(out,"JPEG")
    return raw(datetime(2026,12,20),out.getvalue())

def check(desk,card,frame):
    def key(keys): desk("key",keys=keys)
    def expect(color,overlay,point=(600,400)):
        limit=time.monotonic()+6
        while time.monotonic()<limit:
            desk("look",path=str(frame),scale=1,cursor=False)
            with Image.open(frame) as im:
                pixel=im.convert("RGB").getpixel(point)
            ui=json.loads((desk.run/"pacific-pilot/navigation").read_text())
            if ui["overlay"]==overlay and sum(abs(a-b) for a,b in zip(pixel,color))<14:return
            time.sleep(.12)
        raise AssertionError((color,pixel,ui))

    time.sleep(1)
    desk.app("imagecapture")
    time.sleep(.6)
    assert json.loads((desk.run/"pacific-pilot/navigation").read_text())["app"]=="imagecapture"
    camera=card/"DCIM/100MSDCF"
    camera.mkdir(parents=True)
    (camera/"Photo.ARW").write_bytes(photo(green))
    expect(green,"none",(380,211))
    key("Right");key("space");expect(green,"cameraPeek")
    key("Escape");key("super+w")
    print("Image Capture found a card inserted after launch and previewed its RAW.",flush=True)

    own=desk.home/".local/share/pacific-native/Documents"
    shared=desk.home/"Documents"
    shared.mkdir(exist_ok=True)
    (own/"Alpine.arw").write_bytes(photo(blue))
    (shared/"Cove.ARW").write_bytes(photo(green))
    Image.new("RGB",(900,600),orange).save(shared/"Cove.jpg")
    key("super+shift+o");key("super+r")
    time.sleep(1)
    desk("click",x=481,y=233)
    key("space");expect(green,"quick")
    key("Right");expect(orange,"quick")
    key("Left");expect(green,"quick")
    key("Left");expect(blue,"quick")
    key("Escape");key("space");expect(blue,"quick")
    key("Escape")
    assert (own/"Alpine.arw").read_bytes()==photo(blue)
    assert (shared/"Cove.ARW").read_bytes()==photo(green)
    print("Quick Look opened shared and Native Sony RAW, stepped to JPEG and back, and reopened without changing either RAW.")

with tempfile.TemporaryDirectory() as tmp:
    frame=Path(tmp)/"frame.png"
    card=Path(tmp)/"card"
    with NativeSandbox(Path(sys.argv[2]).resolve(),1200,800,dark=False,settings=dict(reduceMotion=1,noPreview=1,aiNoWeekly=1),extra={"PACIFIC_CAMERA":str(card)}) as desk:
        try:
            check(desk,card,frame)
        finally:
            logs=desk.logs()
            assert "Pacific-Native is running." in logs and "Traceback" not in logs,logs
