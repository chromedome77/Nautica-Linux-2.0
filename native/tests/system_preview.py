"""Private Pilot only. Supply deterministic hardware without touching real devices."""
from pathlib import Path
import os
import shutil
import sys
if os.environ.get("PACIFIC_TEST") != "1" or not str(Path.home()).startswith("/tmp/pacific-pilot-"):
    raise SystemExit("Run inside a disposable Pilot desktop.")
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import start
import system_service as s
import hardware_service as h

modes=((1920,1080,60.,True),(1920,1080,75.,False),(1600,900,60.,False),(1280,720,60.,False),(1024,768,60.,False))
outputs=tuple(s.Screen(n,t,inch,modes,0,1.0,"normal",i*1920,0)
              for i,(n,t,inch) in enumerate([("DP-1","LG FULL HD (2)",27),("eDP-1","Built-in Display",14),("DP-2","LG FULL HD (1)",27)]))
s.screens=lambda:outputs
def fake_configure(before, after):
    global outputs
    outputs=after
    print("Preview modes", [item.current for item in outputs],flush=True)
    return True
s.configure=fake_configure
h.devices=lambda pane: {
    "bluetooth":[h.Device("adapter","test","Bluetooth",True),h.Device("paired","test","Headphones",False)],
    "sound":[h.Device("sink","test","Built-in Speakers",True,62),h.Device("source","test","Microphone",True,45)],
    "energy":[h.Device("power","test","Balanced",True)]}.get(pane,[])
dest=Path.home()/".local/share/pacific-native/Downloads"
dest.mkdir(mode=0o700,parents=True,exist_ok=True)
dest.parent.chmod(0o700)
assets=Path(__file__).resolve().parents[2]/"assets"
cosmic=Path("/usr/share/backgrounds/cosmic")
for name,src in [("Coastal morning.png",assets/"Pacific.png"),("Evergreen.png",cosmic/"system76-mirror-grove-dark.png"),
                 ("Lagoon and ocean.jpg",cosmic/"phytoplankton_bloom_nasa_oli2_20240121.jpg"),
                 ("Night sky.jpg",cosmic/"webb-inspired-wallpaper-system76.jpg"),("Sahara.png",cosmic/"system76-dunes.png")]:
    if src.exists():
        shutil.copyfile(src,dest/name)
if "--fan" in sys.argv:
    sys.argv.remove("--fan")
    for i in range(3):
        (dest/("Travel Photos "+str(2023+i))).mkdir(exist_ok=True)
    for i in range(5):
        (dest/("Weekend trip notes and itinerary "+str(i)+".txt")).write_text("Travel plans\n")
    (dest.parent/"Preferences.txt").write_text("stack\tFan\n")
if "--small" in sys.argv:
    sys.argv.remove("--small")
    original=start.native_command
    # Set the nested output only in the disposable compositor.
    helper=dest.parent/"preview-size.py"
    helper.write_text("""import os,subprocess
randr="/usr/bin/wlr-randr"
name=subprocess.check_output([randr],text=True).split()[0]
subprocess.run([randr,"--output",name,"--custom-mode","1024x600"],check=True)
os.execv("/usr/bin/python3",["/usr/bin/python3","-I","/opt/pacific-native/broker.py"])
""")
    def sized(*args):
        cmd=original(*args)
        cmd[-1]="/usr/bin/python3 -I /run/native-data/preview-size.py"
        return cmd
    start.native_command=sized
sys.exit(start.main())
