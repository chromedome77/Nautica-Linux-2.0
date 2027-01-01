"""Exercise the shipped routing, inspector, storage controls and icon choices on a private desktop."""
from pathlib import Path
import json,sys,time,plistlib
from PIL import Image
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox
out=Path(sys.argv[3]);out.mkdir(exist_ok=True)

def exercise(d):
    def shot(name):
        time.sleep(.65)
        path=out/(name+".png")
        d("look",path=str(path),cursor=False)
        with Image.open(path) as img:return img.convert("RGB")
    def click(x,y):d("click",x=x,y=y)
    def key(k):d("key",keys=k)
    def state(field,value):
        path=d.run/"pacific-pilot/navigation"
        end=time.monotonic()+4
        while not path.exists() or json.loads(path.read_text())[field]!=value:
            assert time.monotonic()<end,path.read_text() if path.exists() else "No state"
            time.sleep(.05)
    def route(name):
        key("super+space");d("type",text=":s "+name);key("Return")
        state("pane",name)
    def prefs():
        return plistlib.loads((d.home/".local/share/pacific-native/Preferences/org.pacific.appearance.plist").read_bytes())["values"]
    db=d.home/".local/state/pacific-native/traffic/history.sqlite"
    state("pane","general")
    route("traffic")
    def target(label):
        path=d.home/".local/share/pacific-native/.test-controls"
        until=time.monotonic()+5
        while True:
            for node in json.loads(path.read_bytes())["nodes"]:
                if node["label"]==label:return node["bounds"]
            assert time.monotonic()<until,label
            time.sleep(.08)
    def press(label):
        b=target(label)
        click(b["x"]+b["w"]//2,b["y"]+b["h"]//2)
    shot("live")
    assert not db.exists()
    press("Browser · 192.0.2.3 · Connected")
    details=shot("details")
    button=target("Resolve IP")
    press("Resolve IP");resolved=shot("resolved")
    y=button["y"]
    assert details.crop((425,y,890,y+26)).tobytes()!=resolved.crop((425,y,890,y+26)).tobytes()
    press("Flagged");shot("flagged")
    press("All")
    row=target("Ports")
    def search(text):
        click(row["x"]-170,row["y"]+12);d("type",text=text)
    search("Browser");grouped=shot("process")
    click(row["x"]+15,row["y"]+12);ports=shot("ports")
    assert grouped.crop((420,440,980,480)).tobytes()!=ports.crop((420,440,980,480)).tobytes()
    key("Escape");press("Summary")
    search("443");shot("filter");key("Escape")
    press("Save up to 30 Days");shot("recording")
    assert db.exists() and db.stat().st_mode&0o777==0o600
    press("30 days");press("Bytes");shot("month")
    press("Stop & Clear…");shot("stop")
    press("Cancel")
    assert db.exists()
    press("Stop & Clear…");press("Erase");shot("erased")
    assert not db.exists()
    route("docktheme")
    shot("theme")
    click(699,292);shot("background")
    click(894,292);shot("texture")
    click(497,292);click(706,446);shot("paper")
    click(941,724);shot("saved");state("pane","docktheme")
    assert prefs()["icon.letters"]=="Paper",prefs().get("icon.letters")
    assert prefs()["icon.finder"]=="folder-metal-graphite"
    route("docktheme")
    click(569,181);shot("faces");state("app","iconpreview")
    print("Traffic inspection, recording, history, erasure, Dock Theme, override and Finder handoff passed.")

with NativeSandbox(Path(sys.argv[2]),width=1120,height=800,dark=True,extra={"PACIFIC_TEST_CONTROLS":"1"},settings={"loginApps":"settings","titleBarTheme":"GrayAcrylic","icon.finder":"folder-metal-graphite","reduceMotion":1}) as desk:
    try:exercise(desk)
    finally:
        logs=desk.logs()
        assert "Pacific-Native is running." in logs and "Traceback" not in logs,logs
