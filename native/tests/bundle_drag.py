"""python3 -IB native/tests/bundle_drag.py Desktop Native evidence"""
import os,sys,time
from pathlib import Path
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3])
out.mkdir(exist_ok=True)
os.environ["PACIFIC_PILOT_VIEW"]="0"
with NativeSandbox(Path(sys.argv[2]),width=1300,height=900,dark=True,settings={"reduceMotion":1}) as desk:
    def shot(name):
        time.sleep(.45)
        desk("look",path=str(out/(name+".png")),cursor=False)
    def key(k):desk("key",keys=k)
    def drag(x,y,u,v,**kw):desk("drag",x=x,y=y,to_x=u,to_y=v,seconds=.55,**kw)
    def finder():desk("click",x=1083,y=830)
    bundle=desk.home/"Applications/A Local App.app"
    start=bundle/"Contents/MacOS/A Local App"
    start.parent.mkdir(parents=True)
    start.write_text("#!/bin/sh\nexit 20\n")
    start.chmod(0o755)
    entry=desk.home/".local/share/applications/test.Local.desktop"
    entry.parent.mkdir(parents=True,exist_ok=True)
    entry.write_text(f'[Desktop Entry]\nType=Application\nName=A Local App\nExec=/usr/bin/pacific open "{bundle}" %F\nX-Pacific-Bundle={bundle}\nIcon=application-x-executable\nTerminal=false\n')
    time.sleep(3)
    desk.app("terminal")
    time.sleep(.5)
    desk("type",text="printf '%s' > check.txt ")
    desk.app("finder")
    key("super+shift+a")
    shot("finder")
    for _ in range(2):desk("click",x=1244,y=400)
    drag(663,265,364,90)
    finder()
    shot("apps")
    try:
        drag(573,390,210,230,drop=False)
        shot("cancel")
        key("Escape")
    finally:desk("release")
    time.sleep(.6)
    drag(573,390,210,230)
    time.sleep(.8)
    shot("pasted")
    check=desk.home/"check.txt"
    assert not check.exists()
    key("Return")
    time.sleep(.45)
    assert check.read_text()==str(bundle)
    print("Finder cancellation and single unsubmitted path passed")
    desk("type",text="printf '%s' > pin.txt ")
    finder()
    drag(573,390,34,406)
    shot("pinned")
    drag(38,378,210,230)
    time.sleep(.9)
    shot("retained")
    assert not (desk.home/"pin.txt").exists()
    key("Return")
    time.sleep(.45)
    assert (desk.home/"pin.txt").read_text()==str(bundle)
    desk("type",text="printf '%s' > again.txt ")
    drag(38,378,210,230)
    time.sleep(.9)
    key("Return")
    time.sleep(.45)
    assert (desk.home/"again.txt").read_text()==str(bundle)
    print("Dock pin, Terminal drop and preserved pin passed")
    logs=desk.logs()
    assert "Pacific-Native is running." in logs and "Traceback" not in logs,logs
