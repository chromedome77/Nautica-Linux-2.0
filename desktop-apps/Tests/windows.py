from pathlib import Path
import sys,os,time,subprocess,zipfile
sys.path.insert(0,os.environ.get("PACIFIC_KIT","/usr/lib/pacific-shell"))
from pacificpilot.sandbox import Sandbox
os.environ["PACIFIC_PILOT_VIEW"]="0"
apps,fixtures=map(lambda f:Path(f).resolve(),sys.argv[1:3])
with Sandbox(width=1230,height=835,software=True,dark=True) as desk:
    with zipfile.ZipFile(desk.home/"Field Notes.zip","w") as z:
        z.writestr("Field Notes/","")
        for name in ("Winter","Spring","Summer","Fall"):z.writestr(f"Field Notes/{name}.txt",name*100)
    for product,title,data,label in [
        ("Roller","Roller",desk.home/"Field Notes.zip","roller"),
        ("Pacific Installer","Pacific Installer",fixtures/"sample.deb","import"),
        ("Pacific Installer","Pacific Installer",fixtures/"swift.ppm","install"),
        ("Sample App","Native Demo",None,"demo")]:
        app=(apps if data else fixtures)/(product+".app")
        argv=[str(app/"Contents/MacOS"/(product if data else "App"))]
        if data:argv.append(str(data))
        p=subprocess.Popen(argv,env=desk.env,stdout=desk.log,stderr=desk.log)
        try:
            for _ in range(60):
                time.sleep(.12)
                windows=desk("windows")["windows"]
                if any(w["title"]==title for w in windows):break
                assert p.poll() is None,desk.logs(10)
            else:raise AssertionError((title,windows,desk.logs(10)))
            time.sleep(1)
            desk("look",path=str(fixtures/(label+".png")),cursor=False)
            print("Opened",title,label,flush=True)
        finally:
            if p.poll() is None:p.terminate()
            p.wait(4)
            time.sleep(.45)
