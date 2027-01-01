"""Exercise the installed bundle with an isolated desktop, keyring and home."""
import json
from pathlib import Path
import subprocess as sp
import sys
import time
import os
kit=os.environ.get("PACIFIC_KIT","/usr/lib/pacific-shell")
sys.path.insert(0,kit)
from pacificpilot.sandbox import Sandbox

app=Path(sys.argv[1]).resolve()/"Contents"
desk=Sandbox(kit,width=1240,height=880,dark="--dark" in sys.argv,software=True,samples=False)
def widgets():return desk("tree")["widgets"]
def find(role,name):
    until=time.monotonic()+5
    while True:
        items=[w for w in widgets() if w["role"]==role and w.get("name")==name and not w.get("disabled")]
        if items:return items[0]
        if time.monotonic()>until:raise AssertionError((role,name,[(w["role"],w.get("name")) for w in widgets() if "button" in w["role"]]))
        time.sleep(.1)
def click(w):
    if w["role"]=="button":
        desk("press",id=w["id"]);time.sleep(.35);return
    # Pilot reports coordinates relative to the centered surface including shadow.
    x,y,width,height=w["box"]
    desk("click",x=94+x+width//2,y=29+y+height//2)
    time.sleep(.22)
def action(name):click(find("button",name))
def tab(i):
    click([w for w in widgets() if w["role"]=="button" and not w.get("name")][i])
    time.sleep(.35)
def enter(i,value):
    click(sorted([w for w in widgets() if w["role"] in ("text","password text")],key=lambda w:w["box"][1])[i])
    desk("type",text=value)
def read():return json.loads((desk.home/".config/shoal/shortcuts.json").read_text())
try:
    assert desk.env["HOME"]==str(desk.home) and desk.env["PACIFIC_TEST"]=="1"
    sp.run(["gnome-keyring-daemon","--unlock","--components=secrets"],input=b"disposable",env=desk.env,stdout=sp.DEVNULL,check=True)
    desk("launch",command=[str(app/"MacOS/Shoal")])
    find("button","Refresh")
    time.sleep(.5)
    for i,name,value in [(0,"sayit","/usr/bin/printf"),(1,"recent","ls -lt"),(2,"work","~/Documents")]:
        tab(i)
        enter(0,name)
        enter(1,value)
        action("Add")
        find("button","Edit")
        assert read()[name]["kind"]==["app","alias","folder"][i]
        if i==1:
            action("Edit")
            find("button","Save Changes")
            enter(1,"a")
            action("Save Changes")
            find("button","Edit")
            assert read()[name]["value"]=="ls -lta"
        action("Remove")
        action("Cancel")
        assert name in read()
        action("Remove")
        action("Confirm Removal")
        assert name not in read()
    tab(3)
    enter(0,"TRIAL_KEY")
    enter(1,"disposable-verification")
    assert "disposable-verification" not in str(widgets())
    action("Add")
    find("button","Replace")
    assert not read()
    action("Remove")
    action("Confirm Removal")
    assert sp.check_output([app/"Helpers/shoal-store","keys"],env=desk.env)==b"{}"
    print("Apps, aliases, edit, folders, cancel, removal, secure entry and keyring passed.")
finally:
    desk.stop()
