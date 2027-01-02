"""python3 -IB native/tests/change_requests_window.py Desktop Native evidence

Asks Nautica AI for changes in a private desktop. The provider is a stand-in that works offline, the approval card, the
app service and the preferences are the real ones."""
import json,os,sys,time
from pathlib import Path
from PIL import Image
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

provider='''#!/usr/bin/python3
import sys
from pathlib import Path
asked=sys.stdin.read()
(Path.home()/"asked.txt").write_text(asked)
last=asked.rpartition("The new question:")[2][-200:]
answer="I can only explain this."
for word,line in (("dark",'{"setting":"dark","value":"1"}'),("online",'{"app":"mpv","permission":"network","value":"internet","duration":"always"}'),
                  ("account",'{"app":"mpv","permission":"access","value":"account"}'),("volume",'{"page":"sound"}'),("Dusk",'{"setting":"aiTheme","value":"Dusk"}'),("seconds",'{"setting":"clock_seconds","value":"1"}')):
    if word in last:answer="This is what you asked for.\\nNAUTICA_REQUEST "+line
Path(sys.argv[sys.argv.index("--output-last-message")+1]).write_text(answer)
'''
out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)
settings={"aiModel":"codex","aiPrivate":0,"aiNoFacts":0}
with NativeSandbox(Path(sys.argv[2]).resolve(),width=1120,height=800,dark=os.environ.get("DARK")=="1",settings=settings|json.loads(os.environ.get("SETTINGS","{}"))) as desk:
    stub=desk.home/".local/bin/codex"
    stub.parent.mkdir(parents=True,exist_ok=True)
    stub.write_text(provider)
    stub.chmod(0o700)
    def shot(name):
        path=out/(name+".png")
        desk("look",path=str(path),cursor=False)
        return Image.open(path).convert("RGB")
    def say(text,name):
        (desk.home/"asked.txt").unlink(missing_ok=True)
        desk("type",text=text)
        desk("key",keys="Return")
        for _ in range(80):
            if (desk.home/"asked.txt").exists():break
            time.sleep(.1)
        else:shot("stuck");raise AssertionError(desk.logs(25))
        time.sleep(1.2)
        return shot(name)
    time.sleep(1)
    desk("click",x=600,y=400)       # a nested window can lose the first keys after it opens
    time.sleep(.3)
    desk("key",keys="ctrl+space")
    time.sleep(.5)
    desk("type",text="Nautica AI")
    time.sleep(.7)
    desk("key",keys="Return")
    time.sleep(1)
    shot("open")
    time.sleep(.5)
    # A step is a question, or a place to click.
    for i,(step,name) in enumerate(json.loads(sys.argv[4])):
        if isinstance(step,str):say(step,f"{i}-{name}")
        else:
            desk("click",x=step[0],y=step[1])
            time.sleep(1.5)
            shot(f"{i}-{name}")
    for f in (desk.home/".local/share/pacific-native").rglob("*"):
        if f.is_file() and f.stat().st_size<20000 and b"mpv" in f.read_bytes():print(f.name,f.read_bytes()[:300])
    print(*[l for l in (desk.home/"asked.txt").read_text().splitlines() if l.startswith(("dark:","accent:","dock_size:","brightness:","stage:","network:","These names"))],sep="\n")
    print(desk.logs(12))
