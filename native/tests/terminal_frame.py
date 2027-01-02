"""python3 -IB native/tests/terminal_frame.py Desktop extracted/usr/lib/pacific-native [gpu]"""
from io import BytesIO
from pathlib import Path
from PIL import Image,ImageChops
import os,subprocess,sys,time

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

def wait(path):
    end=time.monotonic()+4
    while not path.exists():
        assert time.monotonic()<end,path.name
        time.sleep(.01)

def edge():
    # Exposed end of the last row and the lower border behind the second Terminal.
    png=subprocess.check_output(["grim","-g","153,714 70x32","-"],env=desk.env,timeout=5)
    return Image.open(BytesIO(png)).convert("RGB")

package=Path(sys.argv[2]).resolve()
os.environ["PATH"]=str(package/"windowserver")+os.pathsep+os.environ["PATH"]
gpu="gpu" in sys.argv[3:]
extra=dict(WLR_RENDERER="gles2",WLR_RENDER_DRM_DEVICE=str(next(Path("/dev/dri").glob("renderD*")))) if gpu else {}
with NativeSandbox(package,width=1440,height=900,samples=False,software=not gpu,extra=extra,
                   settings=dict(reduceMotion=1,aiNoWeekly=1,logoStill=1)) as desk:
    time.sleep(1)
    desk.app("terminal")
    time.sleep(.5)
    desk("drag",x=615,y=254,to_x=337,to_y=303,seconds=.6)
    program=desk.home/"draw.sh"
    program.write_text(r"""
printf '\e[?25l\e[2J\e[24;1H\e[38;5;69m%078d'
while [ ! -f start ]; do sleep .02; done
printf '\e[?2026h\e[24;1H\e[2K'
touch cleared
while [ ! -f finish ]; do sleep .02; done
printf '\e[24;1H\e[38;5;82m%078d\e[?2026l'
touch complete
sleep 4
""")
    desk("type",text="bash draw.sh")
    desk("key",keys="Return")
    time.sleep(.45)
    desk("key",keys="super+n")
    time.sleep(.8)
    before=edge()
    assert any(b>r+100 for r,g,b in before.get_flattened_data()),"Missing initial text"
    (desk.home/"start").touch()
    wait(desk.home/"cleared")
    # A foreground redraw must not expose a partial background update.
    desk("key",keys="a")
    time.sleep(.1)
    during=edge()
    assert not ImageChops.difference(before,during).getbbox(),"Bottom line flickered"
    (desk.home/"finish").touch()
    wait(desk.home/"complete")
    time.sleep(.15)
    after=edge()
    assert any(g>b+100 for r,g,b in after.get_flattened_data()),"Missing completed update"
    assert not ImageChops.difference(before,after).crop((0,24,70,32)).getbbox()
    print("Background Terminal kept its last row and border steady until the complete frame arrived.")
