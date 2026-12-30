"""python3 -IB native/tests/terminal_tabs.py Desktop path/to/pacific-native [scale]"""
from pathlib import Path
import shutil,subprocess,sys,tempfile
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
    width=right-left-34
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
                       settings=settings,samples=False) as desk:
        desk.app("terminal")
        check(1,0)
        click(815)
        desk("key",keys="super+t")
        check(3,2)
        click(480)
        check(3,1)
        click(392)
        check(2,1)
        assert "Traceback" not in desk.logs()
        print(f"Terminal borders, new tab, selection and close passed at {s}×.")
