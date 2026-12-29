"""python3 -IB native/tests/preference_editor.py Desktop Native evidence"""
import os, plistlib, sys, time
from pathlib import Path
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

root=Path(sys.argv[2])
out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)
os.environ["PACIFIC_PILOT_VIEW"]="0"
with NativeSandbox(root,width=1300,height=900,dark=True,settings={"reduceMotion":1}) as desk:
    def shot(name):
        time.sleep(.48)
        desk("look",path=str(out/(name+".png")),cursor=False)
    def click(x,y):
        desk("click",x=x,y=y)
        time.sleep(.32)
    def key(k):desk("key",keys=k)
    base=desk.home/".local/share/pacific-native/Preferences"
    def path(domain):return base/("org.pacific."+domain+".plist")
    def read(domain):return plistlib.loads(path(domain).read_bytes())["values"]
    def external(domain,k,v):
        p=path(domain)
        record=plistlib.loads(p.read_bytes())
        record["values"][k]=v
        temp=p.with_suffix(".next")
        temp.write_bytes(plistlib.dumps(record,fmt=plistlib.FMT_BINARY))
        temp.chmod(0o600)
        temp.replace(p)
        time.sleep(.55)
    time.sleep(3)
    book=plistlib.loads((Path(__file__).resolve().parents[1]/"PreferenceDefaults.plist").read_bytes())
    for d in book:
        assert path(d).is_file() and path(d).stat().st_mode&0o777==0o600,d
    print(len(book),"private domain plists present",flush=True)
    click(1129,16);click(1213,438);click(1030,278)
    assert read("network")["networkIdleSeconds"]==30
    click(1088,200);click(1030,277);click(899,442);shot("unlocked");click(1095,235)
    assert read("network")["networkIdleSeconds"]==30
    click(1088,200);click(1030,277);click(899,442);click(1088,200)
    assert read("network")["networkIdleSeconds"]==60 and read("network")["wifiScanSeconds"]==0
    click(1088,200);click(576,234);click(1088,200)
    assert read("network")["networkIdleSeconds"]==30
    click(308,514);click(1087,199);click(962,278);click(847,357);click(1088,198)
    assert read("launcher")["launcherColumns"]==3 and read("launcher")["spotlightStart"]==1
    key("super+space");shot("scope");key("Escape");click(38,320);shot("three");key("Escape")
    external("launcher","spotlightStart",3);key("super+space");shot("actions");key("Escape")
    click(302,473);click(1087,199);click(1099,279);click(1098,359);click(1087,198)
    assert read("compositor")["liveBlur"] is False
    click(310,533);click(1087,200);click(1025,441);click(1086,201)
    assert read("services")["reportSeconds"]==30
    click(303,453);click(1088,200);click(1030,278)
    external("network","networkIdleSeconds",120);click(1088,200)
    assert read("network")["networkIdleSeconds"]==120
    shot("conflict")
    assert "Traceback" not in desk.logs()
    print("Locked, discard, save, defaults, launcher, compositor, services and conflict checks passed")
