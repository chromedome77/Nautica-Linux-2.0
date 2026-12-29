"""Exercise the Dock's Applications icon and the Finder destination at two scales."""
from pathlib import Path
import json, sys, time, tempfile

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox
output=Path(sys.argv[3]).resolve()
output.mkdir(parents=True,exist_ok=True)

def exercise(d,scale,width,height):
    def state(**expected):
        until=time.monotonic()+5
        while True:
            current=json.loads((d.run/"pacific-pilot/navigation").read_text())
            if expected.items()<=current.items():return
            assert time.monotonic()<until,(current,expected)
            time.sleep(.06)
    def shot(name):
        d("wait")
        d("look",path=str(output/f"{scale}-{name}.png"),scale=1,cursor=False)
    def rows():
        nodes=json.loads((d.home/".local/share/pacific-native/.test-controls").read_text())["nodes"]
        return [n["label"] for n in nodes if n["id"]["key"].startswith("row.")]
    def open_grid():
        d("click",x=38,y=height//2-100)
        state(overlay="launcher")
    shot("desk")
    open_grid()
    shot("grid")
    x=width//2-80*(min(7,max(3,(width-160)//170))-1)
    d("click",x=x,y=183)
    state(app="files",overlay="none")
    shot("utilities")
    labels=rows()
    assert "Terminal" in labels and "Sample Utility" in labels and "Calculator" not in labels,labels
    d("key",keys="super+w")
    open_grid()
    d("type",text="Utilities")
    d("key",keys="Return")
    state(app="files",overlay="none")
    shot("typed")
    assert set(labels)==set(rows()),rows()
    d("key",keys="super+w")
    open_grid()
    d("key",keys="Right")
    d("key",keys="Right")
    d("key",keys="Return")
    state(app="files",overlay="none")
    shot("external")
    assert "Terminal" not in rows() and "Sample Utility" not in rows(),rows()
    d("key",keys="super+w")
    open_grid()
    d("type",text="Calculator")
    d("key",keys="Return")
    state(app="math",overlay="none")
    assert "Traceback" not in d.logs() and "Pacific-Native is running." in d.logs()
    print(scale,"Dock, Utilities, tool membership, keyboard, other apps and Calculator passed")

with tempfile.TemporaryDirectory() as base:
    apps=Path(base)/"applications"
    apps.mkdir()
    (apps/"test.tool.desktop").write_text("[Desktop Entry]\nType=Application\nName=Sample Utility\nCategories=Utility;\nX-Pacific-Bundle=/a/Tool.app\nExec=/usr/lib/pacific-native/PacificNative\n")
    extra={"XDG_DATA_DIRS":base+":/usr/local/share:/usr/share","PACIFIC_TEST_CONTROLS":"1","PACIFIC_TEST_ATSPI":"actions"}
    for scale,w,h in [(1,1200,800),(2,820,640)]:
        with NativeSandbox(Path(sys.argv[2]).resolve(),width=w*scale,height=h*scale,scale=scale,dark=scale==2,
                           settings={"reduceMotion":1,"desktop_icons":0,"aiNoWeekly":1},extra=extra) as desk:
            exercise(desk,scale,w,h)
