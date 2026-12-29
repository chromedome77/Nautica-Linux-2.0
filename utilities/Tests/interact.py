from pathlib import Path
import os,sys,subprocess,time
sys.path.insert(0,"/usr/lib/pacific-shell")
from pacificpilot.sandbox import Sandbox
root=Path(__file__).resolve().parents[1]
stage=root/".build"
base=stage if len(sys.argv)<2 else Path(sys.argv[1]).resolve()
os.environ["PACIFIC_PILOT_VIEW"]="0"
with Sandbox(width=1240,height=880,software=True,dark=False) as desk:
    def snap(stem):
        time.sleep(.4)
        desk("look",path=str(stage/(stem+".png")),cursor=False)
    def click(x,y):
        desk("click",x=x,y=y)
        time.sleep(.25)
    def key(k):desk("key",keys=k)
    def launch(name,*args):
        p=subprocess.Popen([base/(name+".app")/"Contents/Linux"/name,*args],env=dict(desk.env,CFFIXED_USER_HOME=str(desk.home)),stdout=desk.log,stderr=desk.log)
        time.sleep(1.1)
        assert p.poll() is None
        return p
    def quit(p):
        key("super+q")
        assert p.wait(5)==0
    p=launch("Legacy App Removal")
    time.sleep(3)
    click(1035,258)
    snap("selected")
    click(480,188)
    snap("plan")
    click(978,728)
    snap("save")
    key("Escape")
    time.sleep(.35)
    assert not list(desk.home.rglob("Review.sh"))
    click(978,728)
    time.sleep(.4)
    click(1037,669)
    time.sleep(.45)
    plan=(desk.home/"Review.sh").read_text()
    assert "selected=(btop=" in plan and " loupe=" not in plan and "--check" in plan
    subprocess.run(["bash","-n",desk.home/"Review.sh"],check=True)
    quit(p)
    p=launch("Passwords and Keys Swift")
    click(529,510)
    snap("keys")
    quit(p)
    p=launch("Archive")
    click(939,190)
    snap("open")
    key("Escape")
    time.sleep(.4)
    quit(p)
    assert "Traceback" not in desk.logs(100)
    print("Private launch, selection, plan, cancellation and close checks finished")
