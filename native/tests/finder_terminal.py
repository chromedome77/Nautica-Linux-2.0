"""python3 -IB native/tests/finder_terminal.py Desktop Native/native [scale]"""
from pathlib import Path
import json,os,sys,time

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

def expect(app,overlay="none"):
    until=time.monotonic()+5
    while True:
        state=json.loads((desk.run/"pacific-pilot/navigation").read_bytes())
        if (state["app"],state["overlay"])==(app,overlay):return
        assert time.monotonic()<until,(app,overlay,state)
        time.sleep(.08)

def key(name):desk("key",keys=name)

def shell(x,y,row,folder):
    desk("click",x=x,y=y,button="right")
    expect("files","item")
    desk("click",x=x+77,y=y+17+22*row)
    expect("terminal")
    result=desk.home/"started-here"
    desk("type",text='pwd -P > "$HOME/started-here"')
    key("Return")
    until=time.monotonic()+4
    while not result.exists() or not result.stat().st_size:
        assert time.monotonic()<until,folder
        time.sleep(.08)
    assert Path(result.read_text().strip())==folder.resolve(),(result.read_text(),folder)
    result.unlink()
    key("super+w")
    desk("click",x=490,y=426)
    expect("files")

scale=int(sys.argv[3]) if len(sys.argv)>3 else 1
settings=dict(reduceMotion=1,aiNoWeekly=1,logoStill=1,titleBarTheme="Minimal",dock_hide=1)
with NativeSandbox(Path(sys.argv[2]).resolve(),width=1160*scale,height=760*scale,scale=scale,
                   dark=scale>1,settings=settings,samples=False) as desk:
    runtime=desk.home/".local/lib/pacific-native/runtime"
    (runtime/"bin").mkdir(parents=True,exist_ok=True)
    if not (runtime/"bin/bash").exists():
        (runtime/"bin/bash").symlink_to("/usr/bin/bash")
        (runtime/"manifest.json").write_text(json.dumps({"glibc":os.confstr("CS_GNU_LIBC_VERSION")}))
    docs=desk.home/".local/share/pacific-native/Documents"
    selected=docs/"Audit files"
    selected.mkdir(parents=True)
    desk.app("finder")
    key("super+shift+h")
    key("super+2")
    shell(490,426,0,desk.home)
    key("super+shift+o")
    key("super+r")
    desk("wait",seconds=2,quiet=.4)
    shell(401,185,2,selected)
    shell(490,360,0,docs)
    assert "Traceback" not in desk.logs()
    print(f"Home, selected folder and background opened directly in the expected directories at {scale}×.")
