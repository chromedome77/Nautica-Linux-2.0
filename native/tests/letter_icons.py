"""python3 -IB native/tests/letter_icons.py /path/to/Desktop [Native test tree] [evidence folder]"""
import os
from pathlib import Path
import plistlib
import sys
import time
from PIL import Image

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox


def check(desk,dark):
    def key(keys):
        desk("key",keys=keys)
    def click(x,y):
        desk("click",x=x,y=y)
    def type_in(text):
        desk("type",text=text)
    def wait_for(**wanted):
        path=desk.home/".local/share/pacific-native/Preferences/org.pacific.appearance.plist"
        until=time.monotonic()+4
        while True:
            saved=plistlib.loads(path.read_bytes())["values"] if path.exists() else {}
            if all(saved.get(k)==v for k,v in wanted.items()):
                return
            assert time.monotonic()<until,(wanted,saved)
            time.sleep(.05)
    def look(name):
        folder=Path(sys.argv[3]).resolve() if len(sys.argv)>3 else desk.folder
        folder.mkdir(parents=True,exist_ok=True)
        time.sleep(.35)
        path=folder/(name+("-dark" if dark else "-light")+".png")
        desk("look",path=str(path),cursor=False)
        with Image.open(path) as frame:
            return frame.convert("RGB")

    apps=desk.home/".local/share/applications"
    apps.mkdir(parents=True,exist_ok=True)
    for name,icon in (("Example",""),("Assigned","Icon=/usr/lib/pacific-native/icons/finder-diagonal-ink.png")):
        (apps/("one."+name+".desktop")).write_text("[Desktop Entry]\nType=Application\nName=Zinc "+name+"\nExec=/usr/bin/true\n"+icon+"\n")
    os.utime(apps,(1,1))
    key("super+space")
    type_in("Icon Studio")
    key("Return")
    time.sleep(.6)
    type_in("find")
    click(942,348)
    star=look("star")
    click(1073,348)
    type_in("AB")
    key("Return")
    look("invalid")
    key("BackSpace")
    key("BackSpace")
    type_in("Q")
    key("Return")
    key("super+z")
    undone=look("undo")
    assert all(star.getpixel((x,180))==undone.getpixel((x,180)) for x in range(960,1036))
    key("super+shift+z")
    # Equal swatches must leave the foreground legible in the actual preview.
    x=1059 if dark else 963
    click(x,627)
    click(x,707)
    contrast=look("contrast")
    values=[contrast.getpixel((x,y))[0] for x in range(980,1016) for y in range(164,196)]
    assert min(values)<32 and max(values)>240
    click(1065,793)
    color="black" if dark else "white"
    expected={"icon.finder":"mark:Q","icon.style.finder":f"circle,100,{color},{color},none"}
    wait_for(**expected)
    key("super+2")
    type_in("down")
    key("super+l")
    look("downloads")
    click(465,438)  # Color
    click(1065,793)
    wait_for(**expected,**{"icon.downloads":"downloads-color"})
    key("super+w")
    key("super+space")
    type_in("Zinc")
    # Both launchers use true. The assigned icon keeps both halves of its face.
    image=look("apps")
    center,first,pitch=292,293,42
    sample=range(center-8,center+9)
    face=[image.getpixel((x,first))[0] for x in sample]
    assert min(face)<25 and max(face)>240
    # The unassigned one must draw T for true, even though its display name starts with Z.
    def row(offset):
        y=first+pitch+offset
        bg=image.getpixel((center-8,y))
        return [x for x in sample if sum(abs(a-b) for a,b in zip(bg,image.getpixel((x,y))))>170]
    assert len(row(-6))>=7 and center in row(2) and len(row(2))<=4
    assert "Pacific-Native is running." in desk.logs() and "Traceback" not in desk.logs()
    print("Finder symbol, contrast, Downloads, process initials and assigned artwork passed in", "dark" if dark else "light")


if __name__=="__main__":
    native=Path(sys.argv[2]) if len(sys.argv)>2 else Path(__file__).resolve().parents[1]
    for dark in (False,True):
        with NativeSandbox(native,width=1200,height=840,dark=dark,settings={"titleBarTheme":"GrayAcrylic",
                           "icon.finder":"finder-diagonal-ink","icon.style.finder":"circle,100,none,none,none",
                           "icon.letters":"Dark Pastels" if dark else "Paper"}) as desk:
            check(desk,dark)
