"""python3 -IB tests/browser_attachments.py /path/to/PacificKit [PacificBrowser]
With a PacificBrowser executable, exercise the native AppKit route instead.
Use the built Swift program and both patched compositors in a temporary Pilot home.
No account portal or external upload destination is used.
"""
from contextlib import ExitStack
import os
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile
import time
from unittest.mock import patch

from gi.repository import Gio, GLib

BASE = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(BASE),sys.argv[1]]
from pacificpilot import native
import naut
from host.files import filepanel_service as panel
from host.files import file_transfer as files
from host.files.variants_service import Controller

PAGE = """<!doctype html><meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'">
<title>Choose a file</title>
<style>body,input{font:22px sans-serif}label{display:block;height:34vh;padding:20px}</style>
<label>Choose<input type=file accept=".txt" multiple onchange="show('picker',this.files)"></label>
<script>
async function show(action,files){
  let values = await Promise.all(Array.from(files,async f=>f.name+" "+(await f.text()).trim()))
  document.title=action+" "+values.join(", ")
}
document.ondragover=e=>{e.preventDefault();document.title="Hover"}
document.ondrop=e=>{e.preventDefault();show("drop",e.dataTransfer.files)}
document.onpaste=e=>{e.preventDefault();show("paste",e.clipboardData.files)}
</script>"""


