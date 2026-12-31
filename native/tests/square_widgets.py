import sys,json,time
from pathlib import Path
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox
out=Path(sys.argv[3]);out.mkdir(exist_ok=True)
items="Wi-Fi|Bluetooth|Focus|Stage Manager|Display|Sound|Now Playing|Accessibility Shortcuts|Battery|Fast User Switching|Clock|Spotlight|VPN|Weather|Calendar|Reminders|System Monitor|Storage|Notes".split("|")
layout="|".join(f"{name},{75+168*(i%7)},{70+168*(i//7)},S" for i,name in enumerate(items))
for mode in ("Color","Glass","Ink"):
    prefs=dict(desktopWidgets=layout,dock_hide=1,reduceMotion=1,logoStill=1,aiNoWeekly=1,desktop_icons=0,widgetTheme=mode,spotlightTheme="Glass",reduceTransparency=int(mode=="Glass"))
    with NativeSandbox(Path(sys.argv[2]),1280,700,dark=mode=="Glass",settings=prefs) as d:
        time.sleep(.8)
        d("move",x=1100,y=600);d("wait");d("look",path=str(out/(mode+".png")),cursor=False)
        d("click",x=792,y=300);time.sleep(.65)
        assert json.loads((d.run/"pacific-pilot/navigation").read_bytes())['overlay']=="spotlight"
        d("key",keys="Escape")
        assert "Traceback" not in d.logs() and "Pacific-Native is running." in d.logs(),d.logs()
        print(mode,len(items),"squares and Spotlight shortcut passed.")
