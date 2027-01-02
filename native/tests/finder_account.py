"""python3 -IB native/tests/finder_account.py Desktop native evidence [read|write|off] [scale]"""
from pathlib import Path
import sys
import time

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]).resolve()
out.mkdir(exist_ok=True,parents=True)
mode=sys.argv[4] if len(sys.argv)>4 else "write"
scale=int(sys.argv[5]) if len(sys.argv)>5 else 1
assert mode in ("read","write","off")

def key(keys):
    desk("key",keys=keys)
    time.sleep(.15)

def enter(text):
    key("ctrl+a")
    desk("type",text=text)
    key("Return")
    time.sleep(.5)

def go(path):
    key("super+shift+g")
    enter(path)

def shot(name):
    desk("look",cursor=False,path=str(out/(name+".png")))

def expect(path,body=None):
    until=time.monotonic()+4
    while time.monotonic()<until:
        if path.exists() and (body is None or path.read_text()==body):return
        time.sleep(.15)
    shot("failure")
    raise AssertionError((path.name,body))

settings={"otherFiles":mode,"reduceMotion":1,"aiNoWeekly":1,"logoStill":1,"titleBarTheme":"Minimal"}
with NativeSandbox(sys.argv[2],width=1100*scale,height=760*scale,scale=scale,dark=scale==1,settings=settings,samples=False) as desk:
    projects=desk.home/"Projects"
    notes=projects/"Field Notes"
    notes.mkdir(parents=True)
    (desk.home/"Workshop").mkdir()
    (projects/"Alias").symlink_to(notes)
    (projects/".hidden").mkdir()
    source=notes/"Record.txt"
    source.write_text("initial")
    time.sleep(3)
    desk.app("finder")
    key("super+shift+h")
    time.sleep(.6)
    shot("home")
    go("~/Projects")
    shot("projects")
    if mode!="off":
        go(str(notes))
        key("super+2")
        time.sleep(.45)
        shot("notes")
        key("super+shift+n")
        if mode=="write":
            enter("Results")
            expect(notes/"Results")
            shot("created")
            key("Return")
            enter("Checks")
            expect(notes/"Checks")
            assert not (notes/"Results").exists()
            time.sleep(.8)
            key("shift+Down")
            shot("selection")
            key("super+c")
            go("~/Workshop")
            key("super+v")
            expect(desk.home/"Workshop/Record.txt","initial")
            expect(desk.home/"Workshop/Checks")
            shot("copy")
            go("Projects/Field Notes")
            key("super+alt+n")
            time.sleep(.5)
            desk("type",text="New entry")
            key("super+s")
            time.sleep(.5)
            shot("save")
            enter("Journal.txt")
            expect(notes/"Journal.txt","New entry")
            key("ctrl+a")
            desk("type",text="Second entry")
            key("super+s")
            expect(notes/"Journal.txt","Second entry")
            key("super+w")
            time.sleep(.4)
            shot("finished")
        else:
            shot("locked")
            assert list(notes.iterdir())==[source]
    assert source.read_text()=="initial"
    logs=desk.logs()
    assert "Traceback" not in logs and "Pacific-Native is running." in logs,logs
    print(mode,scale,"passed")
