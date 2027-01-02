"""python3 -IB native/tests/textedit_ai.py Desktop Native evidence. Requires a free LM Studio port."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread
import json,sys,time
from PIL import Image

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

out=Path(sys.argv[3])
out.mkdir(parents=True,exist_ok=True)
page='<!doctype html><style>body{background:#235499;color:white}</style><h1>Field notes</h1>'
requests=[]


class Fixture(BaseHTTPRequestHandler):
    def reply(self,data):
        body=json.dumps(data).encode()
        self.send_response(200)
        self.send_header("Content-Length",str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self,*args):pass

    def do_GET(self):
        self.reply({"data":[{"id":"test-writer"}]})

    def do_POST(self):
        system,user=json.loads(self.rfile.read(int(self.headers["Content-Length"])))["messages"]
        item=json.loads(user["content"])
        requests.append(item)
        if item["request"]=="Cancel me":time.sleep(1)
        reply=page if "HTML5" in system["content"] else "<p>Aside</p>" if "fragment" in system["content"] else "notes"
        if item.get("language")=="Python":
            reply="This is commentary about the code." if item["request"]=="Review" else json.dumps({
                "edits":[{"old":"return x - 1","new":"return x + 1"}],"note":"Use addition here."})
        self.reply({"choices":[{"finish_reason":"stop","message":{"role":"assistant","content":reply}}]})


def check(desk):
    root=desk.home/".local/share/pacific-native"
    def key(keys):desk("key",keys=keys)
    def click(x,y):desk("click",x=x,y=y)
    def type_in(text):desk("type",text=text)
    def shot(name):
        time.sleep(.24)
        path=out/(name+".png")
        desk("look",path=str(path),cursor=False)
        return Image.open(path).convert("RGB")
    def drafts(*expected):
        for _ in range(50):
            data=[f.read_bytes().partition(b"\n")[2].decode() for f in (root/"Unsaved").glob("[0-9]*")]
            if sorted(data)==sorted(expected):return
            time.sleep(.08)
        raise AssertionError((expected,data))
    def request(name,source):
        n=len(requests)
        type_in(name)
        click(879,616)
        for _ in range(60):
            if len(requests)>n:break
            time.sleep(.05)
        assert requests[n:]==[dict(request=name,source=source)],requests
    def tools(index):
        # TextEdit cascades each new window. Locate its blue toolbar button.
        image=shot("toolbar")
        blue=bytes((10,122,255))
        at=image.tobytes().find(blue*72)
        assert at>=0,"Missing Writing Tools or AI Design button"
        y,x=divmod(at//3,image.width)
        click(x+36,y+8)
        for _ in range(index+1):key("Down")
        key("Return")
    desk.app("textedit")
    type_in("Field log")
    for _ in range(3):key("shift+Left")
    shot("selection")
    tools(0)
    shot("edit")
    request("Improve","log")
    shot("suggestion")
    drafts("Field log")
    click(879,616)
    drafts("Field notes")
    key("ctrl+z");drafts("Field log")
    key("ctrl+y");drafts("Field notes")
    tools(0)
    request("Cancel me","Field notes")
    key("Escape");time.sleep(1.2)
    drafts("Field notes")
    tools(1)
    request("Blue page","Field notes")
    shot("design")
    click(443,616)
    time.sleep(1.6)
    assert shot("preview").getpixel((500,442))==(35,84,153)
    drafts("Field notes")
    key("Escape")
    click(879,616)
    shot("new-page")
    drafts("Field notes",page)
    # The new page has its own undo history.
    key("ctrl+z");drafts("Field notes")
    key("ctrl+y");drafts("Field notes",page)
    tools(1)
    request("Add aside","")
    shot("fragment")
    click(879,616)
    drafts("Field notes",page+"<p>Aside</p>")
    key("ctrl+z");drafts("Field notes",page)
    key("ctrl+s");type_in("Field.html");key("Return");time.sleep(.6)
    shot("saved")
    assert (root/"Documents/Field.html").read_text()==page
    drafts("Field notes")
    key("ctrl+n")
    tools(1)
    request("Blue page","")
    shot("blank")
    click(879,616)
    drafts("Field notes",page)
    key("ctrl+z")
    drafts("Field notes")
    print("Selection, cancellation, review, offline preview, blank and existing documents, fragment, undo, redo and saving passed.")


def code(desk):
    root=desk.home/".local/share/pacific-native"
    def key(k):desk("key",keys=k)
    def click(x,y):desk("click",x=x,y=y)
    def type_in(text):desk("type",text=text)
    def shot(name):
        time.sleep(.32)
        path=out/(name+".png")
        desk("look",path=str(path),scale=1,cursor=False)
        return Image.open(path).convert("RGB")
    def drafts(*expected):
        for _ in range(50):
            data=[]
            for f in (root/"Unsaved").glob("[0-9]*"):
                head,_,body=f.read_bytes().partition(b"\n")
                data.append(body[int(head.split(b"\t")[3]):].decode())
            if sorted(data)==sorted(expected):return
            time.sleep(.08)
        raise AssertionError((expected,data))
    def request(name,index=0):
        time.sleep(.8)
        image=shot("code")
        at=image.tobytes().find(bytes((10,122,255))*72)
        assert at>=0
        y,x=divmod(at//3,image.width)
        click(x+36,y+8)
        for _ in range(index+1):key("Down")
        key("Return")
        type_in(name)
        n=len(requests)
        click(878,616)
        for _ in range(60):
            if len(requests)>n:break
            time.sleep(.05)
        assert requests[n:]==[dict(request=name,source=before,language="Python",whole=True)],requests
        shot(name)
    desk.app("textedit")
    initial="import io\n\ndef increment(x):\n    return x - 1"
    before=initial+"\n    "
    after=before.replace("x - 1","x + 1")
    type_in(initial)
    key("ctrl+s");time.sleep(.4);type_in("increment.py");key("Return");time.sleep(.55)
    file=root/"Documents/increment.py"
    assert file.read_text()==initial
    key("ctrl+l");type_in("3");key("Return");key("End");key("Return")
    drafts("import io\n\ndef increment(x):\n    \n    return x - 1")
    key("ctrl+z");drafts()
    key("ctrl+a");key("Tab");key("shift+Tab");key("Right")
    key("ctrl+a");key("ctrl+slash");drafts("# import io\n\n# def increment(x):\n    # return x - 1")
    key("ctrl+z");drafts()
    key("ctrl+a");key("Right");type_in("\n");drafts(before)
    request("Explain",1)
    click(878,616);key("Escape");drafts(before)
    request("Review")
    click(878,616);key("Escape");drafts(before)
    request("Fix")
    key("Return");drafts(before)
    assert not list((root/"Editor Backups").glob("[0-9]*"))
    backup=root/"Editor Backups"
    backup.mkdir(exist_ok=True,mode=0o700)
    (backup/"next").mkdir()
    click(878,616);shot("blocked");drafts(before)
    (backup/"next").rmdir()
    click(878,616);drafts(after)
    copies=list(backup.glob("[0-9]*"))
    assert len(copies)==1 and copies[0].read_bytes().partition(b"\n")[2]==before.encode()
    assert file.read_text()==initial
    key("ctrl+z");drafts(before);key("ctrl+y");drafts(after)
    key("ctrl+s");time.sleep(.4);drafts()
    assert file.read_text()==after
    key("ctrl+w");time.sleep(.35);key("super+space");type_in("increment.py");time.sleep(.45);key("Return")
    shot("reopened")
    click(165,13);shot("menu")
    key("Down");key("Return")
    shot("restore");drafts(before)
    key("ctrl+z");drafts()
    assert file.read_text()==after
    key("ctrl+a");type_in("Unrelated reply");drafts("Unrelated reply")
    click(165,13);click(239,110);time.sleep(.35);drafts()
    key("ctrl+z");drafts("Unrelated reply")
    key("ctrl+w");time.sleep(.38)
    newer="import io\n\n# Updated on disk\n"
    file.write_text(newer)
    key("super+space");type_in("increment.py");time.sleep(.45);key("Return")
    shot("newer")
    key("ctrl+a");key("Right");type_in("# current")
    drafts("Unrelated reply",newer+"# current")
    assert file.read_text()==newer
    print("Code editing, rejected prose, explicit commit, backup failure, undo, redo, save, reopen, restore, revert and stale draft isolation passed.")

with ThreadingHTTPServer(("localhost",1234),Fixture) as server:
    Thread(target=server.serve_forever,daemon=True).start()
    settings={"titleBarTheme":"Standard","dock_hide":1,"reduceMotion":1,"aiModel":"lmstudio","aiPrivate":1}
    scale=int(sys.argv[4]) if len(sys.argv)>4 else 1
    with NativeSandbox(Path(sys.argv[2]),width=1120*scale,height=800*scale,scale=scale,dark=scale>1,settings=settings) as desk:
        try:(code if len(sys.argv)>4 else check)(desk)
        finally:
            desk("look",path=str(out/"last.png"),cursor=False)
            logs=desk.logs()
            assert "Pacific-Native is running." in logs and "Traceback" not in logs,logs
    server.shutdown()
