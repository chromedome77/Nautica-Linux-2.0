"""Run with Desktop checkout, built Native folder, output directory and scale(s). Uses only a disposable guest and a synthetic reply."""
import sys,time,json
from pathlib import Path
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox
native=Path(sys.argv[2]);root=Path(sys.argv[3]);root.mkdir(exist_ok=True)
def run(d,s):
    def key(k): d("key",keys=k)
    def typein(k):d("type",text=k)
    data=d.home/".local/share/pacific-native"
    fake=d.home/".local/bin/codex"
    fake.parent.mkdir(mode=0o700,parents=True,exist_ok=True)
    fake.write_text("""#!/usr/bin/python3 -I
import sys,json
from pathlib import Path
args=sys.argv
assert "--sandbox" in args and "read-only" in args
assert "--image" in args and Path(args[args.index("--image")+1]).read_bytes().startswith(bytes.fromhex("ffd8"))
q=sys.stdin.read()
assert "Align the actions" in q
if "follow up" in q:assert "Even edges" in q
with (Path.home()/"sent").open("a") as f: print(args.count("--image"),file=f)
print(json.dumps(dict(difficulty="Moderate",low=30,high=60,answer="Even edges would make the toolbar easier to scan. Keep a 16 pt inset on both sides and align both actions. Allow extra time if the toolbar is shared. Check the smallest window and keyboard focus.",elements=[dict(kind=k,text=t,x=x,y=y,w=w,h=h) for k,t,x,y,w,h in [("card","",6,8,988,980),("title","Network",28,65,350,145),("button","Firewall",521,65,158,145),("primary","Traffic Monitor",700,65,270,145),("line","",24,274,954,6),("title","Wi-Fi",28,345,255,130),("detail","Connected",28,492,335,95),("label","Local address",434,345,215,125),("detail","Automatic",434,492,235,98),("label","Gateway",745,345,208,125),("detail","Automatic",745,492,208,98)]])))
""")
    fake.chmod(0o700)
    def snap():return json.loads((data/".test-controls").read_text())['nodes']
    def shot(name):
        time.sleep(.5)
        d("look",path=str(root/(str(s)+name+".png")),cursor=False)
        (root/(str(s)+name+".json")).write_text(json.dumps(snap()))
    def find(name):
        end=time.monotonic()+8
        while time.monotonic()<end:
            for i in snap():
                if name==i['label']:return i['bounds']
            time.sleep(.08)
        shot("failure")
        raise RuntimeError(name,[i['label'] for i in snap()][-22:])
    def click(name):
        b=find(name);d('click',x=b['x']+b['w']//2,y=b['y']+b['h']//2)
        time.sleep(.32)
    def area():
        d('drag',x=392 if s==1 else 260,y=86 if s==1 else 34,to_x=1018 if s==1 else 786,to_y=374)
        time.sleep(2)
    time.sleep(.65)
    key("super+space");typein(":s network");key("Return");time.sleep(.6)
    shot("net")
    key("super+space");typein("UI Fix");key("Return");shot("first")
    click("Select Area…");shot("picker");key("Escape");find("Open Image…")
    click("Select Area…");area();shot("picked")
    find("Capture After…")
    click("Macro")
    typein("Align the actions and reduce the top padding.")
    shot("draft");click("Ask Codex…");shot("confirm");key("Escape")
    assert not (d.home/"sent").exists()
    click("Ask Codex…");click("Send");find("AI sketch");shot("sketch")
    click("Capture After…");area();shot("comparison");find("Compare");d("drag",x=430,y=442,to_x=584,to_y=442);shot("split")
    click("Zoom");find("Fit")
    d("drag",x=345,y=407,to_x=392,to_y=455);shot("zoom")
    click("Fit");click("Before");shot("before")
    typein("follow up on this pair")
    click("Ask Codex…");click("Send");time.sleep(.6)
    assert (d.home/"sent").read_text().splitlines()==["1","2"]
    shot("answered")
    print('Capture pair OK',s, [x.name for x in (data/"Screenshots").glob("*.png")],flush=True)
for s in map(int,sys.argv[4:] or ["1"]):
    with NativeSandbox(native,width=(1120 if s==1 else 800)*s,height=(800 if s==1 else 650)*s,scale=s,dark=s==2,settings={'loginApps':'settings','reduceMotion':1,'logoStill':1,'aiNoWeekly':1},extra={'PACIFIC_TEST_CONTROLS':'1'}) as desk:
        try:run(desk,s)
        finally:
            logs=desk.logs()
            (root/(str(s)+"logs.txt")).write_text(logs)
            assert 'Traceback' not in logs,logs[-450:]
