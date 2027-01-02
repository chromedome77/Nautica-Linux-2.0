"""Run with Desktop, the Native installation and an evidence directory. Both agents are local stand-ins."""
import json, os,sys,time
from pathlib import Path
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox
out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)
settings=dict(reduceMotion=1,aiNoWeekly=1,logoStill=1,dock_hide=1)
with NativeSandbox(Path(sys.argv[2]),width=1500,height=900,settings=settings,samples=False) as desk:
    demo=desk.home/"demo"
    demo.mkdir()
    runtime=desk.home/".local/lib/pacific-native/runtime"
    (runtime/"bin").mkdir(parents=True,exist_ok=True)
    if not (runtime/"bin/bash").exists():
        (runtime/"bin/bash").symlink_to("/usr/bin/bash")
        (runtime/"manifest.json").write_text(json.dumps({"glibc":os.confstr("CS_GNU_LIBC_VERSION")}))
    for name,code in [('claude','echo "$*" > edit; echo \'{"type":"result","result":"I removed a duplicate build step."}\''),('codex','echo "$*" > check; cat >received; echo \'{"type":"item.completed","item":{"type":"agent_message","phase":"final_answer","text":"I disagree. The second step validates the archive."}}\'')]:
        script=runtime/'bin'/name
        script.write_text('#!/bin/bash\n'+code+'\n');script.chmod(0o700)
    def shot():
        time.sleep(.7)
        desk("look",path=str(out/'improve.png'),cursor=True)

    def click(x,y):
        desk("click",x=x,y=y);time.sleep(.5)
    time.sleep(3)
    desk.app("terminal");time.sleep(1)
    click(150,12);click(180,221);shot()
    click(416,243)
    desk('key',keys='ctrl+a');desk('type',text='~/demo');desk('key',keys='Return')
    for _ in range(80):
        if (demo/'received').exists() and (demo/'received').stat().st_size:break
        time.sleep(.1)
    assert '--sandbox read-only' in (demo/'check').read_text()
    time.sleep(1);shot()
    assert 'duplicate' in (demo/'received').read_text()
    assert 'acceptEdits' in (demo/'edit').read_text()
    print('handoff passed',flush=True)
    click(1158,348)
    time.sleep(.7)
    desk('key',keys='Return')
    time.sleep(.7)
    files=list(desk.home.rglob("Hydra Run *.md"))
    print("Markdown snapshots",len(files))
    assert len(files)==1
    log=files[0].read_text()
    assert "duplicate" in log and "I disagree" in log and "Received from Claude" in log and "Run complete" in log
    print('Markdown log saved, both excerpts and handoff verified')
