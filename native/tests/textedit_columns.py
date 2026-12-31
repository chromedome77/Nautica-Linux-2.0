"""python3 -IB native/tests/textedit_columns.py Desktop native evidence [scale]"""
from pathlib import Path
import sys,time
from unittest.mock import patch
from PIL import Image
sys.path.insert(0,sys.argv[1])
from pacificpilot import native

project,out=map(Path,sys.argv[2:4])
out.mkdir(parents=True,exist_ok=True)
scale=int(sys.argv[4]) if len(sys.argv)>4 else 1
filename="ColumnProof.txt" if scale==1 else "ColumnProof.TXT"
data="Process                     | 24h |  7d | Last seen    | Top signal\n"
data+="".join(f"{name:27} |   1 |  29 | Dec 30 21:41 | SIGTRAP\n" for name in ("WWWWWWWW","iiiiiiii","Sample Viewer"))
guard=native.Guard
def seed(folder):
    docs=Path(folder)/"home/.local/share/pacific-native/Documents"
    docs.mkdir(exist_ok=True)
    (docs/filename).write_text(data)
    return guard(folder)

settings=dict(titleBarTheme="Standard",dock_hide=1,reduceMotion=1,aiNoWeekly=1,logoStill=1)
with patch.object(native,"Guard",seed),native.NativeSandbox(project,width=1280*scale,height=800*scale,
        scale=scale,dark=scale==1,settings=settings) as desk:
    def shot(label):
        desk("wait",seconds=3,quiet=.35)
        path=out/(label+".png")
        desk("look",path=str(path),cursor=False)
        with Image.open(path) as image:
            return image.convert("L").resize((1280,800))
    def aligned(image):
        # Identical columns after different-width names must paint at the same x.
        tails=[image.crop((480,y,914,y+17)) for y in (277,296,315)]
        lo,hi=tails[0].getextrema()
        return hi-lo>90 and tails[0]==tails[1]==tails[2]
    path=desk.home/".local/share/pacific-native/Documents"/filename
    def open_file():
        desk("key",keys="super+space");time.sleep(.4)
        desk("type",text="ColumnProof");time.sleep(.5)
        desk("key",keys="Return");time.sleep(.7)
    time.sleep(1.5)
    open_file()
    assert aligned(shot("opened"))
    desk("click",x=629,y=226)
    assert not aligned(shot("proportional"))
    desk("click",x=490,y=401);desk("type",text="Notes")
    desk("key",keys="ctrl+s");time.sleep(.5)
    assert path.read_text()==data+"Notes" and not aligned(shot("saved"))
    desk("click",x=629,y=226)
    assert aligned(shot("restored")) and path.read_text()==data+"Notes"
    desk("type",text=" draft")
    desk("key",keys="super+w");time.sleep(.5)
    open_file()
    assert aligned(shot("recovered")) and path.read_text()==data+"Notes"
    desk("key",keys="ctrl+s");time.sleep(.45)
    assert path.read_text()==data+"Notes draft"
    assert "Pacific-Native is running." in desk.logs(),desk.logs()
    print(filename,"aligned on open, Mono toggled both ways, explicit choice and spacing survived Save, draft recovered.")
