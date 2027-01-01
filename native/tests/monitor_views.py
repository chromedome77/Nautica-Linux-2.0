"""python3 -IB native/tests/monitor_views.py Desktop /path/to/built/native /private/evidence"""
import json,plistlib,sys,time
from pathlib import Path
from PIL import Image
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3])
out.mkdir(parents=True,exist_ok=True)
frames={"S":(154,154),"M":(300,227),"L":(375,284)}
def wait(check):
    deadline=time.monotonic()+6
    while not check():
        assert time.monotonic()<deadline,check
        time.sleep(.08)

def run(scale,theme):
    prefs=dict(desktopWidgets="System Monitor,240,160|Notes,655,160,S",dock_hide=1,
               reduceMotion=1,logoStill=1,aiNoWeekly=1,desktop_icons=0,widgetTheme=theme)
    with NativeSandbox(Path(sys.argv[2]),width=900*scale,height=660*scale,scale=scale,
                       dark=scale==1,settings=prefs) as d:
        path=d.home/".local/share/pacific-native/Preferences/org.pacific.desktop.plist"
        def saved(size):
            if not path.exists():return False
            records=plistlib.loads(path.read_bytes())["values"]["desktopWidgets"].split("|")
            return sorted(records)==["Notes,655,160,S","System Monitor,240,160"+(","+size if size!="M" else "")]
        def app(name):
            wait(lambda:json.loads((d.run/"pacific-pilot/navigation").read_text())["app"]==name)
        def capture(size,name,hover=False):
            w,h=frames[size]
            if not hover:d("move",x=849,y=558)
            d("wait")
            area=[216,116 if hover else 136,w+48,h+68 if hover else h+48]
            d("look",area=area,path=str(out/f"{theme}-{name}.png"),cursor=False)
        def check_style():
            with Image.open(out/f"{theme}-compact.png") as compact:
                # Five points in on the diagonal is inside the 8 pt corner but outside the old 25 pt arc.
                def pixel(d):return compact.getpixel(((24+d)*scale,)*2)[:3]
                assert max(abs(a-b) for a,b in zip(pixel(5),pixel(11)))<8
            with Image.open(out/f"{theme}-stacked.png") as stacked:
                # The regular title spans about 82 points. The previous bold title was 139.
                xs=[x for y in range(34*scale,68*scale) for x in range(34*scale,210*scale)
                    if min(stacked.getpixel((x,y))[:3])>160]
                assert xs and 70*scale<=max(xs)-min(xs)<=100*scale
        def choose(current,new):
            x=240+frames[current][0]//2+16*("SML".index(new)-1)
            d("move",x=x,y=170)
            d("wait")
            capture(current,"hover-"+new,True)
            d("click",x=x,y=170)
            wait(lambda:saved(new))
        def details(x,y):
            d("click",x=x,y=y)
            app("activity")
            d("key",keys="super+w")
            app("desktop")
        d("move",x=809,y=510)
        time.sleep(4)
        capture("M","quad")
        choose("M","L")
        capture("L","stacked")
        details(340,417)
        choose("L","S")
        capture("S","compact")
        check_style()
        details(296,253)
        choose("S","M")
        capture("M","restored")
        details(340,366)
        assert saved("M") and "Traceback" not in d.logs(),d.logs()
        print(theme,scale,"all dot choices, saved layouts and Activity Monitor passed",flush=True)

if __name__=="__main__":
    for scale,theme in ((1,"Glass"),(2,"Standard"),(1,"Ink")):run(scale,theme)
