"""python3 -IB native/tests/desktop_response.py Desktop Native/native > results.json"""
import hashlib,json,math,re,statistics,sys,tempfile,time
from pathlib import Path
from PIL import Image
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

native=Path(sys.argv[2]).resolve()
build=native.parent/"Packages/native-build"
def trial():
    with tempfile.TemporaryDirectory() as folder:
        path=Path(folder)
        for name in ("Swift","broker.py","naut.py","host"):(path/name).symlink_to(native/name)
        for name in ("icons","PacificNative"):(path/name).symlink_to(build/name)
        (path/"start.py").symlink_to(native/"tests/profile.py")
        with NativeSandbox(path,width=1280,height=840,dark=False,settings=dict(
            loginApps="settings",logoStill=1,titleBarTheme="GrayAcrylic",aiNoWeekly=1,do_not_disturb=1)) as desk:
            def logs():return (desk.folder/"desktop.log").read_text(errors="replace")
            def stamp(prefix):return float(re.search("^"+prefix+r" ([0-9.]+)$",logs(),re.M)[1])
            def samples():return [float(t) for t in re.findall(r"^input to submit ([0-9.]+)$",logs(),re.M)]
            def switches(x,ys):
                values=[]
                for y in ys*5:
                    before=len(samples())
                    desk("click",x=x,y=y)
                    after=samples()[before:]
                    assert len(after)==1,(x,y,after)
                    # Read back after the timed interval. Require selection at the new row alone.
                    shot=path/"sidebar.png"
                    desk("look",path=str(shot),cursor=False,area=[x-2,min(ys)-2,4,max(ys)-min(ys)+4])
                    with Image.open(shot) as image:
                        for row in ys:
                            r,g,b=image.getpixel((2,row-min(ys)+2))[:3]
                            assert (b>r+25)==(row==y),(x,y,row,r,g,b)
                    values.append(after[0])
                return values
            result=dict(first_frame_ms=round(stamp("first frame")-stamp("launch"),3),
                renderer=re.search(r"^Swift shell · (.*)$",logs(),re.M)[1])
            result["settings"]=switches(439,[512,540])
            desk("key",keys="super+space")
            time.sleep(.35)
            desk("type",text="Calculator")
            desk("key",keys="Return")
            time.sleep(.65)
            desk("key",keys="super+5")
            time.sleep(.6)
            result["study"]=switches(323,[338,565])
            assert "Traceback" not in logs() and "Pacific-Native is running." in desk.logs()
            return result

def summary(data):
    return dict(count=len(data),median_ms=round(statistics.median(data),3),
                p95_ms=sorted(data)[math.ceil(len(data)*.95)-1],max_ms=max(data))

runs=[trial() for _ in range(3)]
print(json.dumps(dict(binary_sha256=hashlib.sha256((build/"PacificNative").read_bytes()).hexdigest(),
    output="1280×840 60 Hz headless, 1×, software",unit="ms",runs=runs,
    summary={k:summary([n for r in runs for n in r[k]]) for k in ("settings","study")}),indent=2))