def check(stack,desk):
    def until(title):
        end = time.monotonic()+12
        while time.monotonic()<end:
            windows = desk("windows")["windows"]
            if any(w["title"].startswith(title) for w in windows):
                time.sleep(.25)
                return
            time.sleep(.08)
        raise AssertionError((title,windows,desk.logs(6)))
    def click(x,y,**more):
        desk("click",x=x,y=y,**more)
        time.sleep(.2)
    def key(keys):
        desk("key",keys=keys)
        time.sleep(.2)
    def drag(x,y,drop=True):
        click(1140,390)
        desk("drag",x=1216,y=182,to_x=x,to_y=y,seconds=1,drop=drop)
    def launch(*args):
        child = subprocess.Popen(args,env=env,stdout=desk.log,stderr=desk.log)
        stack.callback(child.wait,5)
        stack.callback(child.terminate)
        return child

    root = desk.home/".local/share/pacific-native"
    for folder in ("Documents","Desktop"):
        (root/folder).mkdir(exist_ok=True)
    (root/"Desktop/Folder").mkdir()
    sample = root/"Desktop/Notes #1.txt"
    sample.write_text("Desk")
    for name,text in (("A.txt","one"),("B.txt","two"),("C.csv","skip"),("D.txt","four")):
        (root/"Documents"/name).write_text(text)
    page = desk.home/"test.html"
    page.write_text(PAGE)
    # The service constructs the bubblewrap command from its own Wayland environment.
    addr = (desk.run/"bus-address").read_text().strip()
    env = dict(desk.env,DBUS_SESSION_BUS_ADDRESS=addr,GTK_USE_PORTAL="1",GDK_BACKEND="wayland",
               MOZ_ENABLE_WAYLAND="1",XDG_CURRENT_DESKTOP="PacificNative",XDG_SESSION_TYPE="wayland")
    stack.enter_context(patch.dict(os.environ,env,clear=True))
    assert addr.startswith("unix:path=")
    (desk.run/"bus").symlink_to(addr.split("=",1)[1].split(",",1)[0])
    flags = Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION
    bus = Gio.DBusConnection.new_for_address_sync(addr,flags,None,None)
    stack.callback(bus.close_sync,None)
    sharing = Controller(desk.home,True)
    sharing.mode = "read"
    stack.enter_context(panel.backend(sharing,str(desk.run)))
    key("super+n")
    key("super+r")
    key("super+w")
    appkit = len(sys.argv)>2
    if appkit:
        env["PACIFIC_NATIVE_PANEL"] = "1"
        launch(sys.argv[2],str(page))
    else:
        chrome = launch("chromium","--user-data-dir="+str(desk.home/"profile"),"--no-first-run","--no-default-browser-check",
                        "--password-store=basic","--ozone-platform=wayland","--window-size=760,600","--disable-background-networking","--app="+page.as_uri())
    until("Choose a file")
    if appkit:
        click(276,163)
    else:
        click(429,154)
    until("Finder")
    click(326,296)
    click(510,254)
    key("space")
    key("space")
    click(510,341,hold=["shift"])
    key("Return")
    until("picker A.txt one, B.txt two, D.txt four")
    if appkit:
        print("Pacific Browser selected three matching files through AppKit.",file=sys.stderr,flush=True)
        return
    print("Chromium selected three matching files.",file=sys.stderr,flush=True)
    drag(630,490,False)
    until("Hover")
    key("Escape")
    desk("release")
    time.sleep(.6)
    assert any(w["title"]=="Hover" for w in desk("windows")["windows"])
    drag(630,490)
    until("drop Notes #1.txt Desk")
    click(1140,390)
    click(1215,182)
    key("super+c")
    click(630,490)
    key("ctrl+v")
    until("paste Notes #1.txt Desk")
    # A second consumer takes the sandbox representation on the same private bus.
    token = subprocess.check_output(["wl-paste","--no-newline","--type",files.PORTAL],env=env,timeout=6).decode()
    assert token, "Missing portal transfer key"
    def retrieve():
        return bus.call_sync(files.DOCUMENTS,files.PATH,files.FACE,"RetrieveFiles",
                             GLib.Variant("(sa{sv})",(token,{})),None,0,3000,None).unpack()[0]
    assert retrieve()==[str(sample)]
    try:
        assert not retrieve()
    except GLib.Error as error:
        assert Gio.DBusError.get_remote_error(error)=="org.freedesktop.DBus.Error.AccessDenied"
    print("Drag cancellation, drop, paste and single-use portal transfer passed.",file=sys.stderr,flush=True)
    drag(1215,77)
    time.sleep(.6)
    assert not sample.exists() and (sample.parent/"Folder"/sample.name).read_text()=="Desk"
    chrome.terminate()
    chrome.wait(5)
    profile = desk.home/"firefox"
    profile.mkdir()
    firefox = launch("firefox","--no-remote","--profile",str(profile),str(page))
    until("Choose a file")
    click(152,130)
    until("Finder")
    click(330,514)
    click(516,273,count=2)
    click(510,254)
    key("Return")
    until("picker Notes.txt A sample file for tests.")
    print("Finder move and Firefox selection from Hybrid passed.",file=sys.stderr,flush=True)

    firefox.terminate()
    firefox.wait(8)
    click(1140,390)
    desk.app("textedit")
    desk("type",text="Attachment test")
    key("super+s")
    key("super+a")
    desk("type",text="Example.txt")
    key("Return")
    time.sleep(.4)
    saved = root/"Documents/Example.txt"
    assert saved.read_text()=="Attachment test"
    key("super+o")
    key("super+f")
    desk("type",text="B.txt")
    key("Return")
    key("Return")
    key("super+shift+s")
    key("super+a")
    desk("type",text="Example.txt")
    key("Return")
    key("Return")
    assert saved.read_text()=="Attachment test"
    desk("type",text="Duplicate.txt")
    key("Return")
    time.sleep(.4)
    assert (root/"Documents/Duplicate.txt").read_text()=="two"
    print("TextEdit saved, opened by search, declined replacement and saved a copy.",file=sys.stderr,flush=True)


if __name__=="__main__":
    with ExitStack() as stack:
        # Join the same test bus as Native. Keep its desktop behind external windows.
        folder = Path(stack.enter_context(tempfile.TemporaryDirectory()))
        server = folder/"labwc"
        server.write_text('#!/bin/sh\necho "$DBUS_SESSION_BUS_ADDRESS" > "$XDG_RUNTIME_DIR/bus-address"\nexec '+
                          shlex.quote(str(BASE/"windowserver/labwc"))+' "$@"\n')
        server.chmod(0o700)
        rules = native.RULES.replace('<action name="ToggleFullscreen"/>','<action name="Maximize"/><action name="ToggleAlwaysOnBottom"/>')
        stack.enter_context(patch.object(native,"RULES",rules))
        desk = stack.enter_context(native.NativeSandbox(BASE,width=1280,height=800,dark=False,extra={"PATH":str(folder)+":/usr/bin"}))
        check(stack,desk)
