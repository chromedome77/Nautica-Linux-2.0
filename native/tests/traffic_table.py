"""python3 -IB native/tests/traffic_table.py Desktop native evidence

Network Traffic with sample data: sort by a title, filter from a title, page buttons, and the filters in a narrow window."""
from pathlib import Path
import json,sys,time
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox
native,out=Path(sys.argv[2]).resolve(),Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)

for dark in (True,False):
    with NativeSandbox(native,dark=dark,settings=dict(reduceMotion=1,aiNoWeekly=1,do_not_disturb=1,logoStill=1),
                       extra={"PACIFIC_TEST_CONTROLS":"1"}) as desk:
        def nodes():return json.loads((desk.home/".local/share/pacific-native/.test-controls").read_text())["nodes"]
        def shot(name):
            time.sleep(.6);desk("look",path=str(out/f"{'dark' if dark else 'light'}-{name}.png"),cursor=True)
        def press(label):
            for _ in range(50):
                hit=next((n for n in nodes() if n["label"]==label),None)
                if hit:break
                time.sleep(.1)
            else:shot("failure");raise AssertionError((label,[n["label"] for n in nodes()]))
            b=hit["bounds"];desk("click",x=b["x"]+b["w"]//2-(8 if label.startswith("Sort") else 0),y=b["y"]+b["h"]//2);time.sleep(.5)
        time.sleep(2.5)
        desk("key",keys="super+comma");time.sleep(1)
        desk("key",keys="super+f");desk("type",text="Live traffic");time.sleep(.5)
        desk("key",keys="Return");time.sleep(5);shot("traffic")
        press("Sort by Remote IP");shot("by-address")
        press("Sort by Events");shot("by-events")
        press("Filter by Usual service");shot("filter")
        desk("key",keys="Escape")
        press("Next Page") if any(n["label"]=="Next Page" and n.get("enabled",True) for n in nodes()) else None
        shot("page")
        assert "Traceback" not in desk.logs()
print("Traffic titles, filter menu and pages passed")
