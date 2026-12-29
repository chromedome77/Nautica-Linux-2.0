"""The monitor goes away and comes back while a stand-in for the Citrix client runs, on a hidden desktop of its own.
python3 -I monitor.py FOLDER GUARD   FOLDER has client/wfica (fake.c); GUARD is the helper to test.
Every place that a window is given is written down, with the time since the monitor came back."""
import os, sys, time, subprocess, pathlib, shutil, tempfile, threading
base=pathlib.Path(sys.argv[1]).resolve(); guard=sys.argv[2]
run=pathlib.Path(tempfile.mkdtemp(dir=base,prefix="run-"))
env={"PATH":"/usr/bin","HOME":str(run),"XDG_RUNTIME_DIR":str(run),"WLR_BACKENDS":"headless","WLR_RENDERER":"pixman","WLR_LIBINPUT_NO_DEVICES":"1","LANG":"C.UTF-8","NO_AT_BRIDGE":"1","GSETTINGS_BACKEND":"memory"}
(run/"labwc").mkdir(); (run/"labwc/rc.xml").write_text("<labwc_config/>"); (run/"labwc/autostart").write_text(f'echo "$DISPLAY $WAYLAND_DISPLAY" > {run}/where\n')
kids=[subprocess.Popen(["/usr/lib/pacific-compositor/labwc","-C",str(run/"labwc")],env=env,stdout=open(run/"labwc.log","w"),stderr=subprocess.STDOUT)]
try:
    for _ in range(100):
        if (run/"where").exists() and (run/"where").read_text().strip(): break
        time.sleep(.05)
    d,w=(run/"where").read_text().split(); env.update(DISPLAY=d,WAYLAND_DISPLAY=w,GDK_BACKEND="x11")
    output=lambda *a:subprocess.run(["wlr-randr","--output","HEADLESS-1",*a],env=env,capture_output=True)
    output("--custom-mode","2560x1440")
    kids.append(subprocess.Popen([guard,str(base/"client/wfica")],env={k:v for k,v in env.items() if k not in("DISPLAY","WAYLAND_DISPLAY")},stdout=open(run/"guard.log","w"),stderr=subprocess.STDOUT)); time.sleep(.4)
    kids.append(subprocess.Popen([str(base/"client/wfica"),"Explorer|300|200|1000|600|black|0|0","Edge|900|500|1200|700|white|0|0","Hidden|100|100|700|500|white|0|0","Search|0|0|2560|1440|black|1|0"],env=env,stdout=open(run/"fake.log","w"),stderr=subprocess.STDOUT)); time.sleep(4)
    sys.path.insert(0,"/usr/lib/python%d.%d/site-packages"%sys.version_info[:2])
    from Xlib import display,X
    x=display.Display(d); root=x.screen().root; seen=[]; zero=[None]; names={}
    for q in root.query_tree().children:
        try:
            if q.get_wm_name() in("Explorer","Edge","Hidden","Search"): names[q.id]=q.get_wm_name(); q.change_attributes(event_mask=X.StructureNotifyMask)
        except Exception: pass
    x.sync()
    def turn(seconds):
        end=time.time()+seconds
        while time.time()<end:
            while x.pending_events():
                e=x.next_event()
                if zero[0]:
                    t=f"{time.time()-zero[0]:5.1f} s"
                    if e.type==X.ConfigureNotify: seen.append(f"{t} {names.get(e.window.id)} at {e.x},{e.y} {e.width}x{e.height}")
                    elif e.type in(X.MapNotify,X.UnmapNotify): seen.append(f"{t} {names.get(e.window.id)} {'shown' if e.type==X.MapNotify else 'hidden'}")
            time.sleep(.02)
    hidden=next(x.create_resource_object("window",i) for i,n in names.items() if n=="Hidden")
    hidden.unmap(); x.sync(); turn(.5)
    output("--off"); turn(2); zero[0]=time.time(); output("--on"); turn(5); hidden.map(); x.sync(); turn(2.5)
    print("\n".join(seen)); print("--- places at the end")
    for i,n in names.items():
        q=x.create_resource_object("window",i); g=q.get_geometry(); print(n,g.x,g.y,f"{g.width}x{g.height}",{0:"hidden",2:"shown"}.get(q.get_attributes().map_state))
    x.close()
finally:
    for k in reversed(kids): k.terminate()
    for k in kids:
        try: k.wait(5)
        except subprocess.TimeoutExpired: k.kill()
print("--- helper"); print((run/"guard.log").read_text()); shutil.rmtree(run)
