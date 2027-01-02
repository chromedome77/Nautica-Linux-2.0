"""Exercise review and cancellation, with all writes disabled by PACIFIC_TEST."""
from pathlib import Path
import sys,time,json
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox
out=Path(sys.argv[3]);out.mkdir(exist_ok=True)
with NativeSandbox(Path(sys.argv[2]),width=1120,height=800,dark=True,extra={"PACIFIC_FIREWALL_SAMPLE":"firewalld"},
    settings={"loginApps":"settings","titleBarTheme":"GrayAcrylic","reduceMotion":1}) as d:
    def state(name,field="overlay"):
        until=time.monotonic()+4
        while True:
            path=d.run/"pacific-pilot/navigation"
            nav=json.loads(path.read_text()) if path.exists() else {}
            if nav.get(field)==name:return
            assert time.monotonic()<until,nav
            time.sleep(.08)
    def shot(name):
        time.sleep(.85)
        d("look",path=str(out/(name+".png")),cursor=False)
    def key(k):d("key",keys=k)
    def click(x,y):d("click",x=x,y=y)
    try:
        state("general","pane")
        key("super+space");d("type",text=":s traffic");key("Return")
        state("traffic","pane")
        click(787,140);shot("firewall");state("firewall","pane")
        click(739,226);shot("saved")
        click(943,309);shot("port");state("firewallSheet")
        d("type",text="8443");key("Return");shot("review")
        key("Escape");state("none")
        click(943,359);shot("remove");state("firewallSheet")
        key("Escape");state("none")
        print("Traffic Monitor to firewalld, saved rules, port review and Remove cancellation passed.")
    finally:
        logs=d.logs()
        assert "Pacific-Native is running." in logs and "Traceback" not in logs,logs
