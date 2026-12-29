"""PacificWeb's engine in a real window on a hidden desktop, used with a pointer, a wheel and a keyboard.

PACIFICWEB_LIB is the folder with libpacificweb.so, its helper and the program of bench.c.
"""
import base64
import http.server
import json
import os
from pathlib import Path
import queue
import ssl
import subprocess
import sys
import tempfile
import threading
import time
import unittest

from PIL import Image
PROJECT = Path(__file__).resolve().parents[2]
sys.path.insert(0,str(PROJECT))
from pacificpilot.sandbox import Sandbox

LIB = Path(os.environ.get("PACIFICWEB_LIB") or PROJECT/"web/build/lib")
X, Y = 150, 127    # where the page begins on the screen
DOT = base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAEklEQVR4nGP4z8CAFWEXHbQSACj/P8Fu7N9hAAAAAElFTkSuQmCC")

PAGES = {
    "/type": "<title>Type</title><body style='margin:0'><input id=i autofocus style='font:20px monospace;width:600px;margin:20px'><textarea id=t style='display:block;width:600px;height:200px'></textarea>"
             "<script>keys=[];addEventListener('keydown',e=>{keys.push([e.key,e.code,e.metaKey,e.ctrlKey,e.altKey,e.shiftKey]);if(e.metaKey&&e.key=='b')e.preventDefault()})</script>",
    "/long": "<title>Long</title><body style='margin:0;font:20px sans-serif'><p id=top>words to select here</p>"+"".join(f"<p>line {n}</p>" for n in range(300)),
    "/links": "<title>Links</title><body style='margin:0'><a id=a href=/second style='position:absolute;left:20px;top:20px;font:30px sans-serif'>A link</a><img src=/dot.png style='position:absolute;left:20px;top:100px;width:80px;height:80px'>"
              "<a href=/second target=_blank style='position:absolute;left:20px;top:220px;font:30px sans-serif'>New tab</a><button onclick='w=open(\"/second\",\"x\",\"width=420,height=310\")' style='position:absolute;left:20px;top:300px;width:200px;height:40px'>window</button>"
              "<a href='mailto:ann@example.com' style='position:absolute;left:20px;top:380px;font:30px sans-serif'>Mail</a><a href=/second title='About it' draggable=true style='position:absolute;left:300px;top:20px;font:30px sans-serif'>Drag</a>",
    "/second": "<title>Second</title><body style='background:#c03020'><script>if(opener)opener.told=1</script>two",
    "/form": "<title>Form</title><body style='margin:0'><input type=file id=f multiple accept='.png,image/jpeg' style='position:absolute;left:20px;top:20px'><select id=s style='position:absolute;left:20px;top:80px;width:200px;height:30px'><option>one<option>two<option>three</select>",
    "/tracked": "<title>Tracked</title><script>bad=good=0</script><script src='http://localhost:PORT/x.js' onerror='bad=1'></script><script src='/x.js' onload='good=1'></script>",
    "/frame": "<title>Frame</title><body style='margin:0'><iframe src='http://localhost:PORT/type' style='width:700px;height:300px;border:0'></iframe>",
}


