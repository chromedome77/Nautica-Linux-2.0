"""python3 -IB native/tests/accessibility.py /path/to/Desktop [unpacked/native]"""
from pathlib import Path
import json
import os
import subprocess
import sys
import time


def inspect():
    import gi
    gi.require_version("Atspi","2.0")
    from gi.repository import Atspi
    desktop=Atspi.get_desktop(0)
    for i in range(desktop.get_child_count()):
        app=desktop.get_child_at_index(i)
        if not app or app.get_name()!="Nautica OS Native":
            continue
        rows=[]
        for j in range(app.get_child_count()):
            node=app.get_child_at_index(j)
            box=node.get_extents(Atspi.CoordType.WINDOW)
            states=node.get_state_set()
            assert node.get_action_iface() is None and node.get_text_iface() is None
            assert node.get_role_name()!="list item" and not node.get_name().startswith("Result ")
            rows.append(dict(name=node.get_name(),role=node.get_role_name(),w=box.width,h=box.height,
                             focused=states.contains(Atspi.StateType.FOCUSED),enabled=states.contains(Atspi.StateType.ENABLED),
                             checked=states.contains(Atspi.StateType.CHECKED)))
        print(json.dumps(rows))
        return
    raise AssertionError("No Native accessibility provider")


if sys.argv[1]=="--read":
    inspect()
    sys.exit()

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

native=Path(sys.argv[2]).resolve() if len(sys.argv)>2 else Path(__file__).resolve().parents[1]


def test(desk):
    def key(*keys):
        for k in keys:
            desk("key",keys=k)

    def read():
        bus=desk.run/"at-spi/bus"
        assert bus.is_socket()
        rows=json.loads(subprocess.check_output([sys.executable,"-IB",__file__,"--read"],
            env=dict(desk.env,AT_SPI_BUS_ADDRESS="unix:path="+str(bus)),timeout=6))
        assert all(row["w"]>0 and row["h"]>0 for row in rows)
        assert sum(row["focused"] for row in rows)<=1
        return rows

    def find(name,**wanted):
        deadline=time.monotonic()+5
        while True:
            rows=read()
            for row in rows:
                if row["name"]==name and wanted.items()<=row.items():
                    return row
            assert time.monotonic()<deadline,(name,wanted,rows)
            time.sleep(.08)

    def focus(name):
        find(name,enabled=True)
        key("F7")
        for _ in range(1+len(read())):
            if any(row["focused"] and row["name"]==name for row in read()):
                return
            key("Tab")
        raise AssertionError((name,read()))

    desk.app("finder")
    find("Forward",enabled=False)
    focus("List")
    key("space")
    find("List",focused=True,checked=True)
    key("Escape","super+shift+n")
    fields=[r for r in read() if r["focused"]]
    assert len(fields)==1 and fields[0]["role"]=="entry",fields
    desk("type",text="privatevalue")
    assert "privatevalue" not in json.dumps(read()) and all(r["name"]!="List" for r in read())
    key("Escape")
    find("List")
    print("Finder disabled, selected, focus and private prompt passed.",flush=True)
    desk.app("calculator")
    focus("Add")
    key("space","Escape")
    find("Divide")
    desk.app("textedit")
    find("Writing Tools")
    desk("type",text="documentvalue")
    assert "documentvalue" not in json.dumps(read())
    print("Calculator and TextEdit passed.",flush=True)
    desk.app("settings")
    def search(name):
        key("super+f")
        desk("type",text=name)
        key("Return")
    search("Accessibility")
    find("Increase contrast",checked=False,role="toggle button")
    focus("Increase contrast")
    key("space")
    find("Increase contrast",checked=True,focused=True)
    key("Escape")
    search("Email")
    focus("Set Up Gmail…")
    key("space")
    desk("type",text="test@example.invalid")
    key("Return")
    find("Password",role="password text",focused=True)
    desk("type",text="sample")
    assert all(x not in json.dumps(read()) for x in ("sample","example.invalid","Set Up Gmail"))
    key("Escape")
    find("Set Up Gmail…")
    assert not (desk.home/".local/share/pacific-native/.test-controls").exists()
    assert "Traceback" not in desk.logs()
    print("Switch state, password privacy and modal dismissal passed.",flush=True)


for scale in (1,2):
    with NativeSandbox(native,width=1160*scale,height=760*scale,scale=scale,dark=scale==1,
                       settings={"reduceMotion":1,"aiNoWeekly":1},extra={"PACIFIC_TEST_ATSPI":"1"}) as session:
        test(session)
