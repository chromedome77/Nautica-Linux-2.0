"""Pacific Browser on a hidden desktop, used with a pointer and a keyboard.

PACIFIC_BROWSER is the folder that browser/build.py made. Every test has a desktop, a home folder and a browser of its own.
"""
import atexit
import base64
import http.server
import json
import os
from pathlib import Path
import socket
import sqlite3
import ssl
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import urllib.parse

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT))
from pacificpilot.sandbox import Sandbox

APP = Path(os.environ.get("PACIFIC_BROWSER","/usr/lib/pacific-browser"))
# With PACIFIC_TEST_LIMITS=1 it starts behind Disk Access, as it does on a desktop where that is on
START = [*(["/usr/bin/python3","-I",str(ROOT/"extensions/disk-access/sandbox.py"),"org.pacific.WebBrowser","--"] if os.environ.get("PACIFIC_TEST_LIMITS") else []),str(APP/"PacificBrowser")]
LONG = "".join(f"<p>The sea is calm tonight, the tide is full, the moon lies fair upon the straits, part {n} of the poem. On the far coast the light gleams and is gone.</p>" for n in range(30))
PAGES = {
    "/one": "<title>One</title><style>body{margin:0;background:#204060;color:#fff;font:20px sans-serif}</style><a href=/two style='position:absolute;left:20px;top:20px;font-size:40px;color:#fff'>to two</a>"
            "<a href=/two target=_blank style='position:absolute;left:20px;top:120px;font-size:40px;color:#fff'>new tab</a><a href=/file style='position:absolute;left:20px;top:220px;font-size:40px;color:#fff'>a file</a>"
            "<button onclick='open(\"/two\",\"w\",\"width=400,height=300\")' style='position:absolute;left:20px;top:320px;width:200px;height:50px'>window</button>",
    "/two": "<title>Two</title><body style='background:#f0f0f0'><h1>Two</h1>",
    "/three": "<title>Three</title><h1>Three</h1>",
    "/story": f"<title>The Sea at Night</title><article><h1>The Sea at Night</h1>{LONG}</article>",
    "/sign": "<title>Sign In</title><form action=/in method=post><input name=user autocomplete=username autofocus style='position:absolute;left:20px;top:20px;width:200px;height:30px'>"
             "<input type=password name=pass style='position:absolute;left:20px;top:70px;width:200px;height:30px'><button style='position:absolute;left:20px;top:120px;width:200px;height:30px'>Sign In</button></form>",
    "/watched": "<title>Watched</title><script src=https://www.google-analytics.com/analytics.js></script><script src=https://connect.facebook.net/x.js></script>",
    # Two areas that stay empty, one of them in a wrapper, one with a picture, one that is filled later, and boxes that only sound like it
    "/ads": "<title>Ads</title><style>.ad-slot{min-height:200px;border-top:1px solid}.ad-slot:before{content:'Advertisement'}#wrap{padding:20px}.header-shadow{height:60px}</style>"
            "<div id=wrap><div class=ad-slot id=empty><div style='display:none'>Ad Feedback</div></div></div>"
            "<div class=ad-slot id=framed>Advertisement<iframe src=https://ad.doubleclick.net/x width=300 height=200></iframe></div>"
            "<div class=ad-slot id=own><img src=\"data:image/svg+xml,<svg xmlns='http://www.w3.org/2000/svg' width='50' height='50'><rect width='50' height='50'/></svg>\"></div><div class=ad-slot id=late></div>"
            "<div class=header-shadow id=shadow></div><div class=upload-area id=upload style='height:60px'></div>"
            # Room that a header keeps, words that can't be seen yet, and a name in a line of text
            "<header id=top style='min-height:200px'><div class=ad-slot></div><nav>Menu</nav></header>"
            "<div class=ad-bar id=bar style='height:48px'><span style='visibility:hidden'>Shop Now</span></div><p>Text<span id=some_ads>]</span></p>"
            "<script>const h=()=>['wrap','framed','own','late','shadow','upload','top','bar','some_ads'].map(i=>document.getElementById(i).offsetHeight>(i==='top'?100:0)?1:0).join('');let been='';"
            "setInterval(()=>{const n=h();if(n==='001011011'&&!been){been=n;late.innerHTML='<b>Buy now</b>'}document.title='Ads '+(been?been+' ':'')+n},100)</script>",
    "/agent": "<title>Agent</title><script>document.title=(navigator.userAgent.includes('iPhone')?'phone':navigator.vendor.includes('Apple')&&/Version.*Safari/.test(navigator.userAgent)&&!window.chrome?'safari':'other')+' '+innerWidth</script>",
    "/stays": "<title>Stays</title><body>Text<script>addEventListener('beforeunload',e=>e.preventDefault())</script>",
}
DOT = base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")


