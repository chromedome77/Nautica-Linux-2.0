"""python3 -IB native/tests/screenshot_drag.py /path/to/Desktop [extracted Native for testing]"""
from pathlib import Path
import os
import sys
import time

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox


def check(desk):
    data=desk.home/".local/share/pacific-native"
    def key(name):
        desk("key",keys=name)
    def wait(test):
        until=time.monotonic()+5
        while not test():
            assert time.monotonic()<until,desk.logs()
            time.sleep(.05)
    def shot():
        folder=data/"Screenshots"
        previous=set(folder.glob("*.png"))
        key("super+shift+3")
        wait(lambda:set(folder.glob("*.png"))-previous)
        path,=set(folder.glob("*.png"))-previous
        wait(lambda:path.read_bytes().endswith(b"IEND\xaeB\x60\x82"))
        time.sleep(.55)  # thumbnail slides in over 250 ms
        desk("move",**thumb,seconds=.25)
        return path

    thumb=dict(x=1090,y=760)
    time.sleep(1)  # Let the desktop finish launching before invoking Spotlight.
    desk.app("terminal")
    desk("type",text="cp -- ")
    first=shot()
    desk("drag",**thumb,to_x=600,to_y=400)
    desk("type",text="dropped.png")
    key("Return")
    wait(lambda:(desk.home/"dropped.png").exists())
    assert first.read_bytes()==(desk.home/"dropped.png").read_bytes()

    second=shot()
    desk("click",**thumb,button="right")
    desk("click",x=1090,y=765)  # Copy
    desk("type",text="cp -- ")
    key("super+v")
    desk("type",text="pasted.png")
    key("Return")
    wait(lambda:(desk.home/"pasted.png").exists())
    assert second.read_bytes()==(desk.home/"pasted.png").read_bytes()

    third=shot()
    target=data/"Desktop"/third.name
    desk("drag",**thumb,to_x=165,to_y=420,drop=False)
    key("Escape")
    desk("release")
    assert third.exists() and not target.exists()
    desk("move",**thumb,seconds=.35)
    time.sleep(.25)
    desk("drag",**thumb,to_x=165,to_y=420)
    wait(target.exists)
    assert third.read_bytes()==target.read_bytes()
    logs=desk.logs()
    assert "Pacific-Native is running." in logs and "Traceback" not in logs,logs
    print("Thumbnail to Terminal, clipboard to Terminal, Escape and copy to Desktop passed.")


if __name__=="__main__":
    native=Path(sys.argv[2]) if len(sys.argv)>2 else Path(__file__).resolve().parents[1]
    # The session compositor handles Escape while Wayland holds the drag grab.
    assert (native/"windowserver/labwc").is_file()
    os.environ["PATH"]=str((native/"windowserver").resolve())+os.pathsep+os.environ["PATH"]
    with NativeSandbox(native,width=1200,height=840,settings={"desktop_icons":0,"captureFolder":"Screenshots"}) as desk:
        check(desk)
