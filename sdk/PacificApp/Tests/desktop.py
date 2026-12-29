"""Run the two separately linked examples on a disposable Pacific desktop."""
from pathlib import Path
import sys
import time

root = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(root))
from pacificpilot.sandbox import Sandbox

binaries = dict(zip(("Counter", "Checklist"), map(Path, sys.argv[1:3]), strict=True))
desk = Sandbox(root, width=1260, height=820, dark="--light" not in sys.argv)


def wait_for(read, matches):
    end = time.monotonic()+6
    while True:
        state = read()
        if matches(state):
            return state
        assert time.monotonic() < end, state
        time.sleep(.06)


def windows(count):
    return wait_for(lambda: desk("windows")["windows"], lambda rows: len(rows)==count)


def find(role, label, enabled=True):
    def read():
        return [w for w in desk("tree")["widgets"] if w["role"]==role and w.get("name")==label]
    return wait_for(read, lambda rows: len(rows)==1 and rows[0].get("disabled", False) != enabled)[0]


def key(shortcut):
    desk("key", keys="super+"+shortcut)


def press(name):
    desk("press", id=find("button", name)["id"])


def menu(name):
    x, y, width, height = find("menu", "Actions")["box"]
    desk("click", x=x+width//2, y=y+height//2)
    row = wait_for(lambda: [w for w in desk("tree")["widgets"] if w.get("name")==name and w["role"]=="menu item"], bool)[0]
    desk("press", id=row["id"])


def launch(name):
    desk("launch", command=[str((binaries[name]/name).resolve())])
    assert windows(1)[0]["title"]==name


try:
    launch("Counter")
    find("button", "Subtract One", False)
    key("d")
    press("Add One")
    find("button", "Subtract One")
    key("n")
    windows(2)
    # The new window starts at zero. Reset applies only to it, even with identical command IDs.
    key("i")
    key("r")
    key("w")
    windows(1)
    find("button", "Subtract One")
    key("d")
    find("button", "Subtract One", False)
    key("i")
    find("button", "Reset")
    menu("Reset")
    find("button", "Reset", False)
    key("q")
    windows(0)
    print("Counter passed button, keyboard, menu, disabled action and window lifecycle checks.", flush=True)

    launch("Checklist")
    find("button", "Add Item", False)
    find("text", "New item")
    desk("type", text="first item")
    find("button", "Add Item")
    key("i")
    find("button", "Add Item", False)
    find("button", "Remove Last")
    press("Remove Last")
    find("button", "Remove Last", False)
    key("w")
    windows(0)
    print("Checklist passed field binding, validation, shortcut, removal and close checks.", flush=True)
finally:
    desk.stop()
