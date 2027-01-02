"""python3 -IB native/tests/editor_page.py Desktop Native evidence [scale]"""
from pathlib import Path
import sys,time
from unittest.mock import patch

sys.path.insert(0,sys.argv[1])
from pacificpilot import native

project,out=map(Path,sys.argv[2:4])
out.mkdir(parents=True,exist_ok=True)
scale=int(sys.argv[4]) if len(sys.argv)>4 else 1
data="Station   | Value & units\n"+"".join(f"Site {i:03}  | <{i}> °C\n" for i in range(60))+"End of report\n"
guard=native.Guard
def seed(folder):
    docs=Path(folder)/"home/.local/share/pacific-native/Documents"
    docs.mkdir(exist_ok=True)
    (docs/"PageProof.txt").write_text(data)
    (docs/"LegacyProof.html").write_text("Older<br>Draft")
    return guard(folder)

settings=dict(titleBarTheme="Standard",dock_hide=1,reduceMotion=1,aiNoWeekly=1,openOutside="")
with patch.object(native,"Guard",seed),native.NativeSandbox(project,width=1280*scale,height=800*scale,
        scale=scale,dark=scale>1,settings=settings) as desk:
    docs=desk.home/".local/share/pacific-native/Documents"
    def key(name):desk("key",keys=name)
    def tool(x):desk("click",x=x,y=226)
    def shot(name):
        time.sleep(.3)
        desk("look",path=str(out/(name+".png")),cursor=False,scale=1)
    def saved(name):
        path=docs/name
        for _ in range(40):
            if path.is_file():return path.read_text()
            time.sleep(.05)
        raise AssertionError((name,list(docs.iterdir())))
    try:
        time.sleep(1.2)
        key("super+space");desk("type",text="PageProof");time.sleep(.5);key("Return");time.sleep(.6)
        shot("text")
        key("ctrl+f");desk("type",text="Site")
        tool(715);shot("selected");tool(780);key("Escape")
        key("ctrl+n");key("ctrl+v");key("ctrl+s");desk("type",text="CopyProof.txt");key("Return")
        assert saved("CopyProof.txt")==data
        key("super+w")
        tool(465);shot("code")
        tool(820);time.sleep(.8);shot("web")
        tool(903);tool(413);shot("rich")
        tool(361);key("ctrl+a");desk("type",text="Corrected & <final>")
        tool(465)
        key("ctrl+s");desk("type",text="CompleteProof.html");key("Return")
        page=saved("CompleteProof.html")
        assert page.count("<!DOCTYPE html>")==page.count("<body>")==1,page
        assert "<title>PageProof.txt</title>" in page and "white-space: pre-wrap" in page,page
        assert page.endswith("<body>\nCorrected &amp; &lt;final&gt;\n</body>\n</html>"),page
        assert (docs/"PageProof.txt").read_text()==data
        key("super+w")
        key("super+space");desk("type",text="LegacyProof");time.sleep(.5);key("Return");time.sleep(1)
        tool(903);shot("legacy")
        key("ctrl+s");time.sleep(.4)
        legacy=saved("LegacyProof.html")
        assert legacy.startswith("<!DOCTYPE html>") and "<body>\nOlder<br>Draft\n</body>" in legacy,legacy
        key("ctrl+z");key("ctrl+s");time.sleep(.4)
        assert saved("LegacyProof.html")=="Older<br>Draft"
        print("Toolbar selected and copied the entire report from Find. Code, Web, Rich and Text round trip passed.")
    finally:
        shot("last")
        assert "Traceback" not in desk.logs() and "Pacific-Native is running." in desk.logs(),desk.logs()
