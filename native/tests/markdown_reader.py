"""python3 -IB native/tests/markdown_reader.py Desktop evidence"""
from pathlib import Path
import sys,time
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

output=Path(sys.argv[2]).resolve()
output.mkdir(parents=True,exist_ok=True)
project=Path(sys.argv[3]).resolve() if len(sys.argv)>3 else Path(__file__).resolve().parents[1]
source=b"# Notes\n\n## Changes\n\nRead **first**.\n\n| App | Use |\n| --- | --- |\n| Viewer | *Read* |\n\n```sh\necho hello\n```\n"+b"- One\n- Two\n"*20


def check(name,theme,dark):
    settings={"titleBarTheme":theme,"reduceMotion":1,"otherFiles":"off"}
    with NativeSandbox(project,width=1280,height=800,dark=dark,samples=False,settings=settings) as desk:
        def keys(*names):
            for k in names:
                desk("key",keys=k)
                time.sleep(.35)
        def shot(label):
            desk("wait",seconds=2,quiet=.2)
            desk("look",path=str(output/(theme+"-"+label+".png")),cursor=False)
        path=desk.home/".local/share/pacific-native/Documents"/name
        path.parent.mkdir(exist_ok=True)
        path.write_bytes(source)
        time.sleep(2)
        desk.app("textedit");time.sleep(.6)
        keys("ctrl+o","Down","Return")
        md=not name.endswith(".txt")
        shot("read" if md else "plain")
        if md:
            keys("End")
            shot("end")
            keys("Home","a","Delete","BackSpace","ctrl+b","ctrl+s")
            assert path.read_bytes()==source
            keys("ctrl+e")
            shot("edit")
        keys("x")
        if md:
            keys("ctrl+e","y","Delete")
            shot("updated")
        keys("ctrl+s")
        assert path.read_bytes()==b"x"+source,path.read_bytes()[:64]
        if md:keys("ctrl+e")
        keys("ctrl+z","ctrl+s")
        assert path.read_bytes()==source
        assert "Pacific-Native is running." in desk.logs()
        print(name,theme,"passed",flush=True)


check("Notes.md","Minimal",False)
check("Notes.MARKDOWN","GrayAcrylic",True)
check("Notes.md.txt","Standard",False)

with NativeSandbox(project,width=1280,height=800,samples=False,settings={"reduceMotion":1,"otherFiles":"off"}) as desk:
    time.sleep(2);desk.app("textedit")
    time.sleep(.8)
    desk("type",text="# Notes")
    for key in ("Return","Return"):
        desk("key",keys=key)
    desk("type",text="Keep **both** checks.")
    time.sleep(.4)
    desk("look",path=str(output/"live.png"),cursor=False)
    for key in ("ctrl+e","ctrl+s","Return"):
        desk("key",keys=key)
        time.sleep(.4)
    path=desk.home/".local/share/pacific-native/Documents/Untitled.md"
    assert path.read_bytes()==b"# Notes\n\nKeep **both** checks."
    print("New Markdown draft and formatted save passed.")
