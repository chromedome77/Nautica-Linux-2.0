"""python3 -IB native/tests/dock_restore.py Desktop extracted/usr/lib/pacific-native"""
from pathlib import Path
from unittest.mock import patch
import os, plistlib, sys, time

sys.path[:0]=[sys.argv[1],sys.argv[2]]
from pacificpilot import native
import naut
from host.core.text import app_key

project=Path(sys.argv[2]).resolve()
os.environ["PATH"]=str(project/"windowserver")+os.pathsep+os.environ["PATH"]
guard=native.Guard
garden="shared-"+app_key("test.Garden")
offline="win-0123456789abcdef-0"
saved=Path(".local/share/pacific-native/Preferences/org.pacific.dock.plist")


def seed(folder):
    home=folder/"home"
    if previous:
        path=home/saved
        path.parent.mkdir(mode=0o700,parents=True,exist_ok=True)
        path.write_bytes(previous)
        path.chmod(0o600)
        app=home/".local/share/applications/test.Garden.desktop"
        app.parent.mkdir(parents=True,exist_ok=True)
        app.write_text("[Desktop Entry]\nType=Application\nName=Garden\nExec=/usr/bin/true\nIcon=application-x-executable\n")
    return guard(folder)


def reorder(desk,start,end,expected):
    time.sleep(1.5)
    desk("drag",x=37,y=start,to_x=37,to_y=end,seconds=.8)
    path=desk.home/saved
    until=time.monotonic()+4
    while True:
        contents=path.read_bytes()
        pins=plistlib.loads(contents)["values"]["pins"]
        if pins==expected:return contents
        assert time.monotonic()<until,(pins,expected)
        time.sleep(.08)


previous=None
settings={"dock_magnify":0,"reduceMotion":1,"dock_size":52}
with patch.object(native,"Guard",seed):
    # Move Calculator after Finder while both external apps are unavailable.
    order=["files","launcher",garden,"terminal",offline,"pictures","math",garden,"win-invalid","window-123"]
    with native.NativeSandbox(project,width=1200,height=840,settings=dict(settings,pins=",".join(order))) as desk:
        previous=reorder(desk,483,315,["files","math","launcher",garden,"terminal",offline,"pictures"])
    # Load just the saved Dock plist. Garden should now be visible between Applications and Terminal.
    with native.NativeSandbox(project,width=1200,height=840,settings=settings) as desk:
        reorder(desk,402,286,["files",garden,"math","launcher","terminal",offline,"pictures"])
print("Dock restored the order after relaunch, including a returning app and an offline pin.")
