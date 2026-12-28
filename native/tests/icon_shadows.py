"""python3 -IB native/tests/icon_shadows.py Desktop Native/native evidence"""
from pathlib import Path
import plistlib
import sys
from PIL import Image
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)
settings={"titleBarTheme":"GrayAcrylic","reduceMotion":1,"icon.letters":"Light Pastels",
          "icon.finder":"mark:F","icon.style.finder":"circle,100,yellow,black,none","icon.preview":"icon-0123456789abcdef"}


def check(desk,scale):
    def click(x,y):desk("click",x=x,y=y)
    def shot(name):
        path=out/f"{name}-{scale}x.png"
        desk("wait")
        desk("look",path=str(path),cursor=False,scale=1)
        with Image.open(path) as frame:return frame.convert("RGB")
    def face(frame,x=418,y=186):
        return frame.crop((x-32,y-32,x+32,y+32)).tobytes()
    def shade(a,b,x,y):
        return sum(a.getpixel((x,y)))-sum(b.getpixel((x,y)))

    data=desk.home/".local/share/pacific-native"
    # A normalized PNG with a square hole. Its inner boundary should also cast a shadow.
    (data/(".art-"+settings["icon.preview"])).write_bytes(b"".join(
        bytes((255,200,100,255 if 30<=max(abs(x-96),abs(y-96))<78 else 0))
        for y in range(192) for x in range(192)))
    desk.app("iconpreview")
    desk("scroll",x=980,y=620,clicks=4)
    plain=shot("plain")
    click(1080,697)
    one=shot("inner")
    assert shade(plain,one,418,160)>50 and shade(plain,one,418,160)>shade(plain,one,418,211)
    for point in [(418,154),(395,163),(406,186),(418,186),(418,216)]:
        assert plain.getpixel(point)==one.getpixel(point),point
    assert face(plain,545)==face(one,545) and face(plain,38,240)==face(one,38,240)
    desk("key",keys="super+z")
    assert face(shot("undo"))==face(plain)
    desk("key",keys="super+shift+z")
    assert face(shot("redo"))==face(one)
    click(442,793)
    assert shade(plain,shot("preview"),38,219)>25
    click(977,793)
    reverted=shot("revert")
    assert face(reverted)==face(plain) and face(reverted,38,240)==face(plain,38,240)

    click(1080,697)
    desk("scroll",x=980,y=620,clicks=-4)
    click(1055,287)
    click(1080,661)
    all_apps=shot("all")
    assert all_apps.getpixel((418,160))==one.getpixel((418,160))
    assert shade(plain,all_apps,545,160)>35 and shade(plain,all_apps,545,186)==0
    assert shade(plain,all_apps,672,539)>35 and shade(plain,all_apps,672,528)==0
    click(1065,793)
    applied=shot("apply")
    assert shade(plain,applied,38,219)>25 and shade(plain,applied,38,273)>20
    values=plistlib.loads((data/"Preferences/org.pacific.appearance.plist").read_bytes())["values"]
    assert values["icon.style.finder"]=="circle,100,yellow,black,inner"
    assert values["icon.all.style"]=="original,100,none,none,inner"
    click(970,661)
    soft=shot("soft")
    click(1024,661)
    strong=shot("strong")
    assert shade(plain,strong,545,216)>shade(plain,soft,545,216)>0
    click(916,661)
    assert face(shot("none"),545)==face(plain,545)
    print(f"Inner shadow passed at {scale}× for a custom circle, pastel artwork, PNG cutout and the Dock.")


for scale in (1,2):
    with NativeSandbox(Path(sys.argv[2]),width=1200*scale,height=840*scale,scale=scale,dark=scale==2,settings=settings) as desk:
        try:check(desk,scale)
        finally:
            logs=desk.logs()
            assert "Pacific-Native is running." in logs and "Traceback" not in logs,logs
