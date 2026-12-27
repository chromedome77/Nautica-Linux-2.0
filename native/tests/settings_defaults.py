"""python3 -IB native/tests/settings_defaults.py /path/to/Desktop [Native tree] [light|dark] [evidence folder]"""
from pathlib import Path
import plistlib
import subprocess
import sys
import time

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox


def check(desk,dark):
    def click(x,y):desk('click',x=x,y=y)
    def key(keys):desk('key',keys=keys)
    def picture(label):
        desk("wait",seconds=2,quiet=.2)
        if len(sys.argv)>4:
            folder=Path(sys.argv[4])
            folder.mkdir(parents=True,exist_ok=True)
            subprocess.run(["grim",folder/(label+("-dark" if dark else "")+".png")],env=desk.env,check=True)
    saved=desk.home/".config/pacific-mimeapps.list"
    prefs=desk.home/".local/share/pacific-native/Preferences"
    def values(name):
        path=prefs/("org.pacific."+name+".plist")
        return plistlib.loads(path.read_bytes())["values"] if path.exists() else {}
    def expect(test):
        end=time.monotonic()+5
        while not test():
            assert time.monotonic()<end,"Did not get expected setting"
            time.sleep(.08)
        time.sleep(.6)
    def pick(n):
        for i in range(n):key("Down")
        key("Return")
    def add(ext):
        click(989,174)
        desk("type",text=ext)
        key("Return")
        time.sleep(.75)
    def reopen():
        click(321,438)
        key("super+f")
        find_defaults()
    def find_defaults():
        desk("type",text="default apps")
        key("Return")
        time.sleep(1)
    try:
        desk.app("settings")
        click(312,159)
        find_defaults()
        picture("default-apps")
        click(967,378)
        pick(2)
        expect(lambda:values("launcher").get("quickText") is True)
        click(967,412)
        key("Escape")
        assert not saved.exists() or "application/pdf=" not in saved.read_text()
        click(967,240)
        pick(2)
        expect(lambda:saved.exists() and "x-scheme-handler/https=" in saved.read_text() and "x-scheme-handler/http=" in saved.read_text())
        expect(lambda:values("finder").get("openOutside")=="htm|html")
        print("Search and compact category rows passed.")
        reopen()
        click(1056,240)
        expect(lambda:"x-scheme-handler/https=" not in saved.read_text() and "text/html=" not in saved.read_text())
        assert values("launcher")["quickText"]
        assert "application/pdf=" not in saved.read_text()
        previous=saved.read_bytes()
        add(".csv")
        picture("candidate-menu")
        key("Escape")
        assert saved.read_bytes()==previous
        add(".CSV")
        pick(1)
        expect(lambda:"[Native Extensions]" in saved.read_text() and "\ncsv=" in saved.read_text())
        print("Association cancellation and adding .CSV passed.")
        reopen()
        picture("default-apps-changed")
        first=saved.read_text()
        click(940,618)
        time.sleep(.7)
        pick(2)
        expect(lambda:first!=saved.read_text() and "\ncsv=" in saved.read_text())
        click(1056,618)
        expect(lambda:"\ncsv=" not in saved.read_text())
        assert values("launcher")["quickText"]
        print("Edited .csv, reset only .csv, retained Quick Look.")
        add("csv")
        pick(1)
        expect(lambda:"\ncsv=" in saved.read_text())
        app=saved.read_text().split("\ncsv=")[1].splitlines()[0]
        with saved.open("a") as config:
            config.writelines(f"note{i:02d}={app}\n" for i in range(40))
        reopen()
        picture("long-top")
        desk("scroll",x=830,y=502,clicks=13)
        picture("long-middle")
        click(1086,740)
        picture("long-bottom")
        click(1056,728)
        expect(lambda:"note39=" not in saved.read_text())
        assert "note38=" in saved.read_text() and "\ncsv=" in saved.read_text()
        print("Scrolled through 41 extension overrides, reset the last row.")
        previous=saved.read_bytes()
        click(864,174)
        picture("reset-all")
        key("Return")
        time.sleep(.5)
        assert saved.read_bytes()==previous and values("launcher")["quickText"]
        click(864,174)
        click(730,505)
        expect(lambda:"[Native Extensions]" not in saved.read_text())
        expect(lambda:not values("launcher").get("quickText"))
        assert not values("finder").get("openOutside")
        picture("restored")
        click(967,378)
        pick(2)
        expect(lambda:values("launcher").get("quickText") is True)
        click(1056,378)
        expect(lambda:not values("launcher").get("quickText"))
        print("Confirmed Reset All, safe cancellation, scroll clamping and independent category resets passed.")
    except Exception:
        picture("failed-ui")
        raise
    finally:
        logs=desk.logs(6)
        assert "Pacific-Native is running." in logs and "Traceback" not in logs,logs


if __name__=="__main__":
    native=Path(sys.argv[2]) if len(sys.argv)>2 else Path(__file__).resolve().parents[1]
    dark=len(sys.argv)>3 and sys.argv[3]=="dark"
    with NativeSandbox(native,width=1280,height=820,dark=dark) as desk:
        check(desk,dark)
