"""One hidden desktop: python3 -I scene.py NAME GUARD(0/1) WAIT PROGRAM spec... ; prints which windows are visible."""
import os, sys, time, subprocess, signal, pathlib
here=pathlib.Path(__file__).resolve().parent; name,guard,wait,program,*specs=sys.argv[1:]
run=here/("run-"+name);
import shutil; shutil.rmtree(run,ignore_errors=True); run.mkdir(mode=0o700)
env={"PATH":"/usr/bin","HOME":str(run),"XDG_RUNTIME_DIR":str(run),"WLR_BACKENDS":"headless","WLR_RENDERER":"pixman","WLR_LIBINPUT_NO_DEVICES":"1","LANG":"C.UTF-8","NO_AT_BRIDGE":"1","GSETTINGS_BACKEND":"memory"}
(run/"labwc").mkdir(); (run/"labwc/rc.xml").write_text("<labwc_config/>")
(run/"labwc/autostart").write_text(f'echo "$DISPLAY $WAYLAND_DISPLAY" > {run}/where\n')
comp=subprocess.Popen(["/usr/lib/pacific-compositor/labwc","-C",str(run/"labwc")],env=env,stdout=open(run/"labwc.log","w"),stderr=subprocess.STDOUT)
kids=[]
try:
    for _ in range(100):
        if (run/"where").exists() and (run/"where").read_text().strip(): break
        time.sleep(.05)
    d,w=(run/"where").read_text().split(); assert w!="wayland-0" or env["XDG_RUNTIME_DIR"]==str(run)
    env.update(DISPLAY=d,WAYLAND_DISPLAY=w,GDK_BACKEND="x11")
    subprocess.run(["wlr-randr","--output","HEADLESS-1","--custom-mode","2560x1440"],env=env,capture_output=True)
    genv={k:v for k,v in env.items() if k not in("DISPLAY","WAYLAND_DISPLAY")}
    genv["ASAN_OPTIONS"]="detect_leaks=1"
    late=guard=="3"
    if late: f=subprocess.Popen([str(here/program),*specs],env=env,stdout=open(run/"fake.log","w"),stderr=subprocess.STDOUT); kids.append(f); time.sleep(3); guard="1"
    if guard!="0":
        if name=="update": (run/"c").mkdir(); shutil.copy(here/"client/wfica",run/"c/wfica"); program=str(run/"c/wfica")
        g=subprocess.Popen([str(here/("guard-check" if guard=="1" else "citrix-black-guard")),str(run/"c/wfica") if name=="update" else str(here/"client/wfica")],env=genv,stdout=open(run/"guard.log","w"),stderr=subprocess.STDOUT); kids.append(g); time.sleep(.4)
    kids.append(subprocess.Popen(["swaybg","-c","#2f7f5f"],env=env,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)); time.sleep(.3)
    if name=="update": shutil.copy(here/"client/wfica",run/"c/new"); os.replace(run/"c/new",run/"c/wfica")
    if not late: f=subprocess.Popen([str(here/program),*specs],env=env,stdout=open(run/"fake.log","w"),stderr=subprocess.STDOUT); kids.append(f)
    time.sleep(float(wait))
    if os.path.exists(here/(name+".then.py")): subprocess.run(["/usr/bin/python3",str(here/(name+".then.py"))],env=env); time.sleep(.7)
    subprocess.run(["grim","-s","0.25",str(here/(name+".png"))],env=env)
    os.environ["DISPLAY"]=d
    sys.path.insert(0,"/usr/lib/python%d.%d/site-packages"%sys.version_info[:2])
    from Xlib import display
    x=display.Display(d); out=[]
    for q in x.screen().root.query_tree().children:
        try:
            t=q.get_wm_name(); a=q.get_attributes(); geo=q.get_geometry()
            if t and t!="loading" and geo.width>50: out.append(f"{t} {geo.width}x{geo.height} {'SHOWN' if a.map_state==2 else 'hidden'}")
        except Exception: pass
    x.close()
    if guard!="0":
        cpu=lambda p:sum(map(int,open(f"/proc/{p}/stat").read().rsplit(")",1)[1].split()[11:13]))*10
        files=len(os.listdir(f"/proc/{g.pid}/fd")); used=cpu(g.pid); sw=lambda:int([l for l in open(f"/proc/{g.pid}/status") if l.startswith("voluntary")][0].split()[1])
        s0=sw(); time.sleep(2); s1=sw(); f.terminate(); f.wait(); time.sleep(.5); files2=len(os.listdir(f"/proc/{g.pid}/fd")); alive=g.poll() is None
        extra=f"guard alive={alive}, processor {used} ms, wake-ups in 2 quiet s: {s1-s0}, open files with/without session {files}/{files2}, memory {[l.split()[1] for l in open(f'/proc/{g.pid}/status') if l.startswith('VmRSS')][0]} kB"
    else: extra="no guard"
    print(f"=== {name}: {extra}\n  "+"\n  ".join(out)+"\n  log: "+" | ".join((run/"guard.log").read_text().split("\n")) if guard!="0" else f"=== {name}: {extra}\n  "+"\n  ".join(out))
    print("  client:", (run/"fake.log").read_text().replace("\n"," | ")[:300])
finally:
    for k in kids:
        if k.poll() is None: k.terminate(); k.wait()
    comp.terminate(); comp.wait()
