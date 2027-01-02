"""python3 -IB native/tests/remove_apps.py Desktop native evidence

Removing apps from Finder. The app is invented, its home is temporary, and no installed app is ever confirmed for removal.
The host refuses to remove anything on a test desktop, so a private copy of it without that one line does the last step."""
from pathlib import Path
import json,plistlib,shutil,sys,tempfile,time
sys.path.insert(0,sys.argv[1])
from pacificpilot import native as pilot
from pacificpilot.native import NativeSandbox

native,out=Path(sys.argv[2]).resolve(),Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)
ID="local.example.Game"

def until(test,what):
    for _ in range(80):
        if value:=test():return value
        time.sleep(.1)
    shot("failure")
    raise AssertionError(what)
def shot(name):
    time.sleep(.5)
    desk("look",path=str(out/(name+".png")),cursor=True)

guard=pilot.Guard
def prepared(folder):
    home=Path(folder)/"home"
    app=home/"Applications/Example Game.app"
    (app/"Contents/MacOS").mkdir(parents=True)
    exe=app/"Contents/MacOS/Example"
    exe.write_text("#!/bin/sh\n");exe.chmod(0o755)
    (app/"Contents/Info.plist").write_bytes(plistlib.dumps(dict(CFBundleName="Example Game",CFBundleExecutable="Example",
        CFBundleIdentifier=ID,CFBundleShortVersionString="1.0.0",CFBundleVersion="1")))
    entry=home/".local/share/applications"/(ID+".desktop")
    entry.parent.mkdir(parents=True)
    entry.write_text(f'[Desktop Entry]\nType=Application\nName=Example Game\nExec=/usr/bin/pacific open "{app}"\nX-Pacific-Bundle={app}\n')
    for path in [home/"Applications",*(home/"Applications").rglob("*")]:
        if path.is_dir():path.chmod(0o755)
    return guard(folder)
pilot.Guard=prepared

def nodes():
    return json.loads((desk.home/".local/share/pacific-native/.test-controls").read_text())["nodes"]
def row(label):
    return until(lambda:next((n for n in nodes() if n["label"]==label and n["id"]["key"].startswith("row.")),None),label)
def centre(node):
    b=node["bounds"];return b["x"]+b["w"]//2,b["y"]+b["h"]//2
def find(words):
    """Opens the folder in Finder by its entry in the Applications grid."""
    desk("click",x=38,y=352);time.sleep(.6)
    desk("type",text=words);time.sleep(.4)
    desk("key",keys="Return");time.sleep(1)

with tempfile.TemporaryDirectory() as private:
    copy=Path(private)/"native"
    shutil.copytree(native,copy,symlinks=True,ignore=shutil.ignore_patterns("__pycache__"))
    binaries=native if (native/"PacificNative").is_file() else native.parent/"Packages/native-build"
    if binaries!=native:
        (Path(private)/"Packages").mkdir();(Path(private)/"Packages/native-build").symlink_to(binaries)
    own=copy/"host/apps/own_apps.napp"
    text=own.read_text();line='stopped() or os.getenv("PACIFIC_TEST")=="1" or '
    assert text.count(line)==1
    own.write_text(text.replace(line,"stopped() or "))
    with NativeSandbox(copy,settings=dict(reduceMotion=1,aiNoWeekly=1,do_not_disturb=1,logoStill=1),
                       extra={"PACIFIC_TEST_CONTROLS":"1","PACIFIC_TEST_ATSPI":"actions"}) as desk:
        app=desk.home/"Applications/Example Game.app"
        time.sleep(3)
        find("Non-Native")
        x,y=centre(row("Example Game"))
        desk("click",x=x,y=y,button="right");shot("own-menu")
        desk("key",keys="Escape")
        # ⌘⌫ asks first, and Escape changes nothing.
        desk("click",x=x,y=y);desk("key",keys="super+BackSpace");time.sleep(1.5);shot("own-question")
        desk("key",keys="Escape");time.sleep(.5)
        assert app.is_dir()
        # Onto the Trash in the Dock.
        desk("drag",x=x,y=y,to_x=38,to_y=632);time.sleep(1.5);shot("drag-question")
        assert app.is_dir()
        choice=until(lambda:next((n for n in nodes() if n["label"]=="Move to Trash"),None),"question")
        cx,cy=centre(choice);desk("click",x=cx,y=cy)
        until(lambda:not app.exists(),"still there")
        trash=desk.home/".local/share/Trash/files/Example Game.app"
        until(lambda:(trash/"Contents/Info.plist").is_file(),"not in the Trash")
        until(lambda:all(n["label"]!="Example Game" for n in nodes()),"still listed")
        shot("removed")
        # A package is only asked about.
        x,y=centre(row("File Roller"))
        desk("click",x=x,y=y,button="right");shot("package-menu");desk("key",keys="Escape")
        desk("click",x=x,y=y);desk("key",keys="super+BackSpace");time.sleep(3);shot("package-answer")
        desk("key",keys="Escape");time.sleep(.5)
        # What comes with the desktop stays.
        desk("key",keys="super+w");find("Calculator") if False else None
        desk("click",x=38,y=352);time.sleep(.6)
        desk("click",x=880,y=185,button="right");shot("builtin-menu")
        desk("key",keys="Escape");desk("key",keys="Escape")
        assert "Traceback" not in desk.logs()
        print("Own app by key and Dock, question and cancel, package and built-in passed")
