"""python3 -IB native/tests/widget_focus.py Desktop Native/native /private/evidence"""
import sys,plistlib,time
from pathlib import Path
stage=Path(sys.argv[3]).resolve()
stage.mkdir(parents=True,exist_ok=True)
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox
native=Path(sys.argv[2])
deadline=int(time.time())+11
with NativeSandbox(native,width=1120,height=700,dark=True,settings={"desktopWidgets":"Focus,92,47|Calendar,410,47|Clock,728,47,L|Weather,92,226,S|Reminders,410,310,S","do_not_disturb":1,"focusUntil":deadline,"aiNoWeekly":1,"reduceMotion":1}) as desk:
    data=desk.home/".local/share/pacific-native/Preferences"
    def saved(domain):
        return plistlib.loads((data/f"org.pacific.{domain}.plist").read_bytes())["values"]
    def shot(name):
        desk("wait");desk("look",path=str(stage/(name+".png")),cursor=False)
    assert saved("notifications")["do_not_disturb"] and time.time()<deadline
    shot("active")
    desk("click",x=548,y=157)
    desk("type",text="Review proofs")
    desk("key",keys="Return")
    time.sleep(.35)
    assert saved("reminders")["items"][0][1]=="Review proofs"
    time.sleep(max(0,deadline-time.time()+2))
    assert not saved("notifications")["do_not_disturb"] and "focusUntil" not in saved("notifications"),saved("notifications")
    shot("expired")
    desk("move",x=463,y=64);desk("wait")
    desk("click",x=656,y=65)
    time.sleep(.5)
    assert "Calendar,410,47,L" not in saved("desktop")["desktopWidgets"]
    shot("blocked")
    assert "Traceback" not in desk.logs()
    print("Timed Focus expired, reminder saved and enlargement refused on overlap.")
