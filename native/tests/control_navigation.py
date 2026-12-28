"""python3 -IB native/tests/control_navigation.py /path/to/Desktop"""
import json
from pathlib import Path
import plistlib
import sys
import time

sys.path.insert(0, sys.argv[1])
from pacificpilot.native import NativeSandbox

native = Path(__file__).resolve().parents[1]


def until(read, matches):
    deadline = time.monotonic()+5
    while True:
        result = read()
        if matches(result):
            return result
        assert time.monotonic() < deadline, result
        time.sleep(.05)


def check(desk, scale):
    data = desk.home/".local/share/pacific-native"
    snapshot = data/".test-controls"
    settings = data/"Preferences/org.pacific.appearance.plist"

    def state(matches):
        return until(lambda: json.loads(snapshot.read_bytes()) if snapshot.exists() else None,
                     lambda s: s is not None and matches(s))

    def node(label):
        s = state(lambda s: any(n["label"] == label and n["enabled"] for n in s["nodes"]))
        found, = [n for n in s["nodes"] if n["label"] == label]
        return found

    def keys(*names):
        for name in names:
            desk("key", keys=name)

    def focus(label, reverse=False):
        target = node(label)["id"]
        for _ in range(1+len(state(lambda s: True)["nodes"])):
            s = state(lambda s: True)
            if s.get("focus") == target:
                return
            keys("shift+Tab" if reverse else "Tab")
            state(lambda t: t.get("focus") != s.get("focus"))
        raise AssertionError(label)

    def search(name):
        keys("super+f")
        desk("type", text=name)
        keys("Return")

    def contrast(value):
        until(lambda: plistlib.loads(settings.read_bytes())["values"] if settings.exists() else {},
              lambda values: values.get("contrast") is value)

    docs, src = data/"Documents", data/"Downloads"
    names = ("Apple.txt", "Banana.txt")
    for name in names:
        (docs/name).write_text("old")
        (src/name).write_text("new")

    def verify(before):
        until(lambda: [(docs/name).read_text() for name in names], lambda items: items == [before]*2)
        assert all((src/name).read_text()=="new" for name in names)
        assert not list(docs.glob(".copy-*"))

    desk.app("finder")
    keys("super+shift+o", "super+r")
    desk("click", x=197, y=367)
    keys("super+r", "ctrl+a", "super+c")
    desk("click", x=201, y=311)
    keys("super+v")
    first = node("Replace")
    assert first["role"] == "button" and first["id"]["scope"]["window"] == "files"
    focus("Replace")
    keys("space")
    state(lambda s: s["nodes"] and s["nodes"][0]["id"]["scope"] != first["id"]["scope"])
    assert "focus" not in state(lambda s: True)
    focus("Stop", reverse=True)
    keys("space")
    state(lambda s: all(n["id"]["scope"]["generation"]==0 for n in s["nodes"]))
    verify("old")
    keys("super+v")
    focus("Apply to All")
    keys("space")
    assert node("Apply to All")["checked"]
    focus("Replace")
    keys("space")
    state(lambda s: all(n["id"]["scope"]["generation"]==0 for n in s["nodes"]))
    verify("new")
    keys("super+z")
    verify("old")
    print(scale, "New question, Stop, Apply to All, Replace and Undo passed.", flush=True)

    keys("super+shift+n")
    state(lambda s: s.get("focus", {}).get("key") == "entry")
    desk("type", text="Temporary name")
    focus("Cancel", reverse=True)
    keys("space")
    state(lambda s: all(n["id"]["scope"]["generation"]==0 for n in s["nodes"]))
    assert not (docs/"Temporary name").exists()
    desk.app("settings")
    search("Accessibility")
    switch = node("Increase contrast")
    assert switch["role"]=="toggle" and not switch["checked"]
    focus("Increase contrast")
    keys("space")
    contrast(True)
    assert node("Increase contrast")["checked"]
    keys("Escape")
    assert "focus" not in state(lambda s: True)
    box = switch["bounds"]
    desk("click", x=box["x"]+box["w"]//2, y=box["y"]+box["h"]//2)
    contrast(False)
    focus("Keyboard", reverse=True)
    keys("space")
    state(lambda s: any(n["id"]["scope"]["section"]=="keyboard" for n in s["nodes"]))
    print(scale, "Prompt cancellation, Settings keyboard and pointer parity, pane navigation passed.", flush=True)

    # PACIFIC_TEST keeps the mail service offline. Never submit the second form.
    search("Email")
    focus("Set Up Gmail…")
    keys("space")
    assert node("Email address")["role"]=="textField"
    desk("type", text="test@example.invalid")
    keys("Return")
    field = node("Password")
    assert field["role"]=="passwordField"
    desk("type", text="sample")
    focus("Cancel")
    s = state(lambda s: True)
    assert all(n["id"]["scope"] == field["id"]["scope"] for n in s["nodes"])
    assert all(t not in json.dumps(s) for t in ("sample", "example.invalid", "value", "setupGmail"))
    keys("space")
    node("Set Up Gmail…")
    logs = desk.logs()
    assert "Traceback" not in logs and "Pacific-Native is running." in logs, logs[-500:]
    print(scale, "Private field, modal scope and cancellation passed.", flush=True)


for scale in (1, 2):
    with NativeSandbox(native, width=1160*scale, height=760*scale, scale=scale, dark=scale==1,
                       settings={"aiNoWeekly": 1, "reduceMotion": 1, "logoStill": 1},
                       extra={"PACIFIC_TEST_CONTROLS": "1"}) as desk:
        check(desk, scale)

with NativeSandbox(native, width=1160, height=760, settings={"loginApps": "settings"}) as desk:
    desk("key", keys="Tab")
    desk("wait")
    assert not (desk.home/".local/share/pacific-native/.test-controls").exists()
    assert "Pacific-Native is running." in desk.logs()
    print("Inspection is off by default.")
