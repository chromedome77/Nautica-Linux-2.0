"""python3 -IB tests/browser_drops.py Desktop extracted/usr/lib/pacific-native evidence [screenshot|chromium|firefox]"""
from contextlib import ExitStack
from pathlib import Path
import hashlib, json, os, subprocess as sp, sys, tempfile, time

sys.path[:0]=[sys.argv[1],sys.argv[2]]
from pacificpilot.sandbox import Hands
import naut
from host.desktop import session, front_service

out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)


def wait(test,timeout=6):
    until=time.monotonic()+timeout
    while not test():
        assert time.monotonic()<until, "Browser or file operation did not settle"
        time.sleep(.06)


def close(process):
    if process.poll() is None:
        process.terminate()
        try:process.wait(5)
        except sp.TimeoutExpired:process.kill();process.wait()


def screenshot_drop(desk,env,home,data,seat,launch):
    from io import BytesIO
    from PIL import Image
    page=home/"drop.html"
    page.write_text("""<!doctype html><title>Drop test</title><body style="background:#bce4ff">
        <script>
        document.ondragover=e=>{e.preventDefault();document.title='Drop test over'}
        document.ondrop=async e=>{
            e.preventDefault()
            const bytes=await e.dataTransfer.files[0].arrayBuffer()
            const digest=await crypto.subtle.digest("SHA-256",bytes)
            document.title='Drop test '+Array.from(new Uint8Array(digest),n=>n.toString(16).padStart(2,'0')).join('')
        }
        </script>""")
    def crop(x,y):
        frame=sp.check_output(["grim","-g",f"{x},{y} 60x46","-"],env=env,timeout=5)
        return Image.open(BytesIO(frame)).convert("RGB")
    def corner():return len(crop(1300,800).getcolors(3000))>1
    def key(k):desk("key",keys=k)
    def shot():
        folder=data/"Screenshots"
        before=set(folder.glob("*.png"))
        key("super+shift+3")
        wait(lambda:set(folder.glob("*.png"))-before and corner())
        path,=set(folder.glob("*.png"))-before
        return path
    def carry(*points,cancel=False):
        desk("move",x=1328,y=824,seconds=.25)
        desk("drag",x=1328,y=824,to_x=1300,to_y=801,seconds=.5,drop=False)
        try:
            for x,y in points:
                desk("move",x=x,y=y,seconds=.35)
                wait(lambda:dict((rgb,n) for n,rgb in crop(x,y).getcolors(3000)).get((52,52,57),0)>100,2)
                assert not corner()
            assert 'Drop test over' in front_service.where(seat)
            if cancel:key("Escape")
        finally:desk("release")

    desk("click",x=600,y=420)
    launch("chromium","--user-data-dir="+str(home/".profile-test"),"--ozone-platform=wayland","--no-first-run",
           "--disable-background-networking","--disable-sync","--no-default-browser-check","--start-maximized","--app="+page.as_uri())
    wait(lambda:"Drop test" in front_service.where(seat),12)
    desk("wait",seconds=2,quiet=.55)
    key("super+space")
    time.sleep(.5)
    desk("type",text="Terminal")
    time.sleep(.5)
    key("Return")
    time.sleep(1.2)
    desk("type",text="cp -- ")
    first=shot()
    carry((1220,722),(1130,620),(650,400))
    desk("type",text="done.png")
    key("Return")
    wait(lambda:(home/"done.png").exists())
    assert first.read_bytes()==(home/"done.png").read_bytes()
    second=shot()
    carry((1220,722),cancel=True)
    wait(corner)
    carry((1220,722),(1180,370))
    digest=hashlib.sha256(second.read_bytes()).hexdigest()
    wait(lambda:digest in front_service.where(seat))
    time.sleep(.35)
    assert not corner(),"Accepted browser drop restored the thumbnail"
    print("Screenshot followed pointer across Chromium, copied intact to Terminal and Chromium, and stayed dismissed.")


