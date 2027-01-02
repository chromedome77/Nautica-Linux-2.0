"""python3 -IB tests/editor_formatting.py /path/to/PacificKit [screenshots]"""
from pathlib import Path
import os
import subprocess
import sys
import time

BASE = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(BASE),sys.argv[1]]
from pacificpilot.native import NativeSandbox


def check(desk):
    def key(keys):
        desk("key",keys=keys)
        time.sleep(.25)

    def toolbar(x):
        desk("click",x=x,y=226)
        time.sleep(.25)

    def capture(name):
        if len(sys.argv)>2:
            folder = Path(sys.argv[2])
            folder.mkdir(parents=True,exist_ok=True)
            subprocess.run(["grim","-g","306,160 668x360",str(folder/(name+".png"))],env=desk.env,check=True)

    documents = desk.home/".local/share/pacific-native/Documents"
    documents.mkdir(exist_ok=True)
    time.sleep(1.2)
    desk.app("textedit")
    desk("type",text="field notes")
    toolbar(715)  # Select All
    toolbar(522)
    capture("Text")
    key("Down")
    key("Return")
    key("Right")
    key("Return")
    desk("type",text="Review the ")
    toolbar(413)  # Rich
    toolbar(515)
    toolbar(541)
    desk("type",text="new draft")
    capture("Rich")
    toolbar(632)  # Clear future typing
    desk("type",text=" today.")
    toolbar(466)  # HTML
    key("ctrl+a")
    toolbar(567)  # Underline the body without wrapping the page itself
    capture("HTML")
    toolbar(413)
    capture("Preview")
    key("ctrl+s")
    desk("type",text="Format.html")
    key("Return")
    path = documents/"Format.html"
    for _ in range(40):
        if path.is_file():
            break
        time.sleep(.05)
    capture("Saved")
    data = path.read_text()
    assert data.startswith('<!DOCTYPE html>\n<html>\n<head>') and '<meta charset="utf-8">' in data,data
    assert data.count("<body>")==1 and data.endswith("<body>\n<u>FIELD NOTES\nReview the <strong><em>new draft</em></strong> today.</u>\n</body>\n</html>"),data
    print("Text, Rich and HTML toolbar changes survived saving.",file=sys.stderr,flush=True)


if __name__=="__main__":
    with NativeSandbox(os.environ.get("NATIVE_LIB", BASE),width=1280,height=800,dark=False,settings={"titleBarTheme":"Standard","reduceMotion":1,"dock_hide":1}) as desktop:
        check(desktop)
        assert "Traceback" not in desktop.logs(),desktop.logs()
