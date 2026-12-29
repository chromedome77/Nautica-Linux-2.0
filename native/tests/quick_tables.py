"""python3 -IB native/tests/quick_tables.py Desktop Native [evidence directory]"""
import json
from pathlib import Path
import sys
import tempfile
import time

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

project=Path(sys.argv[2]).resolve()
csv=('Harbor,Visits,Region,Status,Notes\r\n'
     '"East Bay, North",10,Pacific,Open,"Lights, fuel"\r\n'
     'Port Mason,2,Atlantic,Closed,"New pier"\r\n'
     'Bright Cove,4,Pacific,Open,"Winter service"\r\n'
     'West Bay,25,Atlantic,Open,"Ferry stop"\r\n'
     +''.join(f'Dock {i},30,Inland,Open,Local\r\n' for i in range(18))).encode()

def check(desk,out,scale):
    def key(*names):
        for name in names:desk("key",keys=name)
    def click(x,y,count=1):desk("click",x=x,y=y,count=count)
    def type_(value):desk("type",text=value)
    def expect(test):
        until=time.monotonic()+5
        while not test():
            if time.monotonic()>until:raise AssertionError(desk.logs())
            time.sleep(.1)
    def layer(name):
        expect(lambda:json.loads((desk.run/"pacific-pilot/navigation").read_bytes())["overlay"]==name)
    def capture(name):
        layer("quick")
        desk("look",cursor=False,scale=1,path=str(out/f"{scale}-{name}.png"))
    docs=desk.home/".local/share/pacific-native/Documents"
    docs.mkdir(exist_ok=True)
    source=docs/"A Harbor survey.csv"
    source.write_bytes(csv)
    wide=docs/"B Inventory.TSV"
    stock="Count\t"+"\t".join(f"Bay {i}" for i in range(1,16))+"\n"
    stock+="".join(f"{i}\t"+"\t".join("Target" if i==80 and j==15 else "-" for j in range(1,16))+"\n" for i in range(90))
    wide.write_text(stock)
    shared=desk.home/"Documents/C Shared.csv"
    shared.write_bytes(csv)
    time.sleep(1)
    key("super+shift+o","super+2","super+r")
    time.sleep(.7)
    click(413,181,2)
    capture("table")
    click(345,174)
    click(134,138)
    type_("Pacific")
    click(382,136)
    layer("titleActions")
    click(400,246)
    layer("quick")
    key("super+f")
    type_("open")
    key("Return")
    capture("filtered")
    # Second visible match after sorting by visits and filtering on Region is East Bay.
    key("super+e")
    type_("Cancelled")
    key("Escape")
    assert source.read_bytes()==csv
    key("super+e")
    type_("Open, late")
    key("super+z","super+shift+z")
    capture("edit")
    key("super+s")
    saved=csv.replace(b"Pacific,Open,",b'Pacific,"Open, late",',1)
    expect(lambda:source.read_bytes()==saved)
    click(1042,649)
    click(141,138)
    type_("No such place")
    capture("empty")
    key("Escape","Escape")
    layer("none")
    click(418,209)
    key("space","super+f")
    type_("Target")
    capture("wide")
    key("super+e")
    type_("Found")
    key("Return")
    expect(lambda:wide.read_text()==stock.replace("Target","Found"))
    key("super+w")
    layer("none")
    click(407,239,2)
    layer("quick")
    click(360,226,2)
    type_("33")
    key("Return")
    edited=csv.replace(b",2,Atlantic",b",33,Atlantic")
    if scale==1:
        expect(lambda:shared.read_bytes()==edited)
        click(359,226,2)
        type_("44")
        shared.write_bytes(csv)
        key("Return")
        time.sleep(.6)
        capture("conflict")
        key("Escape")
    else:
        copy=docs/"C Shared copy.csv"
        expect(lambda:copy.is_file() and copy.read_bytes()==edited)
    assert shared.read_bytes()==csv
    assert source.read_bytes()==saved
    key("Escape")
    layer("none")
    assert "Traceback" not in desk.logs() and "Pacific-Native is running." in desk.logs()
    print(f"{scale}× table sorting, scoped filtering, find, exact edits, cancel, wide TSV and shared save passed",flush=True)

with tempfile.TemporaryDirectory() as temp:
    out=Path(sys.argv[3] if len(sys.argv)>3 else temp)
    out.mkdir(parents=True,exist_ok=True)
    for scale in (1,2):
        settings={"otherFiles":"write" if scale==1 else "read","reduceMotion":1,"aiNoWeekly":1,"logoStill":1,"titleBarTheme":"Minimal"}
        with NativeSandbox(project,1160*scale,760*scale,scale=scale,dark=scale==2,settings=settings,samples=False) as desk:
            try:check(desk,out,scale)
            except Exception:
                desk("look",scale=1,path=str(out/f"{scale}-failure.png"))
                raise
