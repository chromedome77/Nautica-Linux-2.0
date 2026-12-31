"""python3 -IB native/tests/terminal_paste.py Desktop path/to/pacific-native"""
import json, os, shlex, sys, time
from pathlib import Path

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

# Capture what reaches a foreground CLI, including escape sequences and unwanted Return.
probe=r'''#!/usr/bin/python3 -IB
import os, termios, tty
from pathlib import Path
old=termios.tcgetattr(0)
try:
    tty.setraw(0)
    os.write(1,b'\033[?2004hClipboard fixture\r\n')
    with (Path.home()/'keys').open('wb',buffering=0) as sink:
        while chunk:=os.read(0,4096):
            if chunk==b'\x03':break
            sink.write(chunk)
finally:
    os.write(1,b'\033[?2004l')
    termios.tcsetattr(0,termios.TCSANOW,old)
'''

def wait_for(condition):
    end=time.monotonic()+4
    while not condition():
        assert time.monotonic()<end, log.read_bytes()[:180] if log.exists() else 'no foreground CLI'
        time.sleep(.04)

def key(keys):
    desk("key",keys=keys)

def start(command):
    desk("type",text=command)
    key("Return")
    wait_for(log.exists)

with NativeSandbox(sys.argv[2],width=1040,height=720,settings=dict(reduceMotion=1,aiNoWeekly=1),samples=False) as desk:
    runtime=desk.home/".local/lib/pacific-native/runtime"
    (runtime/"bin").mkdir(parents=True)
    (runtime/"manifest.json").write_text(json.dumps({"glibc":os.confstr("CS_GNU_LIBC_VERSION")}))
    (runtime/"bin/bash").symlink_to("/usr/bin/bash")
    for name in ("codex","other"):
        program=runtime/"bin"/name
        program.write_text(probe)
        program.chmod(0o700)
    log=desk.home/"keys"
    desk("wait",seconds=1)
    desk("move",x=38,y=314)
    desk("wait",seconds=.25)
    desk("click",x=38,y=314)
    desk("wait",seconds=.5)
    start("codex")
    desk("wait",seconds=.3)
    desk("drag",x=234,y=253,to_x=392,to_y=253)
    key("ctrl+shift+c")
    desk("wait",seconds=.3)
    for chord in ("alt+v","ctrl+alt+v","ctrl+v"):
        key(chord)
    wait_for(lambda:b'\033[201~' in log.read_bytes())
    text=log.read_bytes()
    assert text.startswith(b'\033[200~') and b'Clipboard fixture' in text and text.count(b'\033[201~')==1,text
    key("ctrl+super+shift+3")
    folder=desk.home/".local/share/pacific-native/Clipboard"
    wait_for(lambda:any(folder.glob("*.png")))
    desk("wait",seconds=.3)
    picture,=folder.glob("*.png")
    assert picture.read_bytes().startswith(b'\x89PNG')
    for i,chord in enumerate(("alt+v","ctrl+alt+v","ctrl+v","ctrl+shift+v","super+v"),1):
        key(chord)
        wait_for(lambda:log.read_bytes().count(b'\033[201~')>=i+1)
        paths=log.read_bytes()[len(text):].split(b'\033[201~')
        assert len(paths)==i+1 and not paths[-1],paths
        assert paths[-2].startswith(b'\033[200~') and shlex.split(paths[-2][6:].decode())==[str(picture)],paths
    key("ctrl+c")
    desk("wait",seconds=.2)
    log.unlink()
    start("other")
    for chord in ("ctrl+v","alt+v","ctrl+alt+v"):
        key(chord)
    wait_for(lambda:log.stat().st_size>=5)
    assert log.read_bytes()==b'\x16\x1bv\x1b\x16',log.read_bytes()
    key("ctrl+c")
    assert "Traceback" not in desk.logs(),desk.logs()
    print("Codex image-only and text paste, five screenshot shortcuts and non-Codex key handling passed.")
