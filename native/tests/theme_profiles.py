"""python3 -IB native/tests/theme_profiles.py ROOT [RENDERER]

Runs on the private compositor and temporary home from drag_preview.py.
ROOT must include the updated preference catalog and the Ink widget option.
"""
import array
import copy
import json
import os
from pathlib import Path
import plistlib
import re
import socket
import struct
import sys
import time

sys.path.insert(0,str(Path(__file__).resolve().parent))
from drag_preview import trial


def exercise(data,info,sock,send,point,move):
    def bind(obj,iface):
        index=int(re.search("interface: '"+iface+r"'.*name:\s*(\d+)",info)[1])
        name=iface.encode()+b"\0"
        send(2,0,index,len(name),name.ljust((len(name)+3)//4*4,b"\0"),1,obj)
    bind(5,"zwp_virtual_keyboard_manager_v1")
    bind(6,"wl_seat")
    send(5,0,6,7)
    layout=b'''xkb_keymap {
        xkb_keycodes { include "evdev+aliases(qwerty)" };
        xkb_types { include "complete" };
        xkb_compat { include "complete" };
        xkb_symbols { include "pc+us+inet(evdev)" };
    };\0'''
    with os.fdopen(os.memfd_create("layout"),"wb") as fd:
        fd.write(layout)
        fd.seek(0)
        sock.sendmsg([struct.pack("=IIII",7,16<<16,1,len(layout))],
                     [(socket.SOL_SOCKET,socket.SCM_RIGHTS,array.array("i",[fd.fileno()]))])
    send(7,2,0,0,0,0)
    time.sleep(.25)

    def key(code):
        for state in (1,0):
            send(7,1,int(time.monotonic()*1000)&0xffffffff,code,state)
            time.sleep(.045)
        time.sleep(.24)

    def click(x,y):
        move(x,y)
        time.sleep(.15)
        point(2,272,1)
        time.sleep(.08)
        point(2,272,0)
        time.sleep(.36)

    def open_library():
        for _ in range(30):
            for node in json.loads((data/".test-controls").read_bytes())["nodes"]:
                if node["label"]=="Themes…":
                    b=node["bounds"]
                    click(b["x"]+b["w"]//2,b["y"]+b["h"]//2)
                    return
            time.sleep(.06)
        raise AssertionError("Theme button not found")

    def read(domain):
        path=data/"Preferences"/("org.pacific."+domain+".plist")
        return plistlib.loads(path.read_bytes())["values"]

    click(1620,1102)  # Appearance in the default 4K Settings window
    open_library()
    key(31)  # S, then Return to accept the proposed name
    key(28)
    record=read("desktop-themes")
    assert list(record)==["My Desktop"]
    fields=record["My Desktop"]["appearance"]
    assert fields["accent"]=="purple" and fields["widgetTheme"]=="Ink"
    assert not set(fields)&{"loginApps","tintedDrag","reduceMotion","aiModel","contrast","clock_day"}
    key(1)
    fields.update(accent="green",terminalFont="21",widgetTheme="Glass",systemFont="Noto Serif",
                  dock_size="60",paper="#517284")
    record["Invalid"]=copy.deepcopy(record["My Desktop"])
    record["Invalid"]["appearance"]["loginApps"]="terminal"
    record["Future"]=copy.deepcopy(record["My Desktop"])
    record["Future"]["version"]=2
    path=data/"Preferences/org.pacific.desktop-themes.plist"
    path.write_bytes(plistlib.dumps({"version":1,"values":record}))
    path.chmod(0o600)
    open_library()
    key(15)  # visit Bar Themes and return
    key(15)
    key(108)  # Down selects first valid theme
    key(5)    # 4 excludes Widgets, Spotlight and Terminal
    key(28)
    time.sleep(.55)
    assert read("appearance")["accent"]=="green"
    assert read("input")["terminalFont"]==16 and read("appearance")["widgetTheme"]=="Ink"
    assert int(read("dock")["dock_size"])==60
    assert read("appearance")["paper"]=="#517284"
    open_library()
    key(108)  # Previous
    key(28)
    time.sleep(.55)
    assert read("appearance")["accent"]=="purple"
    open_library()
    key(108)
    key(108)
    key(28)
    time.sleep(.55)
    assert read("input")["terminalFont"]==21
    assert read("appearance")["widgetTheme"]=="Glass"
    assert read("appearance")["systemFont"]=="Noto Serif"
    assert read("windowmanager")["tintedDrag"] is True
    assert read("services")["loginApps"]==["settings"]
    print("Saved theme, partial application, previous look, full application and protected settings passed.")


trial("blue",exercise=exercise,extra_settings="accent\tpurple\nwidgetTheme\tInk\nterminalFont\t16\n")
