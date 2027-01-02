"""Run against a built Native worktree with the Desktop checkout and a disposable screenshot directory as arguments."""
import sys,time
from pathlib import Path
from PIL import Image
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

project=Path(__file__).resolve().parents[2]
out=Path(sys.argv[2]).resolve()
out.mkdir(exist_ok=True)
settings=dict(titleBarTheme="Standard",reduceMotion=1,aiModel="codex",aiNoFacts=1,aiNoWeekly=1)
with NativeSandbox(project,width=1280,height=870,dark=False,settings=settings) as desk:
    def key(keys):desk("key",keys=keys)
    def click(x,y):desk("click",x=x,y=y)
    def shot(name):
        desk("wait",seconds=3,quiet=.55)
        path=out/(name+".png")
        desk("look",path=str(path),cursor=False)
        with Image.open(path) as im:return im.convert("RGB")
    stub=desk.home/".local/bin/codex"
    stub.parent.mkdir(parents=True,exist_ok=True)
    stub.write_text('''#!/usr/bin/python3 -I
import sys,json,uuid
from pathlib import Path
from PIL import Image
home=Path.home()
text=sys.stdin.read()
if "--json" in sys.argv:
    (home/"image").write_text(text)
    thread=str(uuid.uuid4())
    where=home/".codex"/"generated_images"/thread
    where.mkdir(parents=True)
    Image.new("RGB",(600,500),"#158080").save(where/"picture.png")
    print(json.dumps(dict(type="thread.started",thread_id=thread)))
    print(json.dumps(dict(type="item.completed",item=dict(type="agent_message",text="Omit this."))))
else:
    (home/"plot").write_text(text)
    plot=dict(title="Velocity",x="Time (s)",y="Speed (m/s)",basis="provided",source="Given values",
        series=[dict(name="Sample",kind="line",points=[[0,3],[1,1],[4,0]])],explanation="The speed falls most rapidly at first.")
    Path(sys.argv[sys.argv.index("--output-last-message")+1]).write_text(json.dumps(plot))
''')
    stub.chmod(0o700)
    desk.app("assistant")
    desk("type",text="/plot Velocity for (0,3), (1,1), (4,0)")
    key("Return");shot("confirm");key("Escape")
    assert not (desk.home/"plot").exists()
    key("Return");key("space");key("Return")
    graph=shot("graph")
    assert "Include a string field" in (desk.home/"plot").read_text()
    key("space")
    hidden=shot("hidden")
    assert graph.crop((400,820,536,855)).tobytes()!=hidden.crop((400,820,536,855)).tobytes()
    click(1192,844)
    picture=desk.home/".local/share/pacific-native/Pictures/Academic graph.png"
    until=time.monotonic()+3
    while not picture.exists() and time.monotonic()<until:time.sleep(.05)
    with Image.open(picture) as im:assert im.size==(1920,1200)
    key("Escape");shot("chat");click(675,403);shot("reopened")
    key("Escape")
    desk("type",text="/cartoon A teal sky")
    key("Return");key("Return")
    image=shot("cartoon")
    request=(desk.home/"image").read_text()
    assert "cartoon" in request and "Do not add explanatory prose" in request and "Velocity" not in request
    assert image.getpixel((830,525))==(21,128,128)
    key("Escape")
    assert "Traceback" not in desk.logs() and "Pacific-Native is running." in desk.logs(),desk.logs()
print("Cancelled and confirmed plot, text toggle, full PNG, reopening and illustration-only request passed.")
