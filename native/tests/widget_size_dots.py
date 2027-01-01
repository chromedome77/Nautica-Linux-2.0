"""python3 -IB native/tests/widget_size_dots.py Desktop Native/native evidence"""
import plistlib,sys,time
from pathlib import Path
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox
out=Path(sys.argv[3]);out.mkdir(parents=True,exist_ok=True)
WIDTH=dict(S=154,M=320,L=388)       # Weather
def saved(d):
    values=plistlib.loads((d.home/".local/share/pacific-native/Preferences/org.pacific.desktop.plist").read_bytes())["values"]["desktopWidgets"]
    # A widget goes to the end of the list when it changes.
    first=next(e for e in values.split("|") if e.startswith("Weather,")).split(",")
    return int(first[1]),int(first[2]),first[3] if len(first)>3 else "M"
for dark,theme in ((True,"Standard"),(False,"Standard"),(False,"Color"),(True,"Ink")):
    prefs=dict(desktopWidgets="Weather,400,200,S|Calendar,900,200,S",dock_hide=1,reduceMotion=1,logoStill=1,aiNoWeekly=1,desktop_icons=0,widgetTheme=theme)
    with NativeSandbox(Path(sys.argv[2]),1280,700,dark=dark,settings=prefs) as d:
        time.sleep(.8)
        x,y,size=400,200,"S"
        for index,new in ((1,"M"),(2,"L"),(1,"M"),(0,"S")):
            d("move",x=x+30,y=y+22);time.sleep(.2)
            d("look",path=str(out/f"{theme}-{'dark' if dark else 'light'}-{size}-to-{new}.png"),cursor=False)
            d("click",x=x+WIDTH[size]//2-16+16*index,y=y+10)
            until=time.monotonic()+4
            while True:
                try:
                    x,y,size=saved(d)
                    if size==new:break
                except (OSError,StopIteration,KeyError,plistlib.InvalidFileException):pass
                assert time.monotonic()<until,(theme,dark,new,size);time.sleep(.05)
            d("move",x=1100,y=600);time.sleep(.2)
        assert (x,y)==(400,200) and "Traceback" not in d.logs(),d.logs()
        print(theme,"dark" if dark else "light","S, M, L, M, S by their dots passed.")