class Site(http.server.BaseHTTPRequestHandler):
    asked = []

    def do_GET(self):
        path = self.path.partition("?")[0]
        Site.asked.append((path,dict(self.headers)))
        code, kind, more, body = 200, "text/html; charset=utf-8", {}, b""
        if path in PAGES:
            body = ("<!doctype html>"+PAGES[path].replace("PORT",str(self.server.server_port))).encode()
        elif path == "/dot.png":
            kind, body = "image/png", DOT
        elif path == "/x.js":
            kind, body = "text/javascript", b"1"
        elif path == "/cookie":
            more, body = {"Set-Cookie":"who=ann; Max-Age=9000"}, b"<!doctype html><title>Cookie</title>"
        elif path == "/file":
            kind, more, body = "application/octet-stream", {"Content-Disposition":'attachment; filename="../../evil name.bin"'}, b"x"*5000
        elif path == "/slow":
            kind, more = "application/octet-stream", {"Content-Disposition":'attachment; filename="slow.bin"',"Content-Length":"50000000"}
        elif path == "/locked":
            if self.headers.get("Authorization") == "Basic "+base64.b64encode(b"ann:secret").decode():
                body = b"<!doctype html><title>Inside</title>"
            else:
                code, more = 401, {"WWW-Authenticate":'Basic realm="The shed"'}
        else:
            code = 404
        self.send_response(code)
        self.send_header("Content-Type",kind)
        for name, value in more.items():
            self.send_header(name,value)
        if "Content-Length" not in more:
            self.send_header("Content-Length",str(len(body)))
        self.end_headers()
        try:
            self.wfile.write(body)
            if path == "/slow":
                for _ in range(100):
                    self.wfile.write(b"y"*20000)
                    time.sleep(.1)
        except OSError:
            pass

    def log_message(self, *_):
        pass


class Bench:
    def __init__(self, env, url="about:blank"):
        self.process = subprocess.Popen([str(LIB/"bench"),url],env=env,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=open(os.environ["BENCH_ERRORS"],"a") if "BENCH_ERRORS" in os.environ else subprocess.DEVNULL,text=True)
        self.lines, self.fresh = [], queue.Queue()
        threading.Thread(target=self.read,daemon=True).start()

    def read(self):
        for line in self.process.stdout:
            what, _, rest = line.rstrip("\n").partition("\t")
            rest = rest.encode("latin-1","backslashreplace").decode("unicode_escape").encode("latin-1","replace").decode("utf-8","replace")
            self.lines.append((what,rest))
            self.fresh.put((what,rest))

    def __call__(self, order):
        self.process.stdin.write(order+"\n")
        self.process.stdin.flush()

    def wait(self, what, has="", seconds=5):
        end = time.monotonic()+seconds
        while (left := end-time.monotonic()) > 0:
            try:
                name, rest = self.fresh.get(timeout=left)
            except queue.Empty:
                break
            if name == what and has in rest:
                return rest
        raise AssertionError(f"“{what}” with “{has}” didn't come. The last were {self.lines[-6:]}")

    def none(self, what, seconds=.4):
        time.sleep(seconds)
        while not self.fresh.empty():
            got = self.fresh.get()
            if got[0] == what:
                raise AssertionError(f"“{what}” came, but shouldn't: {got[1]}")

    def forget(self):
        while not self.fresh.empty():
            self.fresh.get()

    def end(self):
        if self.process.poll() is None:
            self.process.kill()
        self.process.wait()
        self.process.stdin.close()
        self.process.stdout.close()

    def run(self, code):
        self("run "+code)
        answer = self.wait("ran")
        if answer[0] != "=":
            raise AssertionError(f"{code}: {answer}")
        return json.loads(answer[2:])

    def until(self, code, wanted=True, seconds=4):
        end = time.monotonic()+seconds
        while (got := self.run(code)) != wanted:
            if time.monotonic() > end:
                raise AssertionError(f"{code} is {got!r}, not {wanted!r}")
            time.sleep(.05)

    def number(self, what):
        self("number "+what)
        return float(self.wait("number"))


