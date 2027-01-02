"""python3 -IB native/tests/traffic_table.py Desktop native evidence"""
from pathlib import Path
import json,plistlib,sys,time
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

def exercise(d,out,scale):
    data=d.home/".local/share/pacific-native"
    def nodes():return json.loads((data/".test-controls").read_bytes())["nodes"]
    def wait(read):
        until=time.monotonic()+5
        while True:
            try:
                if value:=read():return value
            except FileNotFoundError:pass
            assert time.monotonic()<until,[n["label"] for n in nodes()]
            time.sleep(.06)
    def find(label):
        return wait(lambda:next((n for n in nodes() if n["label"]==label),None))
    def press(label):
        b=find(label)["bounds"]
        d("click",x=b["x"]+b["w"]//2,y=b["y"]+b["h"]//2)
    def shot(name):
        time.sleep(.35)
        d("look",path=str(out/f"{scale}-{name}.png"),cursor=False)
    def key(k):d("key",keys=k)
    def route():
        key("super+space");d("type",text=":s traffic");key("Return")
    def saved():
        return plistlib.loads((data/"Preferences/org.pacific.network.plist").read_bytes())["values"]["trafficAutoResolve"]
    wait(lambda:json.loads((d.run/"pacific-pilot/navigation").read_bytes())["pane"]=="general")
    route()
    plain="Browser · 192.0.2.3 · Connected"
    named="Browser · sample.example · 192.0.2.3 · Connected"
    find(plain)
    assert not find("Auto Resolve")["checked"]
    shot("live")
    press("Auto Resolve")
    find(named)
    wait(saved)
    assert find("Auto Resolve")["checked"]
    find("Firewall log · 203.0.113.6 · Blocked")
    shot("names")
    press(named)
    wait(lambda:find(named)["checked"])
    shot("details")
    press("Sort by Remote IP")
    press("Sort by Events")
    press("Filter by Service")
    shot("filter")
    key("Escape")
    press("Ports")
    find("Filter by Local / Peer")
    shot("ports")
    if scale==2:
        press("Next Page")
        wait(lambda:find("Previous Page")["enabled"])
        press("Previous Page")
        wait(lambda:not find("Previous Page")["enabled"])
    press("Summary")
    press("Flagged")
    wait(lambda:len([n for n in nodes() if n["id"]["key"].startswith("traffic.row.")])==1)
    shot("flagged")
    press("All")
    find(named)
    press("Firewall…")
    wait(lambda:json.loads((d.run/"pacific-pilot/navigation").read_bytes())["pane"]=="firewall")
    route()
    find(named)
    press("Auto Resolve")
    find(plain)
    wait(lambda:not saved())
    press(plain)
    press("Resolve IP")
    wait(lambda:all(n["label"]!="Resolve IP" for n in nodes()))
    shot("manual")
    assert not (d.home/".local/state/pacific-native/traffic/history.sqlite").exists()
    assert "Traceback" not in d.logs() and "Pacific-Native is running." in d.logs()
    print(f"{scale}× names, fallback IP, selection, sort, filters, ports, navigation, preferences and manual lookup passed.",flush=True)

if __name__=="__main__":
    out=Path(sys.argv[3]).resolve()
    out.mkdir(parents=True,exist_ok=True)
    for scale in (1,2):
        with NativeSandbox(Path(sys.argv[2]),width=1120*scale,height=800*scale,scale=scale,dark=scale==2,
            settings=dict(loginApps="settings",titleBarTheme="GrayAcrylic",reduceMotion=1,aiNoWeekly=1,do_not_disturb=1),
            extra={"PACIFIC_TEST_CONTROLS":"1"}) as d:exercise(d,out,scale)