def check(stack,seat,browser):
    firefox=browser=="firefox"
    width,height=(1280,800) if firefox else (1440,900)
    home=seat/"home"
    for name in ("Desktop","Downloads","Documents","Pictures","Videos","Music"):
        (home/name).mkdir(parents=True)
    data=home/".local/share/pacific-native"
    data.mkdir(parents=True,mode=0o700)
    folder=data/"Desktop/Incoming"
    folder.mkdir(parents=True)
    extra="captureFolder\tScreenshots\ndesktop_icons\t0\n" if browser=="screenshot" else ""
    (data/"Preferences.txt").write_text(extra+f"reduceMotion\t1\ndark\t{int(not firefox)}\naiNoWeekly\t1\n")
    log=stack.enter_context((out/(browser+".log")).open("wb"))
    env=dict(HOME=str(home),PATH="/usr/bin",LANG="C.UTF-8",XDG_RUNTIME_DIR=str(seat),
             XDG_CONFIG_HOME=str(home/".config"),XDG_DATA_HOME=str(home/".local/share"),XDG_DATA_DIRS=session.FRAME_DATA,
             WLR_BACKENDS="headless",WLR_HEADLESS_OUTPUTS="1",WLR_RENDERER="pixman",WLR_XWAYLAND="/usr/bin/false",
             PACIFIC_NATIVE_SEAT="1",PACIFIC_TEST="1",PACIFIC_PANES=str(session.panes(seat)),XDG_CACHE_HOME=str(home/".cache"),
             PACIFIC_PILOT_CACHE=str(Path.home()/".cache/pacific-pilot"),DBUS_SESSION_BUS_ADDRESS=f"unix:path={seat}/no-session",
             DBUS_SYSTEM_BUS_ADDRESS=f"unix:path={seat}/no-system")

    def launch(*args):
        child=sp.Popen(args,env=env,cwd=home,stderr=log,stdout=log)
        stack.callback(close,child)
        return child
    server=launch(session.window_server(home,seat),"-C",session.seat_settings(seat))
    wait((seat/"wayland-0").is_socket)
    env.update(WAYLAND_DISPLAY="wayland-0",LABWC_PID=str(server.pid),XDG_CURRENT_DESKTOP="PacificNative",XDG_SESSION_TYPE="wayland")
    sp.run(["wlr-randr","--output","HEADLESS-1","--custom-mode",f"{width}x{height}","--scale","1"],env=env,check=True,timeout=5)
    desk=Hands(env,log)
    stack.callback(desk.close)
    shell=launch(sys.executable,"-IB",session.HERE/"start.py","window","--software")
    desk("wait",window="Pacific-Native",seconds=15)
    desk("wait",seconds=1)

    if browser=="screenshot":return screenshot_drop(desk,env,home,data,seat,launch)

    def snap(name):
        sp.run(["grim",out/(browser+"-"+name+".png")],env=env,check=True,timeout=5)
    def click(x,y):desk("click",x=x,y=y)
    def key(k):desk("key",keys=k)
    def drag(x,y,u,v):desk("drag",x=x,y=y,to_x=u,to_y=v,seconds=.9)
    def focused():
        return any(w.get("active") and w["title"]=="Pacific-Native" for w in desk("windows")["windows"])

    page=home/"sample.html"
    page.write_text('<!doctype html><title>Sample page</title><body style="padding:50px">'
                    '<a style="font-size:32px" href="data:application/octet-stream;base64,QnJvd3NlciBmaWxlCg==" '
                    'download="Sample File.txt">Download a file</a><p><img src="sample.png" width="150" height="150"></p>')
    (home/"sample.png").write_bytes((session.HERE/"icons/terminal.png").read_bytes())
    profile=home/".profile-test"
    profile.mkdir()
    if firefox:
        env.update(MOZ_ENABLE_WAYLAND="1",GDK_BACKEND="wayland")
        prefs={"shell.checkDefaultBrowser":False,"startup.homepage_override.mstone":"ignore","aboutwelcome.enabled":False,
               "download.alwaysOpenPanel":False,"download.useDownloadDir":True,"download.folderList":2,"download.dir":str(home/"Downloads")}
        (profile/"user.js").write_text("".join(f'user_pref("browser.{k}",{json.dumps(v)});\n' for k,v in prefs.items()))
        client=launch(browser,"--no-remote","--profile",profile,"--width","800","--height","615",page.as_uri())
    else:
        client=launch(browser,"--user-data-dir="+str(profile),"--ozone-platform=wayland","--no-first-run","--disable-default-apps",
                      "--disable-background-networking","--disable-sync","--no-default-browser-check","--window-size=800,615",page.as_uri())
    wait(lambda:"Sample page" in front_service.where(seat),12)
    desk("wait",seconds=3,quiet=.6)
    row=next(r for r in front_service.where(seat).splitlines() if "Sample page" in r)
    x,y,w,h=map(int,row.split("\t")[0].split()[1:])
    source=home/"Downloads/Sample File.txt"
    desktop=data/"Desktop"/source.name
    payload=b"Browser file\n"
    if firefox:time.sleep(2)
    click(x+154,y+(151 if firefox else 162))
    wait(lambda:source.exists() and source.read_bytes()==payload)
    time.sleep(.5)
    if not firefox:
        key("ctrl+j")
        time.sleep(.7)
    icon=(x+w//2-243,y+100) if firefox else (x+119,y+244)
    dock=(37,height//2-180)
    left,top=width//2-380,height*21//50-254
    def download(target):
        if firefox:
            click(x+50,y+420)
            key("Escape")
            time.sleep(.35)
            click(x+w-142,y+54)
            time.sleep(.6)
        drag(*icon,*target)
    try:
        download((157,330))
        wait(desktop.exists)
        assert desktop.read_bytes()==source.read_bytes()==payload
        download(dock)
        wait(focused)
        time.sleep(.3)
        snap("picker")
        key("Escape")
        time.sleep(.3)
        assert set(desktop.parent.iterdir())=={folder,desktop} and not list(folder.iterdir())
        download(dock)
        wait(focused)
        click(left+75,top+111)
        key("Return")
        result=data/"Documents"/source.name
        wait(result.exists)
        assert result.read_bytes()==payload
        key("ctrl+z")
        wait(lambda:not result.exists())
        assert source.read_bytes()==desktop.read_bytes()==payload
        download((width-66,78))
        wait((folder/source.name).exists)
        assert (folder/source.name).read_bytes()==payload
        if not firefox:click(x+150,y+18)
        drag(x+132,y+263,*dock)
        wait(focused)
        click(left+75,top+196)
        click(left+680,top+476)
        image=data/"Pictures/sample.png"
        wait(image.exists)
        assert image.read_bytes().startswith(b"\x89PNG") and (home/"sample.png").is_file()
        assert all(p.poll() is None for p in (shell,server,client))
        print(browser,"desktop, cancel, Documents, undo, folder icon and image passed")
    finally:
        snap("final")


for browser in (sys.argv[4:] or ("chromium","firefox")):
    assert browser in ("chromium","firefox","screenshot")
    with ExitStack() as stack:
        check(stack,Path(stack.enter_context(tempfile.TemporaryDirectory())),browser)