class Site(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        path, kind, more, body, code = self.path.partition("?")[0], "text/html; charset=utf-8", {}, b"", 200
        if path in PAGES:
            body = ("<!doctype html>"+PAGES[path]).encode()
        elif path == "/favicon.ico":
            kind, body = "image/png", DOT
        elif path == "/file":
            kind, more, body = "application/octet-stream", {"Content-Disposition":'attachment; filename="notes.bin"'}, b"x"*5000
        else:
            code = 404
        self.answer(code,kind,body,more)

    def do_POST(self):
        said = " ".join(v for _, v in urllib.parse.parse_qsl(self.rfile.read(int(self.headers.get("Content-Length") or 0)).decode()))
        self.answer(200,"text/html; charset=utf-8",f"<!doctype html><title>Inside {said}</title><h1>Inside</h1>".encode(),{})

    def answer(self, code, kind, body, more):
        self.send_response(code)
        for name, value in {"Content-Type":kind,"Content-Length":str(len(body)),**more}.items():
            self.send_header(name,value)
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_):
        pass


def free(seconds=150):
    """One hidden desktop with graphics at a time. More of them were too much for the NVIDIA driver."""
    end = time.monotonic()+seconds
    while subprocess.run(["pgrep","-f","labwc -C /tmp/pacific-pilot-"],stdout=subprocess.DEVNULL).returncode == 0:
        if time.monotonic() > end:
            raise unittest.SkipTest("another test desktop is still running")
        time.sleep(.3)


