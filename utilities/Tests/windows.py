from pathlib import Path
import os,sys,subprocess,time,plistlib,zipfile
sys.path.insert(0,"/usr/lib/pacific-shell")
from pacificpilot.sandbox import Sandbox
import psutil
root=Path(__file__).resolve().parents[1]
stage=root/".build"
os.environ["PACIFIC_PILOT_VIEW"]="0"
selected=sys.argv[2:]
for dark in [False,True]:
    label="dark" if dark else "light"
    with Sandbox(width=1040 if dark else 1280,height=800 if dark else 920,software=True,dark=dark) as desk:
        def snap(stem):desk("look",path=str(stage/(stem+"-"+label+".png")),cursor=False)
        def wait(t):time.sleep(t)
        def key(k):desk("key",keys=k)
        for kind in selected or ("Review","Archive","Passwords","Adaptive","Claude"):
            source=root.parent/"adaptive/App" if kind=="Adaptive" else root/kind
            meta=plistlib.loads((source/"Info.plist").read_bytes())
            name=meta["CFBundleName"]
            base=Path(sys.argv[1]).resolve() if sys.argv[1]!="stage" else (root.parent/"adaptive/build" if kind=="Adaptive" else stage)
            contents=base/(name+".app")/"Contents"
            info=plistlib.loads((contents/"Info.plist").read_bytes())
            for k in ("CFBundleDeveloperName","CFBundleIdentifier","CFBundleShortVersionString","CFBundleVersion"):
                assert info[k]==meta[k],k
            assert (contents/"Resources/AppIcon.png").exists()
            env=dict(desk.env,PACIFICWEB_QUIET="1",CFFIXED_USER_HOME=str(desk.home))
            args=[]
            if kind=="Archive" and dark:
                z=desk.home/"Documents"/"Travel.zip"
                with zipfile.ZipFile(z,"w") as archive:
                    for item in ["notes.txt","photos/","photos/sea.png"]:archive.writestr(item,b"abc")
                args=[z]
            proc=subprocess.Popen([contents/"Linux"/name,*args],env=env,stdout=desk.log,stderr=desk.log)
            try:
                deadline=time.time()+12
                while time.time()<deadline:
                    windows=desk("windows")["windows"]
                    if any(w["app"]==meta["CFBundleIdentifier"] for w in windows):break
                    if proc.poll() is not None:raise AssertionError((kind,proc.returncode))
                    wait(.2)
                else:raise AssertionError((name,windows))
                web=kind in ("Claude",)
                wait(6 if web else 4 if kind=="Review" else .9)
                snap(kind)
                assert proc.poll() is None
                if web:
                    renderers=[]
                    for p in psutil.Process(proc.pid).children(recursive=True):
                        try:
                            if "--type=renderer" not in p.cmdline():continue
                            status=dict(line.split(":",1) for line in Path(f"/proc/{p.pid}/status").read_text().splitlines())
                            assert status["NoNewPrivs"].strip()=="1" and status["Seccomp"].strip()=="2" and len(status["NSpid"].split())>1
                            renderers.append(p.pid)
                        except (psutil.NoSuchProcess, FileNotFoundError):pass
                    assert renderers
                    key("super+r");wait(.6)
                print(label,name,"open",flush=True)
                key("super+q")
                assert proc.wait(10)==0
            except Exception:
                snap("fail-"+kind)
                print(desk.logs(24))
                raise
            finally:
                if proc.poll() is None:proc.terminate()
        logs=desk.logs(120)
        errors=[x for x in logs.splitlines() if any(w in x for w in ("Traceback (most recent call last)", "FATAL:", "pages didn't end","Pages can't be shown","CRITICAL **"))]
        assert not errors,errors
