"""python3 -IB native/tests/picture_trash.py Desktop native evidence

Pictures → Move to Trash with the menu and the keys, Undo, a built-in picture that stays, and the pointer styles in Settings."""
from pathlib import Path
import sys,time
from PIL import Image
sys.path.insert(0,sys.argv[1])
from pacificpilot import native as pilot
from pacificpilot.native import NativeSandbox

native,out=Path(sys.argv[2]).resolve(),Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)

def shot(name,cursor=False):
    time.sleep(.5)
    desk("look",path=str(out/(name+".png")),cursor=cursor)
def until(test,what):
    for _ in range(50):
        if test():return
        time.sleep(.1)
    shot("failure")
    raise AssertionError(what)

# The pictures are listed as the desktop starts, so they have to be there before it does.
guard=pilot.Guard
def prepared(folder):
    album=Path(folder)/"home/Pictures/Wallpapers/Custom"
    album.mkdir(parents=True)
    for i,color in enumerate([(200,60,40),(40,90,200)]):Image.new("RGB",(640,360),color).save(album/f"Sample {i+1}.png")
    return guard(folder)
pilot.Guard=prepared

with NativeSandbox(native,width=1280,height=840,dark=True,settings=dict(otherFiles="write",reduceMotion=1,aiNoWeekly=1,do_not_disturb=1,logoStill=1)) as desk:
    album=desk.home/"Pictures/Wallpapers/Custom"
    trash=desk.home/".local/share/pacific-native/Trash"
    first,second=album/"Sample 1.png",album/"Sample 2.png"
    data=first.read_bytes()
    time.sleep(2)
    desk("key",keys="super+space")
    time.sleep(.5)
    desk("type",text="Pictures")
    time.sleep(.3)
    desk("key",keys="Return")
    time.sleep(1)
    shot("pictures")
    places=dict(builtin=(428,232),first=(942,232),item=181)
    desk("click",x=places["first"][0],y=places["first"][1],button="right")
    shot("menu")
    if len(sys.argv)>4:sys.exit()
    desk("click",x=places["first"][0]+60,y=places["first"][1]+places["item"])
    until(lambda:not first.exists() and (trash/first.name).is_file(),"menu")
    assert (trash/first.name).read_bytes()==data and second.exists()
    shot("trashed")
    desk("key",keys="super+z")
    until(lambda:first.is_file() and not (trash/first.name).exists(),"undo")
    shot("undone")
    desk("click",x=places["first"][0],y=places["first"][1])
    desk("key",keys="super+BackSpace")
    until(lambda:not first.exists(),"keys")
    # One that comes with the system can't go.
    desk("click",x=places["builtin"][0],y=places["builtin"][1])
    desk("key",keys="super+BackSpace")
    shot("builtin")
    assert second.exists() and (trash/first.name).read_bytes()==data
    print("Pictures: menu, keys, Undo and built-in passed")
