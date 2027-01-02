"""Isolated Hydra menu. Arguments: Desktop, packaged Native folder, evidence folder, scale."""
import json, os, socket, sys, time
from pathlib import Path
import numpy as np
from PIL import Image
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

project,out=map(Path,sys.argv[2:4])
scale=int(sys.argv[4])
out.mkdir(parents=True,exist_ok=True)
with NativeSandbox(project,1280*scale,800*scale,scale=scale,dark=scale==1,samples=False,
                   settings=dict(reduceMotion=1,aiNoWeekly=1,logoStill=1,dock_hide=1)) as desk:
    demo=desk.home/"Review"
    demo.mkdir()
    runtime=desk.home/".local/lib/pacific-native/runtime"
    (runtime/"bin").mkdir(parents=True,exist_ok=True)
    if not (runtime/"bin/bash").exists():
        (runtime/"bin/bash").symlink_to("/usr/bin/bash")
        (runtime/"manifest.json").write_text(json.dumps({"glibc":os.confstr("CS_GNU_LIBC_VERSION")}))
    def submit(task):
        channel=socket.socket(socket.AF_UNIX,socket.SOCK_SEQPACKET)
        channel.settimeout(8)
        channel.connect(str(next(desk.run.rglob("pacific-hydra-*/control"))))
        channel.send(json.dumps(dict(kind="command",task=task,folder=str(demo),edits=False)).encode())
        assert channel.recv(64)==b"open"
        return channel
    def photo(label):
        time.sleep(.5)
        path=out/f"{label}-{scale}.png"
        desk("look",path=str(path.resolve()),cursor=False)
        return np.asarray(Image.open(path).convert("RGB"))
    def key(k):
        desk("key",keys=k)
        time.sleep(.55)
    time.sleep(3)
    for code in [0,1]:
        with submit(f"echo Check {code}; exit {code}") as job:
            assert job.recv(64)==f"ended {code}".encode()
            while job.recv(4096):pass
    with submit("sleep 90 # Check the desktop layout and keep the active document open during review") as job:
        rgb=photo("bar")
        red=(rgb[:30*scale]==[229,72,77]).all(axis=2)
        y,x=np.where(red)
        assert len(x)>15
        def menu():
            desk("click",x=round(x.mean()/scale),y=15)
            time.sleep(.55)
            desk("move",x=10,y=700)
        menu()
        jobs=photo("jobs")
        # First Return toggles the finished section, leaving both the run and failure visible.
        key("Down");key("Down");key("Down");key("Return")
        menu()
        compact=photo("collapsed")
        def markers(image):
            crop=image[35*scale:355*scale]
            return [int((crop==color).all(axis=2).sum()) for color in ([10,122,255],[229,72,77],[52,168,83])]
        before,after=markers(jobs),markers(compact)
        assert min(before)>15 and min(after[:2])>15 and after[2]<before[2]-15,(before,after)
        key("Down");key("Down");key("Down");key("Return")
        menu()
        key("Down");key("Right")
        photo("actions")
        key("Up");key("Return")
        photo("stop")
        key("Return")
        time.sleep(.7)
        job.setblocking(False)
        try:job.recv(64)
        except BlockingIOError:pass
        else:raise AssertionError("Return should cancel the stop")
        job.settimeout(5)
        menu()
        key("Down");key("Right");key("Up");key("Return")
        def confirm(label):
            rgb=photo(label).astype(int)
            area=rgb[390*scale:480*scale,644*scale:754*scale]
            r,g,b=area.transpose(2,0,1)
            yy,xx=np.where((r-g>80)&(r-b>80))
            assert len(xx)>20,"missing destructive action"
            desk("click",x=695,y=390+round(yy.mean()/scale))
            time.sleep(.5)
        confirm("confirm")
        assert not job.recv(64),"stopped run should have disconnected"
    with submit("sleep 90 # Original run") as first:
        time.sleep(.5)
        menu()
        key("Up");key("Return")
        # A second run starts after the menu was opened. Stop All must leave it alone.
        with submit("sleep 90 # New run") as later:
            confirm("all")
            assert not first.recv(64)
            later.setblocking(False)
            try:later.recv(64)
            except BlockingIOError:pass
            else:raise AssertionError("Stop All interrupted a later run")
    assert "Traceback" not in desk.logs()
    print(f"Hydra menu at {scale}x passed. Cancel, stop one, and stop only the original runs.")
