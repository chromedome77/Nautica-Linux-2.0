"""python3 -IB tests/editor_formatting.py /path/to/PacificKit [screenshots]"""
from pathlib import Path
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
            subprocess.run(["grim","-g","306,119 668x305",str(folder/(name+".png"))],env=desk.env,check=True)

    documents = desk.home/".local/share/pacific-native/Documents"
    documents.mkdir(exist_ok=True)
    desk.app("textedit")
    desk("type",text="field notes")
    key("ctrl+a")
    toolbar(554)
    capture("Text")
    key("Down")
    key("Return")
    key("Right")
    key("Return")
    desk("type",text="Review the ")
    toolbar(445)  # Rich
    toolbar(547)
    toolbar(573)
    desk("type",text="new draft")
    capture("Rich")
    toolbar(661)  # Clear future typing
    desk("type",text=" today.")
    toolbar(498)  # HTML
    key("ctrl+a")
    toolbar(598)  # Underline the markup
    capture("HTML")
    toolbar(448)
    capture("Preview")
    key("ctrl+s")
    desk("type",text="Format.html")
    key("Return")
    path = documents/"Format.html"
    for _ in range(40):
        if path.is_file():
            break
        time.sleep(.05)
    data = path.read_text()
    assert data == "<u>FIELD NOTES<br>Review the <strong><em>new draft</em></strong> today.</u>",data
    print("Text, Rich and HTML toolbar changes survived saving.",file=sys.stderr,flush=True)


if __name__=="__main__":
    with NativeSandbox(BASE,width=1280,height=800,dark=False) as desktop:
        check(desktop)
