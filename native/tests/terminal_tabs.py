"""python3 -IB native/tests/terminal_tabs.py Desktop path/to/pacific-native [scale] [first-local-model]"""
from pathlib import Path
import json,os,shutil,subprocess,sys,tempfile,time
from PIL import Image

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

s=int(sys.argv[3]) if len(sys.argv)>3 else 1
settings=dict(reduceMotion=1,aiNoWeekly=1,logoStill=1,dock_hide=1)
# Centered 80×24 Terminal with a 34-point title and 30-point tab strip.
left,right,top,bottom=168,832,165,195

def click(x):desk("click",x=x*s,y=180*s)

def check(count,selected):
    desk("move",x=60,y=45)
    desk("wait",quiet=.25)
    path=desk.home/"tabs.png"
    subprocess.run(["grim",path],env=desk.env,check=True)
    with Image.open(path) as frame:
        pixel=frame.convert("RGB").getpixel
    width=right-left-34-352
    edges=[(left+width*i//count)*s for i in range(count+1)]
    y=bottom*s-1
    rule=pixel(((right-6)*s,y))
    accent=pixel(((edges[selected]+edges[selected+1])//2,y))
    assert accent!=rule
    for x in range((left+1)*s,(right-1)*s):
        color=accent if edges[selected]<=x<edges[selected+1] else rule
        assert pixel((x,y))==color,(count,selected,x,"gap")
        assert pixel((x,y-1))!=color and pixel((x,y+1))!=color,(x,"thick tab border")
        assert pixel((x,top*s-1))==rule and pixel((x,top*s-2))!=rule,(x,"title border")
    for x in edges[1:]:
        assert pixel((x-1,(top+8)*s))==pixel((x-3*s,(top+8)*s)),(x,"divider")

with tempfile.TemporaryDirectory() as tmp:
    project=Path(sys.argv[2]).resolve()
    if s>1:
        # Scaling only the outer Pilot output would resample a 1× Native framebuffer.
        copy=shutil.copytree(project,Path(tmp)/"native",symlinks=True)
        (copy/"labwc/autostart").write_text(f"/usr/bin/wlr-randr --output WL-1 --scale {s}\n")
        for name in ("assets","Packages"):
            (Path(tmp)/name).symlink_to(project.parent/name)
        project=copy
    with NativeSandbox(project,width=1000*s,height=690*s,dark=s==1,
                       settings=settings,samples=False,extra={"PACIFIC_TEST_CONTROLS":"1"}) as desk:
        controls=desk.home/".local/share/pacific-native/.test-controls"
        calls=desk.home/"calls"
        runtime=desk.home/".local/lib/pacific-native/runtime"
        (runtime/"bin").mkdir(parents=True)
        (runtime/"manifest.json").write_text(json.dumps({"glibc":os.confstr("CS_GNU_LIBC_VERSION")}))
        (runtime/"bin/bash").symlink_to("/usr/bin/bash")
        for name in ("codex","claude","systemctl","ollama"):
            f=runtime/"bin"/name
            f.write_text('#!/bin/bash\necho "${0##*/} $*" >> "$HOME/calls"\n')
            f.chmod(0o700)
        def until(condition):
            limit=time.monotonic()+6
            while not condition():
                assert time.monotonic()<limit,desk.logs(8)
                time.sleep(.05)
        def buttons():
            return {row["label"]:row["bounds"] for row in json.loads(controls.read_text())["nodes"]}
        def press(label):
            until(lambda:label in buttons())
            b=buttons()[label]
            desk("click",x=(b["x"]+b["w"]//2)*s,y=(b["y"]+b["h"]//2)*s)
        def key(chord):
            desk("key",keys=chord)
        def log():
            return calls.read_text().splitlines() if calls.exists() else []
        until(controls.exists)
        assert desk("wait",quiet=.65)["still"]
        desk.app("terminal")
        until(lambda:"Select Model" in buttons())
        check(1,0)
        click(815)
        key("super+t")
        check(3,2)
        click(301)
        check(3,1)
        click(274)
        check(2,1)
        key("super+w")
        check(1,0)
        desk("type",text="echo kept > original")
        for i,b in enumerate(("ChatGPT","Claude","Ollama Service"),1):
            for by_key in (False,True):
                n=len(log())
                if by_key:key("super+"+str(i))
                else:press(b)
                expected=[["codex "],["claude "],["systemctl is-active --quiet ollama.service","ollama list"]][i-1]
                until(lambda:len(log())>=n+len(expected))
                assert log()[n:]==expected,log()
                key("super+w")
                check(1,0)
        press("Select Model")
        until(lambda:not buttons())
        key("Escape")
        check(1,0)
        if len(sys.argv)>4:
            n=len(log())
            key("super+4")
            until(lambda:not buttons())
            desk("wait",quiet=.4)
            key("Down")
            key("Return")
            until(lambda:len(log())>=n+2)
            assert log()[n:]==["ollama show "+sys.argv[4],"ollama run "+sys.argv[4]],log()
            key("super+w")
            check(1,0)
        key("Return")
        until(lambda:(desk.home/"original").exists())
        assert (desk.home/"original").read_text()=="kept\n"
        desk("drag",x=(right-1)*s,y=355*s,to_x=509*s,to_y=355*s)
        press("AI")
        key("Escape")
        until(lambda:"AI" in buttons())
        assert "Traceback" not in desk.logs()
        print(f"Terminal borders, tabs, quick launches, draft preservation and narrow menu passed at {s}×.")