class Engine(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.desk = Sandbox(width=1300,height=900,settings={"command_as_control":False})
        cls.addClassCleanup(cls.desk.stop)
        cls.server = http.server.ThreadingHTTPServer(("127.0.0.1",0),Site)
        threading.Thread(target=cls.server.serve_forever,daemon=True).start()
        cls.addClassCleanup(cls.server.server_close)
        cls.addClassCleanup(cls.server.shutdown)
        cls.at = f"http://127.0.0.1:{cls.server.server_port}"
        cls.files = Path(cls.desk.home)/"Downloads"
        cls.env = {**cls.desk.env,"BENCH_DOWNLOADS":str(cls.files),"BENCH_AGENT":"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.0.1 Safari/605.1.15"}

    def setUp(self):
        self.bench = Bench(self.env)
        self.addCleanup(self.bench.end)
        self.bench.wait("loading","2 ",20)
        self.desk("wait",window="PacificWeb bench",quiet=0)

    def open(self, path):
        self.bench.forget()
        self.bench("load "+self.at+path)
        self.bench.wait("loading","2 "+self.at)

    def click(self, x, y, **more):
        self.desk("click",x=X+x,y=Y+y,**more)

    def outside(self, *command, **more):
        """What a program of somebody else does."""
        return subprocess.run(command,env=self.desk.env,timeout=5,**(dict(stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL) if command[0] == "wl-copy" else dict(capture_output=True)),**more).stdout

    # ---- keys
    def test_typing(self):
        self.open("/type")
        self.click(200,35)
        self.desk("type",text="Hello, Wörld é! 12")
        self.bench.until("i.value","Hello, Wörld é! 12")
        self.assertEqual(self.bench.run("keys[0]"),["Shift","ShiftLeft",False,False,False,True])
        self.assertIn(["H","KeyH",False,False,False,True],self.bench.run("keys"))
        self.desk("key",keys="Tab")
        self.desk("type",text="a\nb")
        self.bench.until("t.value","a\nb")

    def test_editing_as_on_a_mac(self):
        self.open("/type")
        self.click(200,35)
        self.desk("type",text="one two three")
        self.desk("key",keys="alt+Left")
        self.bench.until("i.selectionStart",8)
        self.desk("key",keys="alt+shift+Left")
        self.bench.until("[i.selectionStart,i.selectionEnd]",[4,8])
        self.desk("key",keys="super+Left")
        self.bench.until("i.selectionStart",0)
        self.desk("key",keys="super+Right")
        self.desk("key",keys="alt+BackSpace")
        self.bench.until("i.value","one two ")
        self.desk("key",keys="super+BackSpace")
        self.bench.until("i.value","")
        self.assertIn(["ArrowLeft","ArrowLeft",False,False,True,False],self.bench.run("keys"),"the page sees the key as well")

    def test_whose_key_it_is(self):
        self.open("/type")
        self.click(200,35)
        for key in ("t","l","n"):
            self.desk("key",keys="super+"+key)
            self.bench.wait("app key",key)
        self.assertEqual(self.bench.run("keys.filter(k=>k[0]!='Meta').length"),0,"these never reach a page")
        self.desk("key",keys="super+k")
        self.bench.wait("app key","k")    # the page saw it first and didn't want it
        self.assertEqual(self.bench.run("keys.filter(k=>k[0]=='k').length"),1)
        self.desk("key",keys="super+b")
        self.bench.none("app key")        # this page uses it itself
        self.assertEqual(self.bench.run("keys.filter(k=>k[0]=='b').length"),1)

    def test_a_frame_of_another_site(self):
        self.open("/frame")
        self.click(200,35)
        self.desk("type",text="inside")
        self.bench("do select all"), self.bench("do copy")
        time.sleep(.5)
        self.assertEqual(self.outside("wl-paste","-n"),b"inside")

    # ---- the pointer
    def test_clicks(self):
        self.open("/long")
        self.click(30,32,count=2)
        self.bench.until("getSelection().toString().trim()","words")
        self.click(60,32,count=3)
        self.bench.until("getSelection().toString().trim()","words to select here")

    def test_links(self):
        self.open("/links")
        self.desk("move",x=X+60,y=Y+40)
        self.bench.wait("hover",self.at+"/second")
        self.click(60,40,button="right")
        menu = self.bench.wait("menu")
        self.assertIn("link="+self.at+"/second",menu)
        self.assertTrue(int(menu.split()[0])&1)
        self.click(60,140,hold=("ctrl",))
        menu = self.bench.wait("menu")
        self.assertIn("source="+self.at+"/dot.png",menu)
        self.assertTrue(int(menu.split()[0])&2)
        self.click(60,40,button="middle")
        self.bench.wait("open","2 "+self.at+"/second")
        self.click(60,40,hold=("super",))
        self.bench.wait("open","2 "+self.at+"/second")
        self.click(60,400)
        self.bench.wait("external","mailto:ann@example.com")
        self.click(60,40)
        self.bench.wait("loading","2 "+self.at+"/second")
        self.bench.wait("edge","c03020")
        self.bench("text history")
        self.assertIn("*",self.bench.wait("text"))
        self.bench("do back")
        self.bench.wait("loading","2 "+self.at+"/links")

    def test_wheel_step(self):
        self.open("/long")
        # Check the first scroll event in the page. Waiting for the test pointer
        # to return would hide a long easing animation on each wheel notch.
        self.bench.run("window.steps=[];addEventListener('scroll',()=>steps.push(scrollY));true")
        for clicks, target in ((1,120),(1,240),(-1,120)):
            self.bench.run("steps.length=0")
            self.desk("scroll",x=X+400,y=Y+300,clicks=clicks)
            self.bench.until("scrollY",target)
            self.assertEqual(self.bench.run("steps"),[target])

    def test_scrolling(self):
        self.open("/long")
        self.assertEqual(self.bench.run("innerWidth-document.documentElement.clientWidth"),0,"the scroll bar lies over the page")
        self.desk("scroll",x=X+400,y=Y+300,clicks=3)
        self.bench.until("scrollY",360)
        self.desk("look",path=str(LIB/"bar.png"))
        self.desk("move",x=X+994,y=Y+25)
        self.desk("drag",x=X+994,y=Y+25,to_x=X+994,to_y=Y+325)
        self.assertGreater(self.bench.run("scrollY"),3000)

    def test_selecting_from_a_list(self):
        self.open("/form")
        self.click(100,95)
        time.sleep(.4)
        self.desk("look",path=str(LIB/"list.png"))
        self.desk("key",keys="Down")
        self.desk("key",keys="Return")
        self.bench.until("s.value","two")

    # ---- other programs
    def test_clipboard(self):
        self.open("/long")
        self.click(30,32,count=2)
        self.bench("do copy")
        time.sleep(.6)
        self.assertEqual(self.outside("wl-paste","-n").strip(),b"words")
        self.assertIn(b"text/html",self.outside("wl-paste","-l"))
        self.bench.run("void(document.onclick=()=>navigator.clipboard.writeText('from a button'))")
        self.click(300,300)
        time.sleep(.6)
        self.assertEqual(self.outside("wl-paste","-n"),b"from a button")
        self.open("/type")
        self.click(200,35)
        self.outside("wl-copy","from outside")
        time.sleep(.3)
        self.bench("do paste")
        self.bench.until("i.value","from outside")
        self.bench.run("void addEventListener('paste',e=>{got=[...e.clipboardData.files].map(f=>f.type)})")
        self.outside("wl-copy","-t","image/png",input=DOT)
        time.sleep(.3)
        self.bench("do paste")
        self.bench.until("window.got",["image/png"])

    def test_paste_files(self):
        self.open("/type")
        self.click(200,35)
        self.bench.run("void addEventListener('paste',async e=>{e.preventDefault();const d=e.clipboardData;"
                       "window.extra=d.getData('text/plain')+d.getData('text/uri-list');"
                       "window.received=await Promise.all([...d.files].map(async f=>[f.name,await f.text()]))})")
        copy = Path(self.enterContext(tempfile.TemporaryDirectory(dir=self.desk.home)))
        files = [copy/"A #1.txt",copy/"B.txt"]
        for i,path in enumerate(files):
            path.write_text(str(i))
        self.outside("wl-copy","-t","text/uri-list",input="".join(p.as_uri()+"\r\n" for p in files).encode())
        time.sleep(.3)
        self.bench("do paste")
        self.bench.until("window.received",[[p.name,str(i)] for i,p in enumerate(files)])
        self.assertEqual(self.bench.run("window.extra"),"")
        self.bench.run("void(window.received=null)")
        self.desk("key",keys="ctrl+v")
        self.bench.until("window.received",[[p.name,str(i)] for i,p in enumerate(files)])

    def test_dragging_out(self):
        self.open("/links")
        self.bench.run("void document.querySelector('[draggable]').addEventListener('dragend',e=>{ended=e.dataTransfer.dropEffect})")
        self.desk("drag",x=X+330,y=Y+40,to_x=X+300,to_y=Y-18,seconds=.8)
        self.bench.until("window.ended","copy")
        self.bench("field")
        time.sleep(.2)
        self.desk("key",keys="ctrl+a"), self.desk("key",keys="ctrl+c")
        self.assertEqual(self.outside("wl-paste","-n").decode(),self.at+"/second")

    def test_dropping_in(self):
        """Within the page, and text of another widget."""
        self.open("/type")
        self.click(200,35)
        self.desk("type",text="drag me")
        self.bench("do select all")
        self.bench.until("i.selectionEnd-i.selectionStart",7)
        self.desk("drag",x=X+40,y=Y+36,to_x=X+200,to_y=Y+200,seconds=.6)
        self.bench.until("[i.value,t.value]",["","drag me"])
        self.bench("field")
        time.sleep(.2)
        self.desk("type",text="outside")
        self.desk("key",keys="ctrl+a")
        self.desk("drag",x=X+20,y=Y-18,to_x=X+300,to_y=Y+250,seconds=.6)
        self.bench.until("t.value.includes('outside')")

    # ---- questions
    def test_dialogs(self):
        self.open("/second")
        self.bench.run("void setTimeout(()=>{answer=prompt('Your name?','Bo')},1)")
        self.bench.wait("dialog","2 127.0.0.1: Your name? [Bo]")
        self.bench("yes Ann")
        self.bench.until("window.answer","Ann")
        self.bench.run("void setTimeout(()=>{sure=confirm('Sure?')},1)")
        self.bench.wait("dialog","1 127.0.0.1: Sure?")
        self.bench("no")
        self.bench.until("window.sure",False)

    def test_files(self):
        self.open("/form")
        self.click(60,32)
        asked = self.bench.wait("files")
        self.assertTrue(asked.startswith("1 "))
        self.assertIn(".png",asked)
        self.bench(f"yes {self.desk.home}/Documents/Notes.txt")
        self.bench.until("f.files[0]?.name","Notes.txt")

    def test_permission(self):
        self.open("/second")
        self.bench.run("void Notification.requestPermission().then(p=>{told=p})")
        self.bench.wait("permission","8 127.0.0.1")
        self.bench("no")
        self.bench.until("window.told","denied")

    def test_passwords_of_a_server(self):
        self.bench.forget()
        self.bench("load "+self.at+"/locked")
        self.bench.wait("sign_in","127.0.0.1 The shed 0")
        self.bench("no")

    def test_certificate(self):
        with tempfile.TemporaryDirectory() as folder:
            subprocess.run(["openssl","req","-x509","-newkey","rsa:2048","-nodes","-days","2","-subj","/CN=localhost","-keyout",f"{folder}/key","-out",f"{folder}/cert"],check=True,capture_output=True)
            server = http.server.ThreadingHTTPServer(("127.0.0.1",0),Site)
            context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            context.load_cert_chain(f"{folder}/cert",f"{folder}/key")
            server.socket = context.wrap_socket(server.socket,server_side=True)
            threading.Thread(target=server.serve_forever,daemon=True).start()
            self.addCleanup(server.shutdown)
            address = f"https://localhost:{server.server_port}/second"
            self.bench("load "+address)
            self.bench.wait("certificate",address)
            self.bench("yes")
            self.bench.wait("loading","2 "+address)
            self.assertEqual(self.bench.number("secure"),-1)

    # ---- windows, files, places
    def test_new_pages(self):
        self.open("/links")
        self.bench.run("void setTimeout(()=>open('/second'),5500)")    # long after the last click
        self.click(60,320)
        opened = self.bench.wait("opened","420 310")
        self.assertEqual(opened[0],"3")
        self.bench.until("window.told",1)
        self.click(60,240)
        self.assertEqual(self.bench.wait("opened")[0],"1")
        self.bench("show 1")
        self.bench.wait("edge","c03020")
        self.bench.until("document.adoptedStyleSheets.length",1)    # its scroll bars, and with them the scripts of the app
        self.bench("show 0")

    def test_downloads(self):
        self.open("/second")
        for name in ("_.._evil name.bin","_.._evil name-2.bin"):
            self.bench("save "+self.at+"/file")
            done = self.bench.wait("download"," 1 ",8)
            self.assertIn(str(self.files/name),done)
            self.assertEqual((self.files/name).stat().st_size,5000)
        self.assertEqual(sorted(p.name for p in self.files.iterdir()),["_.._evil name-2.bin","_.._evil name.bin"],"nothing else, and nothing outside")

    def test_private_and_clearing(self):
        self.open("/cookie")
        self.open("/second")
        self.assertEqual(Site.asked[-1][1].get("Cookie") or [a for a in Site.asked if a[0] == "/second"][-1][1].get("Cookie"),"who=ann")
        self.bench("private "+self.at+"/second")
        number = self.bench.wait("made")
        self.bench.wait("loading","2 ")
        self.assertIsNone([a for a in Site.asked if a[0] == "/second"][-1][1].get("Cookie"))
        self.bench("free "+number)
        self.bench("clear 127.0.0.1")
        self.bench.wait("cleared")
        self.open("/second")
        self.assertIsNone([a for a in Site.asked if a[0] == "/second"][-1][1].get("Cookie"))

    # ---- who it is, what it blocks, what it shows
    def test_identity(self):
        self.open("/second")
        size = self.bench.run("[innerWidth,innerHeight]")
        self.assertEqual(self.bench.run("[navigator.vendor,navigator.platform,'userAgentData' in navigator]"),["Apple Computer, Inc.","MacIntel",False])
        mine = [a for a in Site.asked if a[0] == "/second"][-1][1]
        self.assertTrue(mine["User-Agent"].endswith("Safari/605.1.15"))
        self.assertFalse([k for k in mine if k.lower().startswith("sec-ch-ua")])
        self.bench("set identity 1")
        self.bench.wait("loading","2 ")
        self.assertIn("iPhone",[a for a in Site.asked if a[0] == "/second"][-1][1]["User-Agent"])
        self.assertEqual(self.bench.run("[navigator.vendor,navigator.userAgent.includes('iPhone'),[innerWidth,innerHeight]]"),["Apple on iPhone",True,size],"the window stays as it is")
        self.bench("set identity 0")
        self.bench.wait("loading","2 ")
        self.assertEqual(self.bench.run("navigator.vendor"),"Apple Computer, Inc.")

    def test_blocking(self):
        self.bench("block localhost\\nads.example")
        self.open("/tracked")
        self.bench.until("[bad,good]",[1,1])
        self.assertEqual(self.bench.number("blocked"),1)
        self.bench("text blocked")
        self.assertEqual(self.bench.wait("text").strip(),"localhost")
        self.bench("block ")
        self.open("/tracked")
        self.bench.until("[bad,good]",[0,1])

    def test_dark(self):
        self.open("/second")
        ask = "matchMedia('(prefers-color-scheme: dark)').matches"
        self.assertFalse(self.bench.run(ask))
        self.bench("dark 1")
        self.bench.until(ask,True)
        with tempfile.TemporaryDirectory() as folder: # a page that says nothing about colours has black letters, so its ground stays white
            self.open("/second")
            self.bench(f"picture {folder}/a.png")
            self.bench.wait("picture")
            self.assertEqual(Image.open(f"{folder}/a.png").convert("RGB").getpixel((390,200)),(255,255,255))
        self.bench("dark 0")
        self.bench.until(ask,False)

    def test_find_and_zoom(self):
        self.open("/long")
        self.bench("find line 29")
        self.assertEqual(self.bench.wait("found"," 1").split()[0],"11")
        self.bench("set zoom 2")
        self.bench.until("innerWidth",500)
        self.bench("set zoom 1")
        self.bench.until("innerWidth",1000)

    def test_messages(self):
        self.open("/second")
        self.assertTrue(any(l[0] == "message" and l[1].startswith("early") for l in self.bench.lines))
        self.bench("run pacific.post('allowed',{a:1})")
        self.assertEqual(self.bench.wait("message","allowed"),'allowed 127.0.0.1 {"a":1}')
        self.bench("run pacific.post('early',{a:1})")
        self.bench.none("message")

    def test_paper_and_pictures(self):
        self.open("/second")
        with tempfile.TemporaryDirectory() as folder:
            self.bench(f"pdf {folder}/a.pdf")
            self.assertEqual(self.bench.wait("pdf"),"1")
            self.assertTrue(Path(folder,"a.pdf").read_bytes().startswith(b"%PDF"))
            time.sleep(.2)
            self.bench(f"picture {folder}/a.png")
            self.assertTrue(self.bench.wait("picture").startswith("400x"))

    def test_partial_frames_and_previews(self):
        self.open("/second")
        self.bench.wait("edge","c03020")
        self.bench.run("""document.body.innerHTML='<div id="patch" style="background:#4080e0;position:absolute;left:100px;top:100px;width:100px;height:100px;will-change:transform"></div>';true""")
        with tempfile.TemporaryDirectory() as folder:
            def pixels(left):
                # Test both the actual Wayland surface and the GPU-scaled preview.
                path = str(Path(folder)/"frame.png")
                end = time.monotonic()+3
                while True:
                    self.desk("look",path=path,cursor=False)
                    screen = Image.open(path).convert("RGB")
                    if screen.getpixel((X+left+50,Y+150)) == (64,128,224):
                        break
                    self.assertLess(time.monotonic(),end,"The updated rectangle did not reach the screen")
                self.bench("picture "+path)
                self.assertTrue(self.bench.wait("picture").startswith("400x"))
                small = Image.open(path).convert("RGB")
                for x in (150,350,550,750):
                    color = (64,128,224) if x == left+50 else (192,48,32)
                    self.assertEqual(screen.getpixel((X+x,Y+150)),color)
                    self.assertEqual(small.getpixel((round(x*.4),60)),color)
            pixels(100)
            for x in (300,500,700,100):
                self.bench.run(f"patch.style.transform='translateX({x-100}px)'")
                pixels(x)
        self.bench.run("document.body.style.background='#287448'")
        self.bench.wait("edge","287448")

    def test_whole_screen(self):
        self.open("/second")
        self.bench.run("void(document.onclick=()=>document.documentElement.requestFullscreen())")
        self.click(300,300)
        self.bench.wait("full","1")
        self.bench("do leave full screen")
        self.bench.wait("full","0")

    def test_trouble(self):
        self.bench.forget()
        self.bench("load http://127.0.0.1:9/")
        self.assertIn("127.0.0.1:9",self.bench.wait("failed"))
        self.open("/second")
        self.bench("load chrome://kill")    # its process ends, without a crash in the system's log
        self.bench.wait("crashed")
        self.open("/type")
        self.assertEqual(self.bench.run("document.title"),"Type")

    def test_inspector(self):
        self.open("/second")
        self.bench("inspect")
        self.desk("wait",window="DevTools",seconds=8)
        self.bench("quit")    # ends with it
        self.bench.wait("stopped",seconds=8)
        self.assertEqual(self.bench.process.wait(5),0)

    def test_end(self):
        self.bench.forget()
        self.bench("quit")
        self.bench.wait("stopped",seconds=8)
        self.assertEqual(self.bench.process.wait(5),0)
        self.assertFalse(list(Path(self.desk.env["XDG_RUNTIME_DIR"]).glob("pacificweb-*")),"also those of the windows that were killed before")


if __name__ == "__main__":
    unittest.main()
