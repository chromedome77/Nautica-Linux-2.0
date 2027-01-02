"""python3 -IB native/tests/sandbox_cursor.py Desktop extracted/usr/lib/pacific-native"""
from pathlib import Path
import os, subprocess, sys, time
from PIL import Image, ImageChops

sys.path[:0]=sys.argv[1:3]
import naut
from host.apps import app_sandbox
from pacificpilot.sandbox import Sandbox

with Sandbox(width=1650,height=1080,software=True,dark=False,samples=False) as d:
    os.environ["XDG_RUNTIME_DIR"]=str(d.run)
    root=d.home/"guest"
    root.mkdir(mode=0o700)
    command,env=app_sandbox.prepare(d.home,"demo","Demo",["/usr/bin/foot","-e","/usr/bin/sleep","40"],
                                    "isolated",root,str(d.run/d.env["WAYLAND_DISPLAY"]))
    child=subprocess.Popen(command,env=env,cwd=root,stdout=d.log,stderr=d.log)
    def shot(x,y,cursor=True):
        d("move",x=x,y=y)
        time.sleep(.4)
        path=d.home/"capture.png"
        d("look",cursor=cursor,path=str(path))
        return Image.open(path).convert("RGB").crop((785,410,1650,880))
    def change(a,b):return ImageChops.difference(a,b).getbbox()
    try:
        until=time.monotonic()+10
        while not any(w['title'].endswith('Demo') for w in d('windows')['windows']):
            assert child.poll() is None and time.monotonic()<until,d.logs(10)
            time.sleep(.1)
        time.sleep(1)
        blank=shot(1600,800,False)
        inside=shot(1010,610)
        left=shot(1600,800)
        back=shot(1010,610)
        for image,x,y in [(inside,225,200),(left,815,390),(back,225,200)]:
            box=change(image,blank)
            assert box and x-36<=box[0]<box[2]<=x+36 and y-36<=box[1]<box[3]<=y+36,(x,y,box)
        assert not change(inside,back)
        assert "Traceback" not in d.logs(50)
        print("One cursor in the app, on the desktop and on return")
    finally:
        if child.poll() is None:child.terminate()
        child.wait(8)
