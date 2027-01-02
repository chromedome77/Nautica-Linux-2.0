"""python3 -IB native/tests/finder_replace.py Desktop Native/native evidence"""
import json
from pathlib import Path
import sys
import time

sys.path.insert(0, sys.argv[1])
from pacificpilot.native import NativeSandbox


def check(desk, mode):
    def click(x, y, count=1):
        desk("click", x=x, y=y, count=count)

    def key(*keys):
        for shortcut in keys:
            desk("key", keys=shortcut)

    def contents(folder):
        return [(folder/name).read_text() for name in names]

    root = desk.home/".local/share/pacific-native"
    docs, src = root/"Documents", root/"Downloads"
    names = ["Alpha.txt", "Bravo.txt"]
    new, old = [[prefix+name+"\n" for name in names] for prefix in ("new ", "old ")]
    for name, original, replacement in zip(names, old, new):
        (docs/name).write_text(original)
        (src/name).write_text(replacement)

    click(39, 227)
    key("super+shift+o", "super+r")
    if mode not in ("undo", "changed", "move-changed"):
        click(462, 210, 2)
        time.sleep(.35)
        assert json.loads((desk.run/"pacific-pilot/navigation").read_bytes())["app"] == "textedit"
        desk("type", text="editing ")
    click(197, 367)
    key("super+r", "ctrl+a", "super+c")
    click(201, 311)
    key("super+alt+v" if mode.startswith("move") else "super+v")
    if mode in ("changed", "move-changed"):
        old[0] = "saved elsewhere while the question was open"
        (docs/names[0]).write_text(old[0])
    if mode == "each":
        click(612, 498)
        click(610, 483)
    elif mode == "stop":
        click(609, 530)
    else:
        click(574, 425)
        click(606, 464 if mode == "keep" else 497)
    time.sleep(.75)
    desk("look", path=str(out/(mode+".png")), cursor=False)
    assert not list(docs.glob(".copy-*"))
    assert contents(src) == new
    if mode == "undo":
        assert contents(docs) == new
        key("super+z")
        time.sleep(.5)
    else:
        assert not any((root/"Trash").glob("*.txt"))
    assert contents(docs) == old
    if mode == "keep":
        assert all(text in [p.read_text() for p in docs.glob("*.txt")] for text in new)
    if mode in ("each", "light", "dark", "move-dark", "move-light"):
        key("Return")
        click(551, 82)
        key("super+s")
        time.sleep(.4)
        assert "editing " in (docs/names[1]).read_text()
    logs = desk.logs()
    assert "Traceback" not in logs and "Pacific-Native is running." in logs, logs[-500:]


out = Path(sys.argv[3]).resolve()
out.mkdir(parents=True, exist_ok=True)
for mode in ("changed", "move-changed", "dark", "light", "move-dark", "move-light", "each", "stop", "keep", "undo"):
    with NativeSandbox(Path(sys.argv[2]).resolve(), width=1160, height=760, dark=not mode.endswith("light"),
                       settings={"aiNoWeekly": 1, "reduceMotion": 1, "logoStill": 1}) as desk:
        check(desk, mode)
    print("Finder replacement passed", mode, flush=True)
