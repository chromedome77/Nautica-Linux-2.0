"""python3 -IB native/tests/settings_navigation.py /path/to/Desktop evidence"""
import json, plistlib, sys, time
from pathlib import Path

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

root=Path(__file__).resolve().parents[1]
proof=Path(sys.argv[2]).resolve()
proof.mkdir(exist_ok=True,parents=True)

def check(d,mode):
    def state(pane):
        until=time.monotonic()+5
        path=d.run/"pacific-pilot/navigation"
        while not path.is_file() or json.loads(path.read_bytes())["pane"]!=pane:
            assert time.monotonic()<until,(pane,path.read_text() if path.exists() else "No state")
            time.sleep(.05)
    def click(x,y,pane):
        d("click",x=x,y=y)
        state(pane)
    def shot(name):
        d("move",x=1040,y=470)
        d("wait",seconds=2,quiet=.25)
        d("look",path=str(proof/f"{mode}-{name}.png"),cursor=False)
    def search(query,pane):
        d("key",keys="super+f")
        d("type",text=query)
        d("key",keys="Return")
        state(pane)
    def key(name):
        d("key",keys=name)
    state("general")
    shot("general")
    click(576,483,"screenshots")
    shot("screenshots")
    click(387,111,"general")
    click(426,111,"screenshots")
    click(387,111,"general")
    click(600,583,"defaults")
    shot("defaults")
    click(387,111,"general")
    click(605,541,"apps")
    shot("apps")
    click(585,259,"windows")
    click(387,111,"apps")
    click(585,303,"games")
    click(387,111,"apps")
    click(387,111,"general")
    click(208,196,"users")
    shot("accounts")
    d("scroll",x=730,y=430,clicks=24)
    shot("accounts-end")
    click(723,710,"email")
    click(200,694,"keyboard")
    click(698,486,"shortcuts")
    click(620,380,"screenshots")
    shot("from-keyboard")
    key("super+f")
    d("type",text="Print Screen")
    shot("search")
    key("Return")
    state("screenshots")
    key("super+space")
    d("type",text=":s defaults")
    key("Return")
    state("defaults")
    for group in plistlib.loads((root/"panes.plist").read_bytes()):
        for row in group:
            search(row["Title"].replace("&"," "),row["Identifier"])
    print(mode,"General, Back/Forward, app navigation, account, shortcuts, Spotlight and every searchable title passed.",flush=True)

for mode in ("light","dark"):
    options=dict(loginApps="settings",dock_hide=1,titleBarTheme="Standard",aiNoWeekly=1,logoStill=1)
    with NativeSandbox(root,width=1120,height=800,dark=mode=="dark",settings=options) as desk:
        try:check(desk,mode)
        except Exception:
            desk("look",path=str(proof/f"{mode}-failure.png"))
            raise
        finally:
            logs=desk.logs()
            assert "Pacific-Native is running." in logs and "Traceback" not in logs,logs
