"""Run in the Desktop checkout with the built bundle and an empty screenshot folder."""
import json
import os
from pathlib import Path
import sys
import time

root=Path(os.environ.get("PACIFIC_KIT",Path(__file__).resolve().parents[2]))
sys.path.insert(0,str(root))
os.environ["PACIFIC_PILOT_VIEW"]="0"
from pacificpilot.sandbox import Sandbox

app=Path(sys.argv[1]).resolve()/"Contents/MacOS/Nautica VM Manager"
dest=Path(sys.argv[2]).resolve()
dest.mkdir(mode=0o700)
for width,height,dark in [(1280,820,False),(808,666,True)]:
    with Sandbox(root,width=width,height=height,dark=dark,software=True) as desk:
        library=desk.home/".local/share/nautica-vm/machines"
        desk("launch",command=[str(app)])
        desk("wait",window="local.app.NauticaVMManager")
        deadline=time.monotonic()+10
        while not library.is_dir() and time.monotonic()<deadline:time.sleep(.1)
        desk("wait",quiet=.6)
        x,y=desk("front")["close_light"]
        def shot(name):
            desk("move",x=10,y=100)
            desk("wait",quiet=.3)
            desk("look",path=str(dest/name),area=[x-15,y-18,width-48 if dark else 1030,height-115],cursor=False)
        if not dark:shot("Overview.png")
        desk("key",keys="Down")
        desk("key",keys="Tab",times=2)
        desk("key",keys="Return")
        deadline=time.monotonic()+6
        while not list(library.glob("*/profile.json")) and time.monotonic()<deadline:time.sleep(.1)
        profile,=library.glob("*/profile.json")
        def settings():return json.loads(profile.read_bytes())
        assert settings()["kind"]=="backup" and settings()["cpus"]==8
        if dark:shot("Compact.png")
        # Dragging away from a setting must cancel the click.
        cx,cy=(710,402) if dark else (1054,481)
        desk("drag",x=cx,y=cy,to_x=cx,to_y=cy-64)
        desk("wait",quiet=.4)
        assert settings()["cpus"]==8
        desk("click",x=cx,y=cy)
        desk("wait",quiet=.5)
        assert settings()["cpus"]==2
        desk("key",keys="Up")
        desk("key",keys="super+o")
        desk("wait",quiet=.3)
        desk("key",keys="Escape")
        desk("wait",window="local.app.NauticaVMManager")
        assert desk("front")["close_light"]==[x,y]
        print(width,"keyboard, pointer, drag cancellation and return to library passed",flush=True)
