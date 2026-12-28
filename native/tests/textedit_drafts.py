"""python3 -IB native/tests/textedit_drafts.py Desktop Native evidence [scale]"""
from pathlib import Path
import sys,time

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3])
out.mkdir(parents=True,exist_ok=True)
scale=int(sys.argv[4]) if len(sys.argv)>4 else 1
settings=dict(titleBarTheme="Standard",dock_hide=1,reduceMotion=1,aiNoWeekly=1,logoStill=1)

def check(d):
    data=d.home/".local/share/pacific-native"
    def shot(name):
        time.sleep(.28)
        d("look",path=str(out/(name+".png")),scale=1,cursor=False)
    def key(s):d("key",keys=s)
    def click(x,y):d("click",x=x,y=y)
    def write(text):d("type",text=text)
    def read():
        result=[]
        for p in (data/"Unsaved").glob("[0-9]*"):
            head,_,body=p.read_bytes().partition(b"\n")
            cols=head.decode().split("\t")
            assert cols[0]=="3" and len(cols)==11 and len(body)==int(cols[3])+int(cols[4])
            assert p.stat().st_mode & 0o077==0
            result.append((cols[5],cols[9],body[int(cols[3]):].decode()))
        return sorted(result)
    def expect(*rows):
        for _ in range(60):
            actual=read()
            if actual==sorted(rows):return
            time.sleep(.08)
        raise AssertionError((actual,rows))
    def open_app():
        d.app("textedit");time.sleep(.55)
    original="The harbor is quiet. Harbor harbor. A harbormaster."
    def first(body=original,state="open"):return "Untitled",state,body
    open_app()
    write(original)
    expect(first())
    key("super+f");write("harbor");key("Return");key("shift+Return")
    key("Tab");write("bay")
    click(370,300);click(260,300)
    shot("find")
    click(815,329)
    expect(first("The bay is quiet. Harbor bay. A harbormaster."))
    shot("replaced")
    key("super+z");expect(first())
    key("Escape")
    click(342,192);shot("drawer")
    click(400,264);click(450,315)
    key("ctrl+a");write("Tide notes");key("Return")
    named=("Tide notes","open",original)
    expect(named)
    click(400,264);click(450,338)
    copy=("Tide notes copy","closed",original)
    expect(named,copy)
    click(400,264);click(450,371);shot("confirm")
    key("Return");expect(named,copy)
    click(400,264);click(450,371);click(620,487)
    expect(named)
    key("super+w")
    kept=("Tide notes","closed",original)
    expect(kept)
    open_app();shot("reopened")
    click(315,272);expect(named)
    key("ctrl+f");write("harbor");key("Tab");write("sea")
    shot("with-drawer")
    key("Escape");click(400,229);write("Another idea");key("super+q")
    expect(kept,first("Another idea","closed"))
    shot("quit")
    print("Case and word filters, Replace All, Undo, rename, duplicate, cancel, delete, close, reopen, immediate quit passed.",flush=True)

def original_file(d):
    data=d.home/".local/share/pacific-native"
    d.app("textedit");time.sleep(.45)
    d("type",text="Saved on disk");d("key",keys="ctrl+s");time.sleep(.5)
    d("type",text="Sample.txt");d("key",keys="Return")
    f=data/"Documents/Sample.txt"
    for _ in range(50):
        if f.is_file():break
        time.sleep(.08)
    assert f.read_text()=="Saved on disk"
    d("key",keys="ctrl+a");d("type",text="Only in the draft")
    d("key",keys="ctrl+w");time.sleep(.5)
    drafts=list((data/"Unsaved").glob("[0-9]*"))
    assert len(drafts)==1 and drafts[0].read_bytes().endswith(b"closed\t17\nSaved on diskOnly in the draft")
    assert f.read_text()=="Saved on disk"
    d.app("textedit");time.sleep(.6)
    d("click",x=315,y=272);time.sleep(.4)
    d("key",keys="ctrl+s");time.sleep(.6)
    assert f.read_text()=="Only in the draft" and not drafts[0].exists()
    print("Closing kept the original. Explicit Save committed the reopened draft.",flush=True)

def write_failure(d):
    d.app("textedit");time.sleep(.4)
    storage=d.home/".local/share/pacific-native/Unsaved"
    obstacle=storage/"next"
    obstacle.mkdir()
    d("type",text="Original content")
    d("key",keys="ctrl+w");time.sleep(.45)
    assert not list(storage.glob("[0-9]*"))
    d("look",path=str(out/"failed-write.png"),scale=1,cursor=False)
    obstacle.rmdir()
    d("type",text=" is safe")
    d("key",keys="ctrl+w");time.sleep(.45)
    files=list(storage.glob("[0-9]*"))
    assert len(files)==1 and files[0].read_bytes().endswith(b"closed\t24\nOriginal content is safe")
    d.app("textedit");time.sleep(.5)
    d("drag",x=878,y=515,to_x=696,to_y=515,seconds=.38)
    time.sleep(.4)
    d("look",path=str(out/"narrow.png"),scale=1,cursor=False)
    d("click",x=315,y=272);time.sleep(.42)
    d("key",keys="ctrl+f");d("type",text="safe")
    d("key",keys="Tab");time.sleep(.4)
    d("look",path=str(out/"narrow-search.png"),scale=1,cursor=False)
    print("Blocked write prevented close. A retry saved the complete text.",flush=True)

for run in (check,original_file,write_failure):
    with NativeSandbox(Path(sys.argv[2]),width=1120*scale,height=800*scale,scale=scale,dark=scale==1,settings=settings) as desk:
        try:run(desk)
        finally:
            log=desk.logs()
            print(log[-500:],flush=True)
            assert "Traceback" not in log and "Pacific-Native is running." in log
