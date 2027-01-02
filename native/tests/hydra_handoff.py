"""Run with Desktop, the Native installation and an evidence directory. Both agents are local stand-ins."""
import json, os,sys,time
from pathlib import Path
from PIL import Image
import numpy as np
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox
out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)
saved=dict(nodes=[dict(job=dict(kind="claude",task="Review this project with a helper",folder="~/demo",edits=False,alone=True),x=80,y=60,w=480,h=260)],wires=[])
settings=dict(reduceMotion=1,aiNoWeekly=1,logoStill=1,dock_hide=1,terminalNodes=json.dumps(saved,separators=(",",":")))
with NativeSandbox(Path(sys.argv[2]),width=1500,height=900,settings=settings,samples=False) as desk:
    demo=desk.home/"demo"
    demo.mkdir()
    runtime=desk.home/".local/lib/pacific-native/runtime"
    (runtime/"bin").mkdir(parents=True,exist_ok=True)
    if not (runtime/"bin/bash").exists():
        (runtime/"bin/bash").symlink_to("/usr/bin/bash")
        (runtime/"manifest.json").write_text(json.dumps({"glibc":os.confstr("CS_GNU_LIBC_VERSION")}))
    for name,code in [('claude','touch lead; while [ ! -e ready ];do sleep .1;done; echo "OPEN CODEX: Check colors."'),('codex','echo $$ > helper; exec sleep 90')]:
        script=runtime/'bin'/name
        script.write_text('#!/bin/bash\n'+code+'\n')
        script.chmod(0o700)
    def shot(name):
        path=out/(name+'.png')
        time.sleep(.6)
        desk("look",path=str(path),cursor=False)
        return np.asarray(Image.open(path).convert("RGB"))
    def click(x,y):
        desk("click",x=x,y=y);time.sleep(.65)
    def wait(name):
        for _ in range(60):
            if (demo/name).exists():return
            time.sleep(.1)
        shot('failure')
        raise AssertionError(name)
    time.sleep(3)
    desk.app("terminal");time.sleep(1)
    click(150,12);click(180,199);click(430,425);click(494,109)
    wait('lead')
    rgb=shot('lead')
    _,xs=np.where((rgb[:30]==[10,122,255]).all(axis=2))
    click(round(xs.mean()),15)
    desk('move',x=10,y=720)
    for k in ('Down','Right','Up','Return'):
        desk("key",keys=k);time.sleep(.2)
    rgb=shot('lead-stop')
    (demo/'ready').touch()
    wait('helper')
    pid=int((demo/'helper').read_text())
    os.kill(pid,0)
    r,g,b=rgb[390:570,754:864].astype(int).transpose(2,0,1)
    ys,xs=np.where((r-g>80)&(r-b>80))
    assert len(ys)>20
    click(805,390+round(ys.mean()))
    for _ in range(40):
        if not Path(f"/proc/{pid}").exists():break
        time.sleep(.1)
    else:raise AssertionError('run survived confirmation during lead to helper handoff')
    shot("lead-end")
    print("Stopped the original run even after the lead handed off to a helper.")
