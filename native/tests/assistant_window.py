"""python3 -IB native/tests/assistant_window.py Desktop Native evidence"""
import sys,time
from pathlib import Path
from PIL import Image,ImageChops
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

# Reply offline, saving exactly what passed through the CLI image boundary in the disposable home.
provider='''#!/usr/bin/python3
import sys,json
from pathlib import Path
request=json.loads(sys.stdin.read().splitlines()[-1])
index=len(request["completed"])
picture=Path(sys.argv[sys.argv.index("--image")+1])
(Path.home()/f"{index}.jpg").write_bytes(picture.read_bytes())
response=[dict(action="click",x=48,y=167,label="Press 7",observation="Calculator is open."),
          dict(action="finish",observation="Checked the display.",answer="Done.")][index]
Path(sys.argv[sys.argv.index("--output-last-message")+1]).write_text(json.dumps(response))
'''

out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)
settings={"aiModel":"codex","aiPrivate":0,"aiNoFacts":1,"loginApps":"math,assistant","titleBarTheme":"GrayAcrylic"}
with NativeSandbox(Path(sys.argv[2]).resolve(),width=1120,height=800,dark=False,settings=settings) as desk:
    stub=desk.home/".local/bin/codex"
    stub.parent.mkdir(parents=True,exist_ok=True)
    stub.write_text(provider)
    stub.chmod(0o700)
    def click(x,y,delay=.35):
        desk("click",x=x,y=y)
        time.sleep(delay)
    def shot(name):
        path=out/(name+".png")
        desk("look",path=str(path),cursor=False)
        return Image.open(path).convert("RGB")
    def picture(i):
        file=desk.home/f"{i}.jpg"
        for _ in range(60):
            if file.exists() and file.stat().st_size:
                return Image.open(file).convert("RGB")
            time.sleep(.1)
        raise AssertionError(desk.logs(25))
    desk.app("assistant")
    desk("type",text="/testapp Test the 7 key and check the result.")
    desk("key",keys="Return")
    time.sleep(.4)
    desk("key",keys="Return")
    time.sleep(.6)
    click(1067,499)
    click(289,314)
    click(1061,767)
    click(710,540,.7)
    shot("consent")
    assert not list(desk.home.glob("*.jpg"))
    click(613,432)
    before=picture(0)
    time.sleep(.8)
    shot("review")
    assert not (desk.home/"1.jpg").exists()
    click(985,14)
    after=picture(1)
    assert before.size==after.size==(358,348)
    diff=ImageChops.difference(before,after).convert("L").point(lambda v:255 if v>100 else 0)
    assert diff.crop((315,45,357,92)).getbbox(),diff.getbbox()
    time.sleep(1)
    result=shot("reply")
    for y in (326,426):
        assert result.getpixel((730,y))!=result.getpixel((730,y+40))
    # Edit restores the request. Stop at the next review before another click can arrive.
    click(1006,325)
    for i in (0,1):(desk.home/f"{i}.jpg").unlink()
    desk("key",keys="Return")
    time.sleep(.5)
    click(710,540,.7)
    click(613,432)
    picture(0)
    time.sleep(.7)
    click(1081,13,1.2)
    shot("stopped")
    assert not (desk.home/"1.jpg").exists()
    log=desk.logs(25)
    assert "Pacific-Native is running." in log and "Traceback" not in log,log
    print("One reviewed click changed the Calculator display. Stop blocked the next click.")
