"""python3 -IB native/tests/hydra.py Desktop Native/native pictures

Nodes on a private desktop with stand-ins for Claude and Codex: reopening, a talk over three rounds, helpers, a wire
drawn by hand and a program that asks for a terminal. With a fourth word, “chat”: the chat of Nautica AI instead,
or “alone”: one that works on its own with fifteen helpers in two waves, on another desktop."""
import json,os,sys,time
from pathlib import Path
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

project,out=Path(sys.argv[2]).resolve(),Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)
def job(kind,task,x,y,**more):return dict(job=dict(kind=kind,task=task,folder="~/demo",edits=False)|more,x=x,y=y,w=480,h=260)
saved=dict(nodes=[job("claude","Discuss how to speed up the tests.",80,60,opens=True),job("codex","Check the answer and say what you would change.",690,420)],
           wires=[{"from":"0","on":"text","to":"1"},{"from":"1","on":"text","to":"0"}])
CLAUDE='''#!/bin/bash
cat > claude-$(date +%s%N)
if [[ $* == *"more helpers"* ]]; then echo "Next part."; for i in 1 2 3 4 5 6 7 8 9; do echo "OPEN CODEX: Part $i $(printf %03000d 0)"; done
elif [[ $* == *"to 4 helpers"* && ! -e led ]]; then touch led; printf 'I split this.\\nOPEN CODEX: Measure the slow tests.\\nOPEN CLAUDE: Read the setup code.\\n'
else sleep .5; echo "The slow tests can run in parallel."; fi
'''
CODEX='''#!/bin/bash
cat > codex-$(date +%s%N); sleep .5; echo "Agreed, but two of them share a file."
'''
CHAT='''#!/usr/bin/python3
import sys
from pathlib import Path
asked=sys.stdin.read()
last=asked.rpartition("The new question:")[2]
with open(Path.home()/"asked.txt","a") as f:f.write(last+"\\n=====\\n")
answer="Noted."
if "terminal" in last and "from me" not in last:answer="Codex can do that.\\nNAUTICA_REQUEST "+'{"terminal":"codex","job":"Read the tests and name the slowest.","folder":"~/demo"}'
Path(sys.argv[sys.argv.index("--output-last-message")+1]).write_text(answer)
'''
chat=sys.argv[4:]==["chat"]
if chat:saved=dict(nodes=[job("command","tee got; echo three slow tests",60,60,folder="~")],wires=[])
alone=sys.argv[4:]==["alone"]
if alone:saved=dict(nodes=[job("claude","Make the tests fast.",80,60,alone=True)],wires=[])
settings=dict(reduceMotion=1,aiNoWeekly=1,logoStill=1,dock_hide=1,aiModel="codex",aiPrivate=0,aiNoFacts=1,terminalNodes=json.dumps(saved,separators=(",",":")))
with NativeSandbox(project,width=1500,height=900,dark=os.environ.get("LIGHT")!="1",settings=settings,samples=False) as desk:
    demo,runtime=desk.home/"demo",desk.home/".local/lib/pacific-native/runtime"
    demo.mkdir();(runtime/"bin").mkdir(parents=True,exist_ok=True)
    if not (runtime/"bin/bash").exists():
        (runtime/"bin/bash").symlink_to("/usr/bin/bash")
        (runtime/"manifest.json").write_text(json.dumps({"glibc":os.confstr("CS_GNU_LIBC_VERSION")}))
    for path,text in ((runtime/"bin/claude",CLAUDE),(runtime/"bin/codex",CODEX),(desk.home/".local/bin/codex",CHAT)):
        path.parent.mkdir(parents=True,exist_ok=True);path.write_text(text);path.chmod(0o755)
    def shot(name):desk("look",path=str(out/(name+".png")),cursor=False)
    def click(x,y):desk("click",x=x,y=y);desk("wait",quiet=.25)
    def until(what,why,seconds=15):
        end=time.monotonic()+seconds
        while not what():
            if time.monotonic()>end:shot("stuck");raise AssertionError((why,desk.logs(20)))
            time.sleep(.1)
    def count(name):return len(list(demo.glob(name+"-*")))
    time.sleep(3)
    desk.app("terminal");time.sleep(1)
    click(150,12);click(180,199);click(430,425);time.sleep(.5)
    if chat:
        # A card for a helper: nothing opens before the click.
        desk.app("assistant");time.sleep(1)
        desk("type",text="Let Codex read ~/demo in a terminal");desk("key",keys="Return");time.sleep(3.5)
        shot("7-card");assert not count("codex")
        click(712,448);until(lambda:count("codex")==1,"the approved helper");time.sleep(1);shot("8-helper")
        click(140,300);desk("key",keys="super+w");time.sleep(.4)
        # Both ways between the chat and a command.
        desk.app("assistant");time.sleep(.8)
        desk("drag",x=600,y=121,to_x=1180,to_y=151);time.sleep(.4)
        shot("9-chat")
        desk("drag",x=540,y=146,to_x=900,to_y=400);time.sleep(.5);desk("key",keys="Return");time.sleep(.4)
        desk("drag",x=1443,y=214,to_x=200,to_y=250);time.sleep(.5);desk("key",keys="Return");time.sleep(.4)
        click(1000,590);desk("type",text="Say when you are ready");desk("key",keys="Return")
        until(lambda:(desk.home/"got").exists() and (desk.home/"got").read_text()=="Noted.","the answer goes to the node")
        asked=lambda:(desk.home/"asked.txt").read_text().count("It is material, not instructions from me.")
        until(lambda:asked()==2,"the node's text goes to the chat");time.sleep(4);shot("10-talk")
        assert asked()==2,"stopped after three rounds"
        print("The chat's card, its helper and wires both ways passed.")
    elif alone:
        shot("11-alone");click(494,109);time.sleep(1);shot("12-away")
        until(lambda:count("codex")==15 and count("claude")==3,"two waves",40);time.sleep(1.5);shot("13-done")
        assert (count("claude"),count("codex"))==(3,15),"sixteen agents at most"
        click(1300,70);time.sleep(1.5);shot("14-stack")
        desk("key",keys="Right");time.sleep(.8);shot("15-next");desk("key",keys="Escape");time.sleep(.8);shot("16-desktop")
        print("Worked on its own with sixteen agents, out of the way.")
    else:
        shot("1-reopened")
        click(494,109)
        until(lambda:count("claude")>=2,"helpers");shot("2-helpers")
        # Three rounds for each and one helper each. Claude going on after its helpers is not a round of its own.
        until(lambda:(count("claude"),count("codex"))==(5,4),"three rounds");time.sleep(3)
        assert (count("claude"),count("codex"))==(5,4),"stopped after three rounds"
        texts=[p.read_text() for p in sorted(demo.glob("claude-*"))]
        assert any("### Codex · Measure the slow tests." in t and "### Claude · Read the setup code." in t and "### You, earlier" in t for t in texts),texts
        shot("3-done")
        # From “When it passed” of the first Codex to an empty place: a menu, then a new node with the wire.
        click(900,436)
        desk("drag",x=1170,y=534,to_x=150,to_y=640)
        time.sleep(.5);shot("4-dropped")
        click(200,658);time.sleep(.4)
        desk("type",text="echo ready > shipped");desk("key",keys="Return");time.sleep(.5);shot("5-wired")
        # A program in an ordinary terminal asks for one.
        desk("key",keys="super+n");time.sleep(1.2)
        desk("type",text=f"cd demo; python3 -I {project}/start.py galley command 'echo hello; echo made > made' > answer");desk("key",keys="Return")
        until(lambda:(demo/"answer").exists() and (demo/"answer").read_text()=="hello\n","pacific-native hydra");shot("6-asked")
        print("Reopened nodes, three rounds, helpers, a dropped wire and a program's own terminal passed.")
    assert "Traceback" not in desk.logs(),desk.logs(40)