class Browser(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not (APP/"PacificBrowser").is_file():
            raise unittest.SkipTest("PACIFIC_BROWSER isn't set")
        cls.server = http.server.ThreadingHTTPServer(("127.0.0.1",0),Site)
        threading.Thread(target=cls.server.serve_forever,daemon=True).start()
        cls.at = f"http://127.0.0.1:{cls.server.server_port}"

    @classmethod
    def tearDownClass(cls):
        if hasattr(cls,"server"):
            cls.server.shutdown()
            cls.server.server_close()

    def setUp(self):
        free()
        self.desk = Sandbox(width=1300,height=900,settings={"command_as_control":False})
        atexit.register(self.desk.stop)    # also when the run is cut off
        self.addCleanup(lambda:(self.desk.stop(),atexit.unregister(self.desk.stop)))
        self.home = Path(self.desk.env["HOME"])
        self.env = {**self.desk.env,"PACIFIC_TEST":"1"}
        self.process = None
        self.addCleanup(self.end)

    def end(self):
        if self.process and self.process.poll() is None:
            self.process.terminate()
            try:
                self.process.wait(6)
            except subprocess.TimeoutExpired:
                self.process.kill()
                self.process.wait()

    def start(self, *words, pages=()):
        self.process = subprocess.Popen([*START,*words,*[self.at+p for p in pages]],env=self.env,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        self.until(lambda n:n["windows"] and all(not t["loading"] for t in n["windows"][n["front"]]["tabs"]),12)

    def ask(self, what):
        for path in Path(self.desk.env["XDG_RUNTIME_DIR"]).glob("pacific-browser-*"):
            if path.suffix != ".lock":
                with socket.socket(socket.AF_UNIX) as s:
                    try:
                        s.connect(str(path))
                        s.sendall(json.dumps(what).encode())
                        return True
                    except OSError:
                        pass
        return False

    def news(self):
        file = self.home/"news.json"
        file.unlink(missing_ok=True)
        if self.ask({"say":str(file)}):
            for _ in range(200):
                if file.exists():
                    return json.loads(file.read_text())
                time.sleep(.01)
        return {"windows":[],"front":-1,"downloads":[]}

    def until(self, right, seconds=6):
        end = time.monotonic()+seconds
        while True:
            n = self.news()
            try:
                if right(n):
                    return n
            except (IndexError,KeyError):
                pass
            if time.monotonic() > end:
                raise AssertionError("This isn't what was expected: "+json.dumps(n)[:1500])
            time.sleep(.05)

    def front(self, n=None):
        n = n or self.news()
        return n["windows"][n["front"]]

    def titles(self, wanted, current=None):
        n = self.until(lambda n:[t["title"] for t in self.front(n)["tabs"]] == wanted and (current is None or self.front(n)["current"] == current))
        return self.front(n)

    def key(self, *keys):
        for k in keys:
            self.desk("key",keys=k)

    def go(self, text, title=None):
        self.key("super+l")
        self.until(lambda n:self.front(n)["editing"])
        self.desk("type",text=text)
        self.key("Return")
        if title:
            self.until(lambda n:(lambda f:f["tabs"][f["current"]]["title"])(self.front(n)) == title)

    def click(self, x, y, **more):
        """In the page. The window is where the desktop put it."""
        w = self.front()
        left, top = self.corner()
        self.desk("click",x=left+w["stage"][0]+x,y=top+w["stage"][1]+y,**more)

    def corner(self):
        return 60, 32

    def bar(self, part, x, y=18, **more):
        r, (left, top) = self.front()[part], self.corner()
        self.desk("click",x=left+r[0]+(x if x >= 0 else r[2]+x),y=top+r[1]+y,**more)

    # ---- pages
    def test_goes_to_addresses(self):
        self.start()
        self.assertTrue(self.front()["editing"])    # the new window waits for an address
        self.go(f"127.0.0.1:{self.server.server_port}/one","One")
        self.click(100,40)
        self.until(lambda n:self.front(n)["tabs"][0]["title"] == "Two")
        self.key("super+bracketleft")
        self.until(lambda n:self.front(n)["tabs"][0]["title"] == "One" and self.front(n)["tabs"][0]["forward"])
        self.key("super+bracketright")
        self.until(lambda n:self.front(n)["tabs"][0]["title"] == "Two")
        self.key("super+l")
        self.desk("type",text="127.0.0.1:%d/on"%self.server.server_port)    # it was there before, so it is completed
        self.until(lambda n:self.front(n)["rest"].startswith("e") and self.front(n)["suggested"])
        self.key("Return")
        self.until(lambda n:self.front(n)["tabs"][0]["title"] == "One")

    def test_local_documents_and_system_locations(self):
        doc = self.home/"Documents"/"Local document.html"
        doc.write_text("<!doctype html><title>Local document</title><h1>Hello</h1>")
        link = self.home/"Documents"/"Outside"
        link.symlink_to(self.home.parent)
        secret = self.home/".private.html"
        secret.write_text("<title>Hidden</title>")
        self.start("file:///")
        def denied(n):
            return self.front(n)["tabs"][0]["problem"] == "This Location Is Restricted"
        self.until(denied)
        for path in ["/etc/", "file:///usr/", "view-source:file:///", str(link), secret.as_uri(),
                     "file:///unavailable/local-file", "/does-not-exist/private.txt"]:
            self.go(doc.as_uri(), "Local document")
            self.go(path)
            self.until(denied)
            self.assertFalse(self.front()["suggested"])
        self.go("~/Documents/Local document.html","Local document")
        self.go(self.at+"/one","One")

    def test_failed_page(self):
        self.start(pages=["/one"])
        self.go("127.0.0.1:99")
        self.until(lambda n:"Can’t Connect" in self.front(n)["tabs"][0]["problem"])
        self.key("super+bracketleft")
        self.until(lambda n:self.front(n)["tabs"][0]["title"] == "One" and not self.front(n)["tabs"][0]["problem"])

    def test_bad_certificate(self):
        with tempfile.TemporaryDirectory() as folder:
            subprocess.run(["openssl","req","-x509","-newkey","rsa:2048","-nodes","-days","2","-subj","/CN=localhost","-keyout",f"{folder}/key","-out",f"{folder}/cert"],check=True,capture_output=True)
            safe = http.server.ThreadingHTTPServer(("127.0.0.1",0),Site)
            context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            context.load_cert_chain(f"{folder}/cert",f"{folder}/key")
            safe.socket = context.wrap_socket(safe.socket,server_side=True)
            threading.Thread(target=safe.serve_forever,daemon=True).start()
            self.addCleanup(safe.server_close)
            self.addCleanup(safe.shutdown)
            self.start(f"https://127.0.0.1:{safe.server_port}/two")
            self.until(lambda n:self.front(n)["tabs"][0]["problem"] == "This Connection Is Not Private")

    def test_reader_and_find(self):
        self.start(pages=["/story"])
        self.until(lambda n:self.front(n)["tabs"][0]["readable"])
        time.sleep(.4)    # for the menus
        self.key("super+shift+r")
        self.until(lambda n:self.front(n)["tabs"][0]["reading"])
        time.sleep(.4)
        self.key("super+shift+r")
        self.until(lambda n:not self.front(n)["tabs"][0]["reading"])
        self.key("super+f")
        self.until(lambda n:self.front(n)["finding"])
        self.desk("type",text="part 2 of")
        self.key("Escape")
        self.until(lambda n:not self.front(n)["finding"])

    def test_taken_for_safari_and_iphone(self):
        self.start(pages=["/agent"])
        name, wide = self.until(lambda n:" " in self.front(n)["tabs"][0]["title"])["windows"][0]["tabs"][0]["title"].split()
        self.assertEqual(name,"safari")
        self.ask({"identity":1})
        # The site hears of an iPhone, and the page keeps its size.
        self.titles([f"phone {wide}"])

    def test_trackers(self):
        self.start(pages=["/watched"])
        self.until(lambda n:self.front(n)["tabs"][0]["blocked"] == 2)

    def test_empty_advertisements_are_hidden(self):
        self.start(pages=["/ads"])
        # Empty ones go, the rest stays. Something that arrives late brings its area back.
        self.until(lambda n:self.front(n)["tabs"][0]["title"] == "Ads 001011011 001111011",12)

    def test_advertisements_stay_without_blocking(self):
        (self.home/".config/PacificBrowser.plist").write_text('<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>Blocks</key><false/></dict></plist>')
        self.start(pages=["/ads"])
        time.sleep(4)
        self.assertEqual(self.front()["tabs"][0]["title"],"Ads 111111111")

    # ---- tabs and windows
    def test_tabs(self):
        self.start(pages=["/one","/two"])
        self.titles(["One","Two"],0)
        self.key("ctrl+Tab")
        self.titles(["One","Two"],1)
        self.key("ctrl+shift+Tab")
        self.titles(["One","Two"],0)
        self.click(100,140)    # opens in a new tab
        self.titles(["One","Two","Two"],1)
        self.key("super+w")
        self.titles(["One","Two"],0)
        self.key("super+w")
        self.titles(["Two"],0)
        self.key("super+shift+t")
        self.titles(["Two","One"],1)
        self.key("super+t")
        self.until(lambda n:len(self.front(n)["tabs"]) == 3 and self.front(n)["editing"])

    def test_tab_into_a_window_of_its_own(self):
        self.start(pages=["/one","/two"])
        r, (left, top) = self.titles(["One","Two"],0)["row"], self.corner()
        self.desk("drag",x=left+r[0]+100,y=top+r[1]+16,to_x=600,to_y=560,seconds=.6)
        n = self.until(lambda n:sorted([t["title"] for t in w["tabs"]] for w in n["windows"]) == [["One"],["Two"]])
        self.assertEqual(len(n["windows"]),2)
        time.sleep(.5)
        self.desk("look",path=str(self.home/"a.png"))
        from PIL import Image
        self.assertEqual(Image.open(self.home/"a.png").convert("RGB").getpixel((900,500)),(0x20,0x40,0x60))    # its page came along

    def test_window_of_a_page(self):
        self.start(pages=["/one"])
        self.click(100,345)
        self.until(lambda n:any(w["popup"] and w["tabs"][0]["title"] == "Two" for w in n["windows"]))
        self.key("super+w")
        self.until(lambda n:len(n["windows"]) == 1)
        self.assertIsNone(self.process.poll())

    def test_overview_and_sidebar(self):
        self.start(pages=["/one","/two"])
        self.key("super+shift+backslash")
        self.until(lambda n:self.front(n)["overview"])
        self.key("Escape")
        self.until(lambda n:not self.front(n)["overview"])
        self.key("super+shift+l")
        self.until(lambda n:self.front(n)["sidebar"] and self.front(n)["stage"][0] > 150)

    def test_comes_back(self):
        """Both windows, also when ⌘Q comes right after a page was opened."""
        self.start(pages=["/one","/two"])
        self.key("super+n")
        self.until(lambda n:len(n["windows"]) == 2 and self.front(n)["editing"])
        self.desk("type",text=self.at+"/three")
        self.key("Return")
        self.until(lambda n:self.front(n)["tabs"][0]["title"] == "Three")
        self.key("super+q")
        self.assertEqual(self.process.wait(6),0)
        self.start()
        n = self.until(lambda n:sorted([t["title"] for t in w["tabs"]] for w in n["windows"]) == [["One","Two"],["Three"]])
        self.assertEqual(self.front(n)["tabs"][0]["title"],"Three")

    def test_second_start(self):
        self.start(pages=["/one"])
        other = subprocess.run([*START,self.at+"/two"],env=self.env,timeout=8,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        self.assertEqual(other.returncode,0)
        self.titles(["One","Two"],1)
        subprocess.run([*START,"--incognito"],env=self.env,timeout=8,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        self.until(lambda n:len(n["windows"]) == 2 and self.front(n)["private"])

    def test_unsaved_page_asks(self):
        self.start(pages=["/stays"])
        self.click(200,200)
        self.desk("type",text="x")
        self.key("super+w")
        time.sleep(.8)
        self.assertIsNone(self.process.poll())
        self.assertEqual(len(self.news()["windows"]),1)

    # ---- what it keeps
    def kept(self, order):
        with sqlite3.connect(self.home/".local/share/pacific-browser/browser.db") as db:
            return db.execute(order).fetchall()

    def test_private_window_keeps_nothing(self):
        self.start("--incognito",pages=["/one"])
        self.assertTrue(self.front()["private"])
        self.assertEqual(self.front()["shield"],["0"])
        self.go(self.at+"/two","Two")
        self.key("super+q")
        self.assertEqual(self.process.wait(6),0)
        for file in (self.home/".local/share/pacific-browser").glob("browser.db*"):
            self.assertNotIn(self.at.encode(),file.read_bytes())
        self.start()
        self.assertEqual([t["url"] for t in self.front()["tabs"]],[""])

    def test_download(self):
        self.start(pages=["/one"])
        self.click(100,240)
        n = self.until(lambda n:n["downloads"] and n["downloads"][0]["done"])
        self.assertEqual(Path(n["downloads"][0]["path"]).read_bytes(),b"x"*5000)
        self.assertEqual(Path(n["downloads"][0]["path"]),self.home/"Downloads/notes.bin")
        self.until(lambda n:"notes.bin" in self.front(n)["banner"])

    def test_saves_through_finder(self):
        """The panel is Pacific's Finder, in a program of its own, and the file is where it says."""
        self.start(pages=["/two"])
        panel = lambda:[w["title"] for w in self.desk("windows")["windows"] if w["app"] == "local.pacific.FilePanel"]
        self.key("super+s")
        end = time.monotonic()+8
        while not panel() and time.monotonic() < end:
            time.sleep(.1)
        self.assertEqual(panel(),["Export as PDF"])
        time.sleep(.6)
        self.key("Return")
        while not list(self.home.rglob("Two.pdf")) and time.monotonic() < end+8:
            time.sleep(.1)
        time.sleep(.5)
        self.assertEqual([f.read_bytes()[:5] for f in self.home.rglob("Two.pdf")],[b"%PDF-"])
        self.assertEqual(panel(),[])

    def test_bookmark(self):
        self.start(pages=["/two"])
        self.key("super+d")
        time.sleep(.5)
        self.key("Return")
        time.sleep(.5)
        self.key("super+q")
        self.process.wait(6)
        self.assertIn((self.at+"/two",),self.kept("select url from marks"))

    def test_import_from_the_earlier_browser(self):
        old = self.home/".local/share/pacific-browser-chromium/Default"
        old.mkdir(parents=True)
        page = lambda name:{"type":"url","name":name,"url":f"https://{name.lower()}.example/"}
        (old/"Bookmarks").write_text(json.dumps({"roots":{"bookmark_bar":{"children":[page("Sea"),{"type":"folder","name":"Trips","children":[page("Hills")]}]},"other":{"children":[page("Later")]}}}))
        with sqlite3.connect(old/"History") as db:
            db.execute("create table urls(url text,title text,visit_count int,hidden int,last_visit_time int)")
            db.execute("insert into urls values('https://long.example/ago','Long Ago',3,0,?)",(int((time.time()+11644473600)*1e6),))
        db.close()
        before = {f.name:f.read_bytes() for f in old.iterdir()}
        self.start(pages=["/two"])
        n = self.until(lambda n:"earlier Pacific Browser" in self.front(n)["banner"])
        left, top = self.corner()
        self.desk("click",x=left+self.front(n)["stage"][2]-75,y=top+self.front(n)["top"]-20)
        self.until(lambda n:self.front(n)["banner"] and "earlier" not in self.front(n)["banner"].split("?")[0][:60] or "new" in self.front(n)["banner"])
        self.key("super+q")
        self.process.wait(6)
        self.assertLessEqual({"https://sea.example/","https://hills.example/","https://later.example/"},{u for u, in self.kept("select url from marks")})
        self.assertIn(("Long Ago",),self.kept("select title from pages"))
        self.assertEqual(before,{f.name:f.read_bytes() for f in old.iterdir()})    # nothing of the old one has changed

    def test_password_is_offered_kept_and_filled_in(self):
        self.env["PACIFIC_KEYCHAIN"] = "1"
        subprocess.run(["gnome-keyring-daemon","--replace","--unlock","--components=secrets"],input=b"only for this test",env=self.env,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,timeout=10)
        self.start(pages=["/sign"])
        self.click(100,35)
        self.desk("type",text="ann")
        self.click(100,85)
        self.desk("type",text="a secret of the sea")
        self.key("Return")
        self.until(lambda n:self.front(n)["tabs"][0]["title"] == "Inside ann a secret of the sea")
        time.sleep(.8)
        self.key("Return")    # Save
        time.sleep(.8)
        found = subprocess.run(["secret-tool","search","--all","name","ann"],env=self.env,capture_output=True,text=True,timeout=10)
        self.assertIn("a secret of the sea",found.stdout)
        self.go(self.at+"/sign","Sign In")
        self.click(100,35)
        self.until(lambda n:self.front(n)["logins"])
        left, top = self.corner()
        self.desk("click",x=left+120,y=top+self.front()["top"]+50+25)
        self.until(lambda n:not self.front(n)["logins"])
        self.click(120,135)
        self.until(lambda n:self.front(n)["tabs"][0]["title"] == "Inside ann a secret of the sea")


if __name__ == "__main__":
    unittest.main()
