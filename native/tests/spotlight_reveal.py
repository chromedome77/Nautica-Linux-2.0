"""python3 -IB native/tests/spotlight_reveal.py Desktop Native/native evidence"""
import json,sys,tempfile,time
from pathlib import Path
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)

def check(desk,scale,w,h):
    def key(*keys):
        for name in keys:desk("key",keys=name)
    def search(text):
        key("super+space")
        desk("type",text=text)
        desk("wait")
    def shot(name):
        desk("wait")
        desk("look",path=str(out/f"{scale}-{name}.png"),scale=1,cursor=False)
    def expect(**values):
        until=time.monotonic()+4
        while True:
            state=json.loads((desk.run/"pacific-pilot/navigation").read_bytes())
            if values.items()<=state.items():return
            assert time.monotonic()<until,(state,values)
            time.sleep(.06)
    def selected(name):
        expect(app="files",overlay="none")
        nodes=json.loads((desk.home/".local/share/pacific-native/.test-controls").read_bytes())["nodes"]
        rows=[n for n in nodes if n["id"]["key"].startswith("row.")]
        actual=[n["label"] for n in rows if n.get("checked")]
        assert actual==[name],(actual,[n["label"] for n in rows],len(nodes))
    x=w//2-80
    y=h//5+125
    def right(row):
        desk("click",x=x,y=y+42*row,button="right")
        desk("wait")
    search("Zephyr VM")
    shot("search")
    right(1)
    shot("menu")
    key("Escape")
    expect(overlay="spotlight")
    right(1)
    desk("click",x=x+60,y=y+42+39)
    shot("finder")
    selected("Zephyr VM Manager")
    key("super+2")
    search("Zephyr VM")
    key("Down","super+r")
    shot("list")
    selected("Zephyr VM Manager")
    search("Zephyr VM")
    right(1)
    key("Down","Down","Down","Return")
    shot("permissions")
    expect(app="settings",pane="appaccess",overlay="none")
    key("Escape")
    search("Terminal")
    key("super+r")
    shot("utilities")
    selected("Terminal")
    search("Calculator")
    right(0)
    key("Down","Down","Return")
    shot("applications")
    selected("Calculator")
    search("7*6")
    right(0)
    key("super+r")
    expect(overlay="spotlight")
    key("Return")
    expect(app="math",overlay="none")
    assert "Traceback" not in desk.logs()
    print(scale,"Spotlight menu dismissal, Finder selection and scrolling, app permissions, utilities and calculator passed.",flush=True)

with tempfile.TemporaryDirectory() as root:
    apps=Path(root)/"applications"
    apps.mkdir()
    for i,name in enumerate([f"Sample {n}" for n in range(24)]+["Zephyr VM Lab","Zephyr VM Manager"]):
        (apps/f"test-{i}.desktop").write_text(f"[Desktop Entry]\nType=Application\nName={name}\nExec=/usr/bin/true {i}\n")
    extra={"XDG_DATA_DIRS":root+":/usr/local/share:/usr/share","PACIFIC_TEST_CONTROLS":"1","PACIFIC_TEST_ATSPI":"actions"}
    for scale,w,h in [(1,1152,800),(2,820,640)]:
        prefs={"reduceMotion":1,"aiNoWeekly":1,"desktop_icons":0}
        with NativeSandbox(Path(sys.argv[2]).resolve(),width=w*scale,height=h*scale,scale=scale,dark=scale==2,settings=prefs,extra=extra) as desk:
            check(desk,scale,w,h)
