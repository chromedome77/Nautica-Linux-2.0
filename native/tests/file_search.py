"""python3 -IB native/tests/file_search.py Desktop"""
import json, sys, time
from pathlib import Path
sys.path.insert(0, sys.argv[1])
from pacificpilot.native import NativeSandbox

project = Path(__file__).resolve().parents[1]
for hide in (0, 1):
    with NativeSandbox(project, width=1280, height=840, samples=False,
                       settings=dict(hideRecents=hide, otherFiles="off", reduceMotion=1, aiNoWeekly=1)) as desk:
        def key(*names):
            for name in names:
                desk("key", keys=name)

        def wait(app, overlay="none"):
            end = time.monotonic()+4
            while True:
                state = json.loads((desk.run/"pacific-pilot/navigation").read_text())
                if state["app"] == app and state["overlay"] == overlay:
                    return
                assert time.monotonic() < end, state
                time.sleep(.1)

        def search(query):
            key("super+space", "super+2")
            desk("type", text=query)
            key("Return")

        root = desk.home/".local/share/pacific-native"
        old = root/"Documents/SeaGlass.txt"
        old.write_text("one")
        (root/"Trash/SeaGlass.txt").write_text("two")
        desk.app("finder")
        key("super+r")
        search("seaglass")
        if not hide:
            wait("textedit")
            key("super+w")
            desk.app("finder")
        else:
            wait("files", "spotlight")
            key("Escape")
        wait("files")
        new = old.with_name("ReefNotes.txt")
        old.rename(new)
        key("super+r")
        search("seaglass")
        wait("files", "spotlight")
        key("Escape")
        if not hide:
            search("reefnotes")
            wait("textedit")
            key("super+w")
            desk.app("finder")
            wait("files")
        key("super+f")
        desk("type", text="reefnotes")
        desk("click", x=426, y=250, count=2)
        wait("textedit")
        assert "Traceback" not in desk.logs() and "Pacific-Native is running." in desk.logs()
        print("Finder and Spotlight refresh, Trash and visibility passed, hideRecents =", hide, flush=True)
