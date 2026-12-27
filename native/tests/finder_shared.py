"""python3 -IB native/tests/finder_shared.py Desktop evidence [write|read] [scale]"""
import json
import os
from pathlib import Path
import sys
import time

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

project=Path(__file__).resolve().parents[1]
out=Path(sys.argv[2]).resolve()
out.mkdir(exist_ok=True,parents=True)
mode=sys.argv[3] if len(sys.argv)>3 else "write"
scale=int(sys.argv[4]) if len(sys.argv)>4 else 1
assert mode in ("read","write")

def click(x,y,count=1,button="left"):
    desk("click",x=x,y=y,count=count,button=button)

def key(*names):
    for name in names:
        desk("key",keys=name)

def enter(text):
    desk("type",text=text)
    key("Return")

def check(name,app="files",overlay="none"):
    time.sleep(.45)
    until=time.monotonic()+4
    while True:
        state=json.loads((desk.run/"pacific-pilot/navigation").read_bytes())
        if state["app"]==app and (overlay is None or state["overlay"]==overlay):break
        assert time.monotonic()<until,(name,state)
        time.sleep(.1)
    desk("look",cursor=False,path=str(out/(name+".png")))
    print(name,app,state["overlay"],flush=True)

settings={"otherFiles":mode,"reduceMotion":1,"aiNoWeekly":1,"logoStill":1,"titleBarTheme":"Minimal"}
with NativeSandbox(project,width=1160*scale,height=760*scale,scale=scale,dark=scale>1,settings=settings,samples=False) as desk:
    folder=desk.home/"Documents/Audit files"
    folder.mkdir(mode=0o700)
    table="Package\tVersion\tKind\tDecision\tReason\tInstalled size\tSource\n"
    table+="".join(f"example-{i}\t1.0.2\tTool\tKeep\tIn use by the desktop\t16 MiB\tLocal\n" for i in range(1305))
    files={"Inventory.tsv":table,"Read me.md":"# Report\n\nA sample document.\n","Review.sh":'#!/bin/bash\ntouch "$HOME/RAN"\n'}
    for name,txt in files.items():
        (folder/name).write_text(txt)
        (folder/name).chmod(0o600)
    runtime=desk.home/".local/lib/pacific-native/runtime"
    (runtime/"bin").mkdir(parents=True,exist_ok=True)
    if not (runtime/"bin/bash").exists():
        (runtime/"bin/bash").symlink_to("/usr/bin/bash")
        (runtime/"manifest.json").write_text(json.dumps({"glibc":os.confstr("CS_GNU_LIBC_VERSION")}))
    time.sleep(3)
    click(39,227)
    key("super+shift+g","ctrl+a")
    enter("Pacific-Hybrid/Documents")
    key("super+2","super+r")
    time.sleep(1)
    click(401,185,button="right")
    check("selected",overlay="item")
    if mode=="write":
        click(462,266)
        check("selected-terminal","terminal")
        key("super+w")
        time.sleep(.6)
    key("Escape")
    click(401,185,2)
    check("files")
    click(491,360,button="right")
    check("menu",overlay="item")
    click(549,410)
    check("info",overlay="info")
    key("Escape")
    click(80,14)
    click(98,47)
    check("about")
    key("Return")
    click(410,239,2)
    check("script",overlay="quick")
    key("Escape")
    click(410,182,2)
    check("inventory",overlay="quick")
    key("Down","Escape")
    click(410,210,2)
    check("report","textedit")
    key("super+w")
    click(490,360,button="right")
    click(565,520)
    if mode=="read":
        check("restricted",overlay=None)
    else:
        check("terminal","terminal")
        enter('pwd > "$HOME/started-here"')
        time.sleep(.7)
        assert (desk.home/"started-here").read_text().strip()==str(folder)
        for name in files:
            # Clear the display before printing a labelled OSC 8 link, independent of prompt width.
            enter(r"printf '\033[2J\033[H\033]8;;%s\007View document\033]8;;\007\n' '"+(folder/name).as_uri()+"'")
            check("label-"+name,"terminal")
            click(300,108)
            if name.endswith(".md"):
                check("link-"+name,"textedit")
                key("super+w")
                click(300,147)  # Give Terminal focus again after closing the document.
            else:
                check("link-"+name,"terminal","quick")
                key("Escape")
    assert not (desk.home/"RAN").exists()
    assert all((folder/name).read_text()==text for name,text in files.items())
    assert "Traceback" not in desk.logs()
