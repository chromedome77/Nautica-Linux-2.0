"""Exercise clipboard sharing, saved network and page approvals on a private Native desktop.
Run with the Desktop checkout, packaged Native folder and an empty evidence folder.
"""
import json, sys, time
from pathlib import Path
sys.path[:0]=sys.argv[1:3]
import naut
from host.apps import app_permissions, app_service
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)

def wait(check):
    end=time.monotonic()+9
    while not check():
        assert time.monotonic()<end,check
        time.sleep(.1)

def nodes():
    data=json.loads((desk.home/".local/share/pacific-native/.test-controls").read_bytes())
    return {n["id"]["key"]:n for n in data["nodes"]}

def bounds(name):
    wait(lambda:nodes().get(name,{}).get("enabled"))
    return nodes()[name]["bounds"]

def click(x,y):
    desk("click",x=x,y=y)
    desk("wait",seconds=2,quiet=.2)

def press(name):
    b=bounds(name)
    click(b["x"]+b["w"]//2,b["y"]+b["h"]//2)

def details():
    click(x,y)
    b=bounds("permissions.folder")
    return b["x"]+b["w"]//2,b["y"]+b["h"]//2

def network():
    click(u,v+123)
    for key in ("Down","Down","Return"):desk("key",keys=key)
    assert nodes()["choice.0"]["label"]=="Allow"

def saved():
    return app_permissions.read(desk.home)["apps"].get(app.key,{})

def capture(name):
    desk("wait",seconds=2,quiet=.25)
    desk("look",cursor=False,path=str(out/(name+".png")))

class PermissionsSandbox(NativeSandbox):
    def join(self,*args):
        # Install the test launcher before the desktop's first app scan.
        bundle=self.home/"Applications/Web.app"
        program=bundle/"Contents/Linux/Web"
        program.parent.mkdir(parents=True)
        program.write_bytes(b"one")
        path=self.home/".local/share/applications"
        path.mkdir(parents=True,exist_ok=True)
        (path/"local.app.Web.desktop").write_text(f'[Desktop Entry]\nType=Application\nName=Webtest\nExec=/usr/bin/pacific open "{bundle}" %F\n')
        super().join(*args)

prefs=dict(reduceMotion=1,aiNoWeekly=1,desktop_icons=0,dock_hide=1)
scale=int(sys.argv[4]) if len(sys.argv)>4 else 1
with PermissionsSandbox(Path(sys.argv[2]),width=1152*scale,height=820*scale,scale=scale,dark=scale==2,settings=prefs,extra={"PACIFIC_TEST_CONTROLS":"1"}) as desk:
    bundle=desk.home/"Applications/Web.app"
    program=bundle/"Contents/Linux/Web"
    app=app_service.shared_apps.Shared("local.app.Web","Webtest",("/usr/bin/pacific","open",str(bundle)),str(desk.home))
    time.sleep(3)
    desk("key",keys="super+space")
    desk("wait")
    desk("type",text=":s appaccess")
    desk("wait")
    desk("key",keys="Return")
    share=bounds("shareClipboard")
    assert nodes()["shareClipboard"]["checked"]
    capture("sharing")
    press("shareClipboard")
    wait(lambda:app_permissions.read(desk.home).get("shareClipboard") is False)
    assert not nodes()["shareClipboard"]["checked"]
    press("shareClipboard")
    capture("confirm")
    press("choice.1")
    assert not nodes()["shareClipboard"]["checked"]
    press("shareClipboard")
    press("choice.0")
    wait(lambda:nodes().get("shareClipboard",{}).get("checked"))
    assert app_permissions.read(desk.home)["shareClipboard"]
    first=bounds("detail.blender")
    x,y=first["x"]+70,first["y"]+first["h"]//2
    click(x,share["y"]-25)
    desk("type",text=app.name)
    desk("wait");time.sleep(.5)
    capture("filter")
    u,v=details()
    assert nodes()["permissions.clipboard"]["label"]=="Copy out only…"
    press("permissions.clipboard")
    capture("choices")
    for key in ("Down","Return"):desk("key",keys=key)
    wait(lambda:saved().get("clipboard")=="off")
    press("permissions.back")
    click(share["x"]+40,share["y"]+25)
    wait(lambda:app_permissions.read(desk.home)["shareClipboard"] is False)
    details()
    assert not nodes()["permissions.clipboard"]["enabled"]
    capture("paused")
    press("permissions.back")
    click(share["x"]+40,share["y"]+25)
    press("choice.0")
    wait(lambda:app_permissions.read(desk.home)["shareClipboard"])
    details()
    assert nodes()["permissions.clipboard"]["label"]=="Off…"
    network()
    press("choice.1")
    assert saved()["clipboard"]=="off" and "network" not in saved()
    network()
    press("choice.0")
    wait(lambda:saved().get("network")=="network")
    click(u+14,v+82)
    press("choice.0")
    wait(lambda:"pages" in saved())
    pin=saved()["pages"]
    press("permissions.back")
    details()
    assert nodes()["permissions.network"]["label"].startswith("Unrestricted")
    capture("saved")
    program.write_bytes(b"two")
    press("permissions.network")
    for key in ("Down","Down","Down","Return"):desk("key",keys=key)
    press("choice.0")
    # The stamp on screen is stale. The first write must be refused and refresh it.
    assert saved()["network"]=="network"
    capture("review")
    click(u+14,v+82)
    capture("approval")
    press("choice.0")
    wait(lambda:saved().get("pages")!=pin)
    service=app_service.Controller()
    service.home=desk.home
    service.shared[app.key]=app
    plan=service.policy(app.key,service.spec(app.key,app)[1],app.argv,app.launcher)
    assert plan.mode=="network" and plan.pages and not plan.review_network
    assert "Traceback" not in desk.logs() and "Pacific-Native is running." in desk.logs(),desk.logs()
    assert plan.clipboard==app_permissions.Clipboard.OFF
    print("Clipboard default, off, cancellation, restoration, Always via Access level, reopening, stale write refusal, page reapproval and fresh controller passed")
