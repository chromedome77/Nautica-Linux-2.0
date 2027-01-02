"""Private desktop test. Run with the root of an extracted package and a directory for evidence."""
from contextlib import ExitStack
from io import BytesIO
import os
import plistlib
from pathlib import Path
import subprocess
import sys
import tempfile
import time

import numpy as np
from PIL import Image

usr = Path(sys.argv[1]).resolve()/"usr"
output = Path(sys.argv[2]).resolve()
output.mkdir(parents=True,exist_ok=True)
sys.path[:0] = [str(usr/"lib/pacific-native"), "/usr/lib/pacific-shell"]
from pacificpilot.sandbox import Hands
import naut
from host.desktop import front_service
from host.desktop import session


def stop(child):
    if child.poll() is None:
        child.terminate()
        child.wait(timeout=4)


def run(stack, seat, scenario=None):
    env = dict(HOME=str(seat), PATH="/usr/bin", LANG="C.UTF-8", XDG_RUNTIME_DIR=str(seat),
               XDG_CONFIG_HOME=str(seat), XDG_DATA_HOME=str(seat), XDG_DATA_DIRS=session.FRAME_DATA,
               WLR_BACKENDS="headless", WLR_HEADLESS_OUTPUTS="1", WLR_RENDERER="pixman", WLR_XWAYLAND="/usr/bin/false",
               PACIFIC_NATIVE_SEAT="1", PACIFIC_PILOT_CACHE=os.environ.get("PACIFIC_PILOT_CACHE",str(seat/"cache")))
    def start(*command):
        child = subprocess.Popen(command, env=env, cwd=seat, stdout=log, stderr=log)
        stack.callback(stop, child)
        return child

    env.update(PACIFIC_TEST="1",PACIFIC_PANES=str(session.panes(seat)),XDG_CACHE_HOME=str(seat/".cache"),
               DBUS_SESSION_BUS_ADDRESS=f"unix:path={seat}/no-session",DBUS_SYSTEM_BUS_ADDRESS=f"unix:path={seat}/no-system")
    if "--gpu" in sys.argv:
        env.update(WLR_RENDERER="vulkan",WLR_RENDER_DRM_DEVICE=str(next(Path("/dev/dri").glob("renderD*"))))
    if scenario=="pointer":
        env.update(XCURSOR_THEME="Pacific",XCURSOR_SIZE="24")
    if scenario=="monitors":
        env["WLR_HEADLESS_OUTPUTS"]="2"
    server_path=session.window_server(seat,seat)
    assert server_path
    server = start(server_path,"-C",session.seat_settings(seat))
    for _ in range(200):
        if (seat/"wayland-0").is_socket():
            break
        assert server.poll() is None
        time.sleep(.02)
    env.update(WAYLAND_DISPLAY="wayland-0", LABWC_PID=str(server.pid))
    os.environ.update(env)
    desk = Hands(env,log)
    stack.callback(desk.close)
    front = front_service.Controller()

    def snap(name):
        data = subprocess.check_output(["grim","-"],env=env,timeout=5)
        (output/(name+".png")).write_bytes(data)
        return Image.open(BytesIO(data)).convert("RGB")

    if scenario:
        assert (session.HERE/"PacificNative").is_file(), "use an extracted Native package"
        data=seat/".local/share/pacific-native"
        data.mkdir(parents=True,mode=0o700)
        sidebars=scenario in ("opaque","acrylic")
        theme={"mixed":"Crystal","stage":"Graphite","desktops":"Crystal"}.get(scenario,"GrayAcrylic")
        stage="" if scenario=="focus" else f"stage\t{int(scenario=='stage')}\n"
        if scenario=="floating":
            (data/"Preferences").mkdir(mode=0o700)
            note={"order":["a"], "note.a":{"text":"Floating","floating":True}}
            file=data/"Preferences/org.pacific.stickies.plist"
            file.write_bytes(plistlib.dumps(dict(version=1,values=note)))
            file.chmod(0o600)
        if scenario in ("covering","covering-left"):
            stage+="dockEdge\t"+("Left" if scenario=="covering-left" else "Bottom")+"\n"
        if sidebars:
            stage+=f"frame.GrayAcrylic.acrylic\t{100 if scenario=='acrylic' else 0}\n"
        (data/"Preferences.txt").write_text(f"titleBarTheme\t{theme}\n{stage}reduceMotion\t{int(scenario!='mixed')}\n")
        subprocess.run(["wlr-randr","--output","HEADLESS-1","--custom-mode","1280x800","--scale","1"],env=env,check=True,timeout=4)
        if scenario=="monitors":
            subprocess.run(["wlr-randr","--output","HEADLESS-1","--pos","0,0","--output","HEADLESS-2",
                            "--custom-mode","2560x1600","--scale","2","--pos","1280,0"],env=env,check=True,timeout=5)
            desk("move",x=600,y=400)
        env.update(XDG_CURRENT_DESKTOP="PacificNative",XDG_SESSION_TYPE="wayland")
        shell=start(sys.executable,"-IB",session.HERE/"start.py","window",*(() if "--gpu" in sys.argv else ("--software",)))
        desk("wait",window="Pacific-Native",seconds=15)

        def order():
            return [s.split("\t")[0] if s.startswith("pane ") else s.split("\t")[-1]
                    for s in front_service.where(seat).splitlines()[1:]]

        def check(expected):
            until=time.monotonic()+4
            while (seen:=order())!=expected:
                assert shell.poll() is None and time.monotonic()<until, (scenario,seen,expected)
                time.sleep(.05)
            print(scenario,seen,file=log)

        def key(keys):
            desk("key",keys=keys)
            desk("wait",seconds=1,quiet=.32)

        def launch(app):
            key("super+space")
            desk("type",text=app)
            desk("wait",seconds=1,quiet=.32)
            key("Return")

        def place(title):
            line=next(l for l in front_service.where(seat).splitlines() if l.startswith("window ") and l.endswith("\t"+title))
            return tuple(map(int,line.split("\t")[0].split()[1:5]))

        def client():
            return next(w for w in desk("windows")["windows"] if w["title"]=="Survey")

        expectedTheme="NeutralAcrylic" if theme=="GrayAcrylic" else theme
        for _ in range(160):
            if expectedTheme in front.rules.read_text() and "native " in front_service.where(seat):
                break
            assert shell.poll() is None
            time.sleep(.05)
        else:
            raise AssertionError("seat did not receive the selected theme")
        desk("wait",seconds=3)
        desk("click",x=600,y=400)
        blank=snap(scenario+"-desktop")
        if scenario=="pointer":
            # A window-mode test never goes through the login server's cursor refresh.
            launch("Pointer style")
            snap("mouse")
            link=seat/".icons/Pacific"
            def expect(style):
                until=time.monotonic()+4
                while link.resolve()!=session.HERE/"pointers"/("Nautica-"+style):
                    assert shell.poll() is None and time.monotonic()<until,(style,link.resolve())
                    time.sleep(.04)
            expect("Classic")
            for x,old,new in [(783,"Classic","White"),(879,"White","Graphite"),(975,"Graphite","Blue"),(687,"Blue","Classic")]:
                desk("drag",x=x,y=406,to_x=x,to_y=406,seconds=.32,drop=False)
                try:
                    assert link.resolve().name=="Nautica-"+old
                    if new=="Graphite":
                        # A pending update from a previous gesture can meet the next press.
                        with front.layers.open("wb") as pipe:
                            pipe.write(b"cursor\n")
                        time.sleep(.12)
                finally:
                    desk("release")
                expect(new)
                print("Cursor",new,file=log,flush=True)
            desk("click",x=340,y=403)
            desk("wait",seconds=2,quiet=.35)
            snap("styles")
            desk("click",x=950,y=183)
            desk("wait",seconds=1,quiet=.2)
            snap("style-menu")
            desk("click",x=951,y=282)
            expect("Blue")
            # The last entry in the Title bars menu is Minimal.
            desk("click",x=950,y=283)
            desk("drag",x=950,y=448,to_x=950,to_y=448,seconds=.25,drop=False)
            try:
                assert "Minimal" not in front.rules.read_text()
            finally:
                desk("release")
            for _ in range(80):
                if "Minimal" in front.rules.read_text():break
                time.sleep(.05)
            assert "Minimal" in front.rules.read_text()
            desk("click",x=950,y=183)
            key("Down");key("Return")
            expect("Classic")
            start("foot","-o","csd.preferred=server","-T","Survey","-w","360x180","sleep","60")
            desk("wait",window="Survey",seconds=6)
            check(["Survey","pane 1"])
            x,y,_,_=place("Survey")
            desk("drag",x=x+136,y=y+14,to_x=411,to_y=263,seconds=.35)
            a,b,_,_=place("Survey")
            assert abs(a+136-411)<12 and abs(b+14-263)<12,(a,b)
            desk("click",x=950,y=183)
            check(["pane 1","Survey"])
            key("Up");key("Return")
            expect("Blue")
            key("super+w")
            check(["Survey"])
            return
        if sidebars:
            # Empty left margins on this 1280×800 seat. Settings overlaps Finder.
            for app,x,top,bottom in (("Finder",201,205,652),("System Settings",94,283,722)):
                launch(app)
                image=snap(scenario+"-"+app)
                samples={image.getpixel((x,y)) for y in range(top,bottom,3)}
                print(scenario,app,len(samples),"sidebar colors",file=log)
                assert len(samples)>12 if scenario=="acrylic" else len(samples)<=3, (scenario,app,len(samples))
            return
        launch("TextEdit")
        check(["pane 1"])
        if scenario=="monitors":
            start("foot","-o","csd.preferred=server","-T","Survey","-w","440x200",
                  "sh","-c",'while read -r line; do echo "$line" >> typed; done')
            desk("wait",window="Survey",seconds=6)
            check(["Survey","pane 1"])
            def location():
                layout=front_service.where(seat).splitlines()
                left,top=map(int,layout[0].split()[1:3])
                line=next(line for line in layout if line.startswith("window "))
                a,b=map(int,line.split()[1:3])
                return a+left,b+top
            for tx in (1770,365):
                a,b=location()
                desk("drag",x=a+145,y=b+16,to_x=tx,to_y=340,seconds=.65)
                time.sleep(.4)
                a,b=location()
                assert abs(a+145-tx)<15 and client().get("active")
                key("ctrl+super+f")
                assert client().get("fullscreen")
                key("ctrl+super+f")
                assert not client().get("fullscreen")
                key("F11")
                shown=snap("reveal-"+str(tx))
                assert shown.size==blank.size==(5120,1600)
                for x in (0,2560):
                    region=(x+350,360,x+2110,1300)
                    assert np.array_equal(np.asarray(shown.crop(region)),np.asarray(blank.crop(region))),tx
                key("F11")
                check(["Survey","pane 1"])
                assert client().get("active")
                desk("click",x=547,y=190)
                check(["pane 1","Survey"])
                desk("click",x=a+99,y=b+14)
                check(["Survey","pane 1"])
                desk("type",text=str(tx))
                key("Return")
            assert (seat/"typed").read_text()=="1770\n365\n"
            key("super+w")
            check(["pane 1"])
            return
        if scenario in ("covering","covering-left"):
            # A window with the whole screen leaves the menu bar, both lower corners and a slim Dock (2026-12-31, a covered desktop).
            side=scenario=="covering-left"
            start("foot","-o","csd.preferred=server","-T","Survey","-w","440x200","sleep","90")
            desk("wait",window="Survey",seconds=6)
            check(["Survey","pane 1"])
            normal=place("Survey")
            def full(on):
                until=time.monotonic()+4
                while client().get("fullscreen",False)!=on:
                    assert time.monotonic()<until,(scenario,"full",on)
                    time.sleep(.05)
                desk("wait",seconds=2,quiet=.4)
            key("ctrl+super+f");full(True)
            free=(26,30,1254,770) if side else (0,30,1280,744)
            assert place("Survey")==free,(place("Survey"),free)
            covered=snap(scenario+"-full")
            assert np.asarray(covered.crop((0,0,1280,30))).std()>1, "no menu bar"
            # The system menu opens over it, and leaves it as it was.
            desk("click",x=22,y=14)
            assert np.abs(np.asarray(snap(scenario+"-system")).astype(int)-np.asarray(covered)).max()>40
            key("Escape");full(True)
            # Lower left shows all windows, lower right the desktop, on either Dock side.
            for x,name in ((0,"overview"),(1279,"desktop")):
                desk("move",x=640,y=400);desk("wait",seconds=1,quiet=.3)
                before=np.asarray(snap(scenario+"-before-"+name).crop((100,100,1180,700))).astype(int)
                desk("move",x=x,y=799);desk("wait",seconds=2,quiet=.5)
                shown=np.asarray(snap(scenario+"-"+name).crop((100,100,1180,700))).astype(int)
                assert (np.abs(shown-before).max(axis=2)>20).mean()>.2,(scenario,name)
                desk("move",x=640,y=400);desk("wait",seconds=1,quiet=.3)
                key("Escape" if name=="overview" else "F11");desk("wait",seconds=1,quiet=.3)
                if not client().get("active"):desk("window",window="Survey")
                full(True)
            # An app's icon there has the window's menu too. Left without a choice, the window keeps the keyboard.
            desk("click",x=13 if side else 657,y=432 if side else 787,button="right")
            desk("wait",seconds=2,quiet=.4)
            snap(scenario+"-icon")
            key("Escape");full(True)
            assert client().get("active")
            # The strip's own menu is that of the window. Its first row leaves full screen.
            desk("click",x=13 if side else 60,y=700 if side else 787,button="right")
            desk("wait",seconds=2,quiet=.4)
            snap(scenario+"-menu")
            key("Down");key("Return");full(False)
            assert place("Survey")==normal,(place("Survey"),normal)
            snap(scenario+"-after")
            return
        if scenario=="bounds":
            start("foot","-o","csd.preferred=server","-T","Survey","-w","440x200","sleep","90")
            desk("wait",window="Survey",seconds=6)
            check(["Survey","pane 1"])
            a,b=map(int,front_service.where(seat).splitlines()[1].split()[1:3])
            desk("drag",x=a+145,y=b+16,to_x=345,to_y=338,seconds=.4)
            desk("click",x=545,y=190)
            check(["pane 1","Survey"])
            # The painted editor starts at x=353. Its shadow must not steal clicks.
            desk("click",x=360,y=416)
            check(["pane 1","Survey"])
            desk("click",x=348,y=416)
            check(["Survey","pane 1"])
            desk("click",x=545,y=190)
            check(["pane 1","Survey"])
            # A three-pixel strip surrounded by the independent client.
            def strip():
                front.handle(b"panes 1280 800 0 98 1|1,430,390,3,50,30;",lambda:False)
                time.sleep(.2)
            strip()
            image=snap("narrow")
            colors=[image.getpixel((x,416)) for x in range(429,434)]
            assert colors[0]==colors[4]!=colors[1] and len(set(colors[1:4]))==1,colors
            desk("click",x=431,y=416)
            assert not client().get("active")
            # The click asks Swift to raise the real window, replacing our clip.
            strip()
            desk("click",x=433,y=416)
            check(["Survey","pane 1"])
            return
        if scenario=="limits":
            def layout(ids):
                command="panes 1280 800 0 250 1"+"".join(f"|{n},2,2,3,50,30" for n in ids)+";"
                assert len(command)<3900
                front.handle(command.encode(),lambda:False)
                time.sleep(.18)
            layout(range(1,81))
            expected=[f"pane {n}" for n in range(80,0,-1)]
            check(expected)
            # Reject oversize updates atomically, even if a stale client sends one.
            layout(range(101,182))
            check(expected)
            layout([91]*161)
            check(expected)
            layout([92]*160)
            check(["pane 92"])
            return
        if scenario=="floating":
            launch("Stickies")
            check(["pane 2","pane 1"])
            desk("click",x=545,y=310)
            key("F11")
            key("F11")
            check(["pane 2","pane 1"])
            desk("type",text="Under the note")
            key("super+n")
            check(["pane 2","pane 3","pane 1"])
            key("super+m")
            check(["pane 2","pane 1"])
            desk("type",text=" again")
            snap("floating-focus")
            until=time.monotonic()+5
            while True:
                drafts=[p.read_bytes().partition(b"\n")[2] for p in (data/"Unsaved").glob("[0-9]*")]
                if drafts==[b"Under the note again"]:
                    return
                assert time.monotonic()<until,drafts
                time.sleep(.06)
        if scenario=="modal":
            env.update(QT_QPA_PLATFORM="wayland",QT_QUICK_BACKEND="software")
            app=start(sys.executable,"-IB","-c",MODAL)
            def focused(title):
                until=time.monotonic()+5
                while True:
                    windows=desk("windows")["windows"]
                    if [w["title"] for w in windows if w.get("active")]==[title]:
                        return
                    assert time.monotonic()<until,(title,windows)
                    time.sleep(.05)
            desk("wait",window="Confirm",seconds=6)
            focused("Confirm")
            key("super+Tab")
            focused("Pacific-Native")
            key("super+Tab")
            focused("Confirm")
            key("F3")
            snap("modal-overview")
            key("Escape")
            focused("Confirm")
            key("F3")
            key("Left")
            key("Return")
            focused("Confirm")
            key("Escape")
            focused("Survey")
            key("Return")
            focused("Confirm")
            key("super+w")
            focused("Survey")
            assert app.poll() is None and (seat/"rejections").read_text()=="xx"
            key("super+w")
            assert app.wait(timeout=5)==0
            check(["pane 1"])
            return
        if scenario=="input":
            # Leaving a menu through another title and the empty bar keeps the document in front.
            desk("click",x=143,y=15)
            desk("wait",seconds=1,quiet=.24)
            old=np.asarray(snap("file-menu"))
            desk("move",x=188,y=15)
            desk("wait",seconds=1,quiet=.24)
            new=np.asarray(snap("edit-menu"))
            assert np.any(old[35:230,125:300]!=new[35:230,125:300],axis=2).sum()>1000
            key("Escape")
            desk("click",x=601,y=15)
            desk("type",text="one two")
            key("Return")
            desk("type",text="three four")
            key("super+Up")
            key("alt+Right")
            key("super+shift+Right")
            desk("type",text=" save")
            key("super+Down")
            key("alt+BackSpace")
            key("super+Left")
            desk("type",text="A ")
            snap("edited")
            until=time.monotonic()+5
            while True:
                drafts=[p.read_bytes().partition(b"\n")[2] for p in (data/"Unsaved").glob("[0-9]*")]
                if drafts==[b"one save\nA three "]:
                    return
                assert time.monotonic()<until,drafts
                time.sleep(.06)
        if scenario=="focus":
            finder="pane 3"
            for action,other in (("w","pane 2"),("m","pane 4")):
                desk("click",x=550,y=190)
                key("super+n")
                check([other,"pane 1"])
                # The full-screen Applications pane must leave the window order underneath intact.
                if action=="w":
                    desk("click",x=36,y=282)
                    search=np.s_[68:92,519:761]
                    region=np.asarray(snap("applications"),dtype=float)[search]
                    assert np.abs(region-np.asarray(blank)[search]).mean()>15
                    key("Escape")
                    check([other,"pane 1"])
                # Both title bars must be reachable with no Stage Manager preference.
                desk("click",x=550,y=190)
                check(["pane 1",other])
                desk("click",x=1040,y=420)
                check([other,"pane 1"])
                desk("drag",x=640,y=230,to_x=905,to_y=62,seconds=.35)
                desk("click",x=36,y=222)
                check([finder,other,"pane 1"])
                desk("click",x=828,y=61)
                check([other,finder,"pane 1"])
                key("super+"+action)
                check(["pane 1",finder])
                desk("type",text="Visible")
                snap("focus-"+action)
                # Remove Finder before opening another document.
                desk("click",x=300,y=236)
                check([finder,"pane 1"])
                key("super+w")
                check(["pane 1"])
        elif scenario=="stage":
            launch("Calculator")
            check(["pane 2"])
            key("F3")
            before=np.asarray(snap("stage-first"))
            key("Escape")
            for _ in range(2):
                launch("TextEdit")
                check(["pane 1"])
                launch("Calculator")
                check(["pane 2"])
            key("F3")
            again=np.asarray(snap("stage-again"))
            # The two tiles stay in the same places. Ignore the menu bar, Dock and blinking caret.
            delta=np.any(before[45:,90:]!=again[45:,90:],axis=2).sum()
            assert delta<1000, delta
            key("Escape")
            # Switch off through Control Center. Previously staged windows need real positions.
            for x,y in [(1111,15),(1142,155)]:
                desk("click",x=x,y=y)
                desk("wait",seconds=1,quiet=.24)
            check(["pane 2","pane 1"])
            snap("stage-off")
            desk("click",x=550,y=190)
            check(["pane 1","pane 2"])
        elif scenario=="desktops":
            key("F3")
            desk("drag",x=650,y=440,to_x=730,to_y=90,seconds=.45)
            key("Escape")
            check([])
            start("foot","-o","csd.preferred=server","-T","Survey","-w","510x241","sleep","90")
            desk("wait",window="Survey",seconds=6)
            check(["Survey"])
            key("F3")
            snap("outside-overview")
            desk("drag",x=650,y=440,to_x=730,to_y=90,seconds=.45)
            desk("wait",seconds=2,quiet=.4)
            snap("outside-dropped")
            assert client().get("minimized")
            key("Escape")
            check([])
            key("ctrl+super+Right")
            until=time.monotonic()+5
            while set(order())!={"Survey","pane 1"}:
                assert time.monotonic()<until, order()
                time.sleep(.05)
            assert not client().get("minimized")
            snap("outside-returned")
        else:
            desk("drag",x=645,y=190,to_x=441,to_y=146,seconds=.35)
            start("foot","-o","csd.preferred=server","-T","Survey","-w","510x241","sleep","90")
            desk("wait",window="Survey",seconds=6)
            check(["Survey","pane 1"])
            # Leaving for a different client used to park Native's pointer on the left Dock.
            desk("move",x=1170,y=100)
            time.sleep(.65)
            rest=np.asarray(snap("dock-rest"))[50:755,:90]
            desk("move",x=640,y=400)
            time.sleep(.65)
            away=np.asarray(snap("dock-away"))[50:755,:90]
            assert np.any(rest!=away,axis=2).sum()<100
            key("F11")
            assert np.array_equal(np.asarray(snap("external-away"))[100:660,160:975],np.asarray(blank)[100:660,160:975])
            key("F11")
            check(["Survey","pane 1"])
            assert client().get("active")
            key("F3")
            key("s")
            key("alt+Right")
            snap("mixed-rotated")
            key("Escape")
            check(["Survey","pane 1"])
            assert client().get("active")
            key("F3")
            key("s")
            key("Right")
            key("Return")
            check(["pane 1","Survey"])
            assert not client().get("active")
            desk("window",window="Survey")
            check(["Survey","pane 1"])
            key("ctrl+super+Right")
            check([])
            assert client().get("minimized")
            key("ctrl+super+Left")
            until=time.monotonic()+5
            while set(order())!={"Survey","pane 1"}:
                assert time.monotonic()<until, order()
                time.sleep(.1)
            desk("window",window="Survey")
            check(["Survey","pane 1"])
            launch("Calculator")
            mixed=["pane 2","Survey","pane 1"]
            check(mixed)
            key("F3")
            key("s")
            key("shift+Down")
            key("alt+Left")
            snap("mixed-three")
            key("Escape")
            check(mixed)
            key("F3")
            key("Escape")
            check(mixed)
            key("F11")
            key("F11")
            check(mixed)
            desk("window",window="Survey")
            key("super+h")
            check(["pane 2","pane 1"])
            key("F11")
            key("F11")
            check(["pane 2","pane 1"])
            assert client().get("minimized")
        return

    def state(**expected):
        windows=desk("windows")["windows"]
        assert len(windows)==1 and all(windows[0].get(k,False)==v for k,v in expected.items()), windows

    def lights(image,scale=1):
        rgb=np.asarray(image)
        points=[]
        for color in [(255,95,87),(254,188,46),(40,200,64)]:
            yy,xx=np.where((rgb==color).all(axis=2))
            assert len(xx)>40, color
            points.append((int(xx.mean()+.5),int(yy.mean()+.5)))
        (x,y),second,third=points
        assert second==(x+20*scale,y) and third==(x+40*scale,y), points
        return x,y

    desk("move",x=20,y=40)
    app=start("foot","-o","csd.preferred=server","-T","Field Notes","-w","504x252","sleep","60")
    desk("wait",window="foot",seconds=4)
    dark=snap("dark")
    x,y=lights(dark)
    assert dark.getpixel((x+80,y))==(44,44,49)
    desk("move",x=x,y=y)
    hover=snap("hover")
    for i in range(3):
        area=(x+i*20-4,y-4,x+i*20+4,y+4)
        assert hover.crop(area).tobytes()!=dark.crop(area).tobytes(), i
    desk("move",x=20,y=40)
    for mode in ("Light","LightContrast","DarkContrast","Dark","Light"):
        front.handle(f"frame PacificNative{mode} 460;".encode(),lambda:False)
        time.sleep(.18)
        image=snap(mode.lower())
        assert lights(image)==(x,y)
        assert image.getpixel((x+80,y))==((244,244,246) if mode.startswith("Light") else (44,44,49))
        state(active=True)
    front.handle(b"frame PacificNativeLight buttons 1500 460;",lambda:False)
    time.sleep(.25)
    large=snap("standard-large")
    assert lights(large)==(x,y)
    assert large.getpixel((x+7,y))==(255,95,87)
    front.handle(b"frame PacificNativeLight 460;",lambda:False)
    time.sleep(.25)
    assert snap("standard-reset").getpixel((x+7,y))!=large.getpixel((x+7,y))
    def compact(scale):
        def switch(mode):
            front.handle(f"frame PacificNative{mode} 460;".encode(),lambda:False)
            time.sleep(.25)
            return snap(f"{mode}-{scale}")
        mono=switch("GrayAcrylicMonochromeLight")
        color=switch("GrayAcrylicColorDark")
        rgb=np.asarray(color)
        points=[]
        for c in [(255,96,89),(255,190,46),(40,201,65)]:
            yy,xx=np.where((rgb==c).all(axis=2))
            assert len(xx)>30,c
            points.append((round(xx.mean()/scale),round(yy.mean()/scale)))
        (a,b),second,third=points
        assert second==(a+28,b) and third==(a+56,b),points
        for pitch in (24, 37, 40):
            sample=np.asarray(switch(f"GrayAcrylicColorDark buttons 526 pitch {pitch}"))
            for i,c in enumerate([(255,96,89),(255,190,46),(40,201,65)]):
                yy,xx=np.where((sample==c).all(axis=2))
                assert abs(xx.mean()/scale-a-(pitch-28)/2-pitch*i)<=1.1,(pitch,i,scale,xx.mean(),a)
                assert abs((xx.max()-xx.min()+1)/scale-12)<=2,(pitch,i,scale,np.ptp(xx))
        for mode,ratio in [("GrayAcrylicColorDark buttons 526",12),("MinimalColorLight buttons 1284",24),("GrayAcrylicColorDark",23)]:
            sample=np.asarray(switch(mode))
            for i,c in enumerate([(255,96,89),(255,190,46),(40,201,65)]):
                yy,xx=np.where((sample==c).all(axis=2))
                assert abs(xx.mean()/scale-a-28*i)<1 and abs(yy.mean()/scale-b)<1
                assert abs((xx.max()-xx.min()+1)/scale-ratio)<=2,(mode,i,scale,np.ptp(xx))
        assert mono.getpixel(((a+100)*scale,(b-10)*scale))==(213,214,215)
        assert not ((np.asarray(mono)==(255,96,89)).all(axis=2)).any()
        custom=switch("GrayAcrylicMonochromeDark #14507F")
        assert custom.getpixel(((a+100)*scale,(b-10)*scale))==(20,80,127)
        for shade,level in (("Light",234),("Dark",41)):
            neutral=switch("NeutralAcrylicMonochrome"+shade)
            assert neutral.getpixel(((a+100)*scale,(b-10)*scale))==(level,)*3
        ocean=switch("OceanAcrylicMonochromeDark")
        left,top,right,bottom=ocean.getbbox()
        x,y=(left+right)//2,(top+bottom)//2
        outlined=switch("OceanAcrylicMonochromeDark #1D3B60 stroke #EE1177")
        assert outlined.getbbox()==ocean.getbbox()
        for point in (lambda i:(left+i,y), lambda i:(right-1-i,y), lambda i:(x,bottom-1-i), lambda i:(x,top+i)):
            for i in range(scale):
                assert ocean.getpixel(point(i))==(29,59,96), (point(i),scale)
                assert outlined.getpixel(point(i))==(238,17,119), (point(i),scale)
            assert outlined.getpixel(point(scale))==ocean.getpixel(point(scale))!=(238,17,119)
        assert outlined.getpixel(((a+100)*scale,(b-10)*scale))==(29,59,96)
        switch("GrayAcrylicMonochromeDarkContrast")
        hand=desk if scale==1 else high
        hand("move",x=a,y=b)
        rgb=np.asarray(snap(f"accent-hover-{scale}"))
        assert ((rgb==(255,96,89)).all(axis=2)).any()
        # Green enlarges and keeps the frame since 187.1. Only the keys give full screen.
        hand("click",x=a+56,y=b)
        state(maximized=True,fullscreen=False)
        hand("key",keys="alt+F10")
        state(maximized=False,fullscreen=False)
        hand("key",keys="ctrl+super+f")
        state(fullscreen=True)
        hand("key",keys="ctrl+super+f")
        state(maximized=False,fullscreen=False)
        hand("move",x=20,y=40)
        switch("Light")
    compact(1)
    desk("drag",x=x+150,y=y,to_x=x+240,to_y=y+60,seconds=.24)
    moved=snap("moved")
    a,b=lights(moved)
    assert a>x+60 and b>y+40, (x,y,a,b)
    other=start("foot","-a","Inspector","-T","Inspector","-w","240x140","sleep","60")
    desk("wait",window="Inspector",seconds=4)
    u,v=lights(snap("pair"))
    desk("drag",x=u+120,y=v,to_x=u+275,to_y=v-110,seconds=.2)
    idle=snap("inactive")
    for i in range(3):
        assert idle.getpixel((a+20*i,b))==(213,213,217)
    desk("move",x=a+40,y=b)
    assert snap("inactive-hover").getpixel((a+3,b))!=idle.getpixel((a+3,b))
    desk("window",window="Inspector",action="close")
    other.wait(timeout=4)
    desk("window",window="foot")
    # The lower right border is the bottommost, rightmost non-black pixel.
    _,_,r,d=moved.getbbox()
    desk("drag",x=r-1,y=d-1,to_x=r+80,to_y=d+55,seconds=.24)
    resized=snap("resized")
    assert resized.getbbox()[2]>r+40 and resized.getbbox()[3]>d+25, (moved.getbbox(),resized.getbbox())
    desk("click",x=a+40,y=b)
    state(maximized=True)
    u,v=lights(snap("zoom"))
    assert v>=30 and u<25
    desk("click",x=u+40,y=v)
    state(maximized=False)
    desk("click",x=a+120,y=b,count=2)
    state(maximized=True)
    desk("key",keys="alt+F10")
    state(maximized=False)
    desk("key",keys="ctrl+super+f")
    state(fullscreen=True)
    desk("key",keys="ctrl+super+f")
    state(fullscreen=False)
    desk("key",keys="super+m")
    state(minimized=True)
    desk("window",window="foot")
    state(minimized=False,active=True)
    a,b=lights(snap("restored"))
    desk("click",x=a+11,y=b)
    state(minimized=True)
    desk("window",window="foot")
    desk("drag",x=a+110,y=b,to_x=0,to_y=330,seconds=.3)
    tiled=snap("tile")
    left,top,right,_=tiled.getbbox()
    assert left<5 and 30<=top<36 and abs(right-tiled.width/2)<8, tiled.getbbox()
    a,b=lights(tiled)
    desk("click",x=a,y=b)
    app.wait(timeout=4)
    desk("wait",window="foot",gone=True,seconds=4)
    app=start("foot","-o","csd.preferred=client","-T","Custom Header","-w","360x200","sleep","60")
    desk("wait",window="foot",seconds=4)
    custom=snap("client")
    lights(custom)
    desk("key",keys="ctrl+super+f")
    time.sleep(.25)
    state(minimized=False,fullscreen=True,active=True)
    desk("key",keys="ctrl+super+f")
    time.sleep(.25)
    state(minimized=False,fullscreen=False,active=True)
    assert app.poll() is None and server.poll() is None
    desk("key",keys="alt+F4")
    app.wait(timeout=4)

    # Qt negotiates decorations and controls its own close flow. The first close is cancelled.
    subprocess.run(["wlr-randr","--output","HEADLESS-1","--custom-mode","1920x1280","--scale","2"],
                   env=env,check=True,timeout=4)
    high=Hands(env,log)
    stack.callback(high.close)
    high("move",x=25,y=50)
    env.update(QT_QPA_PLATFORM="wayland",QT_QUICK_BACKEND="software")
    editor=start(sys.executable,"-IB","-c",EDITOR)
    high("wait",window="Draft",seconds=5)
    compact(2)
    image=snap("editor")
    x,y=lights(image,2)
    l,t,r,d=image.getbbox()
    subprocess.run(["grim","-g",f"{l//2},{t//2} {(r-l)//2}x{(d-t)//2}",str(output/"window.png")],
                   env=env,check=True,timeout=4)
    high("key",keys="super+w")
    high("wait",window="Kept",seconds=4)
    state(active=True)
    assert editor.poll() is None and (seat/"contents").read_text()=="Unsaved text"
    high("move",x=25,y=50)
    assert lights(snap("kept"),2)==(x,y)
    high("click",x=x//2,y=y//2)
    assert editor.wait(timeout=4)==0 and server.poll() is None

    if (session.HERE/"PacificNative").is_file():
        # Exercise the actual Swift sender and seat service from the extracted package.
        data=seat/".local/share/pacific-native"
        data.mkdir(parents=True,mode=0o700)
        (data/"Preferences.txt").write_text("dark\t0\ncontrast\t1\nclickDelay\t535\nframe.Standard.stroke\t#EE1177\n")
        subprocess.run(["wlr-randr","--output","HEADLESS-1","--custom-mode","1440x900","--scale","1"],
                       env=env,check=True,timeout=4)
        env.update(XDG_CURRENT_DESKTOP="PacificNative",XDG_SESSION_TYPE="wayland")
        native=start(sys.executable,"-IB",session.HERE/"start.py","terminal","--software")
        desk("wait",window="Pacific-Native",seconds=12)
        for _ in range(100):
            rc=front.rules.read_text()
            if "<doubleClickTime>535</doubleClickTime>" in rc and "pane " in front_service.where(seat):
                break
            assert native.poll() is None
            time.sleep(.05)
        assert "PacificNativeLightContrast" in rc and "<doubleClickTime>535</doubleClickTime>" in rc
        assert "pane " in front_service.where(seat)
        assert front.rules.with_name("themerc-override").read_bytes()==b"window.active.border.color: #EE1177\n"
        desktop=Hands(env,log)
        stack.callback(desktop.close)
        # Exercise a real PTY, including a labelled link with a percent-encoded space and a drag that must only select.
        (data/"Desktop"/"Test shot.png").write_bytes((output/"dark.png").read_bytes())
        (data/"Desktop"/"raw.png").write_bytes((output/"light.png").read_bytes())
        cmd=(r"printf '\033[2J\033[H\033]8;;file:///run/native-data/Desktop/Test%%20shot.png\a"
             r"View the desktop screenshot\033]8;;\a\n/run/native-data/Desktop/raw.png\n"
             r"[View the desktop screenshot](/run/native-data/Desktop/Test shot.png)\n'")
        # The first pane can be registered before the shell prompt accepts input.
        desktop("wait",seconds=3,quiet=.45)
        desktop("type",text=cmd)
        desktop("key",keys="enter")
        desktop("wait",seconds=2)
        before=snap("terminal")
        # The work area and centered terminal move with the Dock.
        x,y=lights(before)
        row_y=y+60  # Include the 30-point Terminal tab strip.
        desktop("drag",x=x,y=row_y,to_x=x+75,to_y=row_y,seconds=.22)
        selected=snap("selected")
        assert selected.getpixel((x+11,row_y-6))!=before.getpixel((x+11,row_y-6))
        assert selected.getpixel((370,320))==before.getpixel((370,320))
        for row,name in enumerate(("opened","raw","markdown")):
            desktop("click",x=x+20,y=row_y+16*row)
            desktop("wait",seconds=3,quiet=.5)
            opened=snap(name)
            assert opened.getpixel((370,320))==(0,0,0), (name,opened.getpixel((370,320)))
            desktop("key",keys="esc")
            desktop("wait",seconds=1,quiet=.3)
            assert snap("dismissed").getpixel((370,320))==before.getpixel((370,320))
        qt=start(sys.executable,"-IB","-c",EDITOR)
        desktop("wait",window="Draft",seconds=5)
        layers=front_service.where(seat).splitlines()
        assert layers[1].startswith("window ") and layers[2].startswith("pane "), layers
        x,y=map(int,layers[1].split()[1:3])
        desktop("drag",x=x+145,y=y+16,to_x=975,to_y=440,seconds=.25)
        desktop("move",x=1300,y=700)
        layers=front_service.where(seat).splitlines()
        print(*layers,sep="\n",file=log)
        x,y=map(int,layers[1].split()[1:3])
        scene=snap("desktop")
        assert x>750 and scene.getpixel((x+17,y+16))==(255,95,87),layers
        assert qt.poll() is None and native.poll() is None


MODAL = """
from pathlib import Path
from PySide6.QtCore import Qt, QTimer
from PySide6.QtWidgets import QApplication, QWidget, QDialog
app=QApplication([])
class Document(QWidget):
    def keyPressEvent(self, event):
        if event.key()==Qt.Key_Return:
            confirm.open()
def rejected():
    with Path('rejections').open('a') as out:
        out.write('x')
document=Document()
document.setWindowTitle("Survey")
document.resize(450,300)
confirm=QDialog(document)
confirm.resize(230,160)
confirm.setWindowTitle("Confirm")
confirm.rejected.connect(rejected)
document.show()
QTimer.singleShot(200,confirm.open)
app.exec()
"""

EDITOR = """
from pathlib import Path
from PySide6.QtWidgets import QApplication, QPlainTextEdit
app=QApplication([])
class Editor(QPlainTextEdit):
    def closeEvent(self, event):
        if self.windowTitle().startswith("Draft"):
            event.ignore()
            self.setWindowTitle("Kept")
            Path("contents").write_text(self.toPlainText())
        else:
            event.accept()
editor=Editor()
editor.resize(310,180)
editor.setWindowTitle("Draft — Field observations from a long afternoon walk through the park.rtf")
editor.insertPlainText("Unsaved text")
editor.show()
app.exec()
"""

with (output/"frames.log").open("w") as log:
    try:
        scenarios=("focus","stage","mixed","desktops","floating") if "--stacking" in sys.argv else ()
        if "--integration" in sys.argv:
            scenarios+=("modal","limits","bounds","input")
        if "--covering" in sys.argv:
            scenarios+=("covering","covering-left")
        if "--monitors" in sys.argv:
            scenarios+=("monitors",)
        if "--pointer" in sys.argv:
            scenarios+=("pointer",)
        if "--sidebars" in sys.argv:
            scenarios+=("opaque","acrylic")
        for scenario in scenarios or (None,):
            with ExitStack() as attempt:
                run(attempt,Path(attempt.enter_context(tempfile.TemporaryDirectory())),scenario)
    except Exception:
        import traceback
        traceback.print_exc(file=log)
        raise
    print("Frames passed.",file=log)
print(f"Frames passed. Screenshots and log in {output}")
