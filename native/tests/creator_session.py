"""Exercise only processes launched below a fresh private Wayland server. No passwords or host display."""
import os,sys,signal,json,time,subprocess as sp
from pathlib import Path
native=Path(__file__).resolve().parents[1]
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox
def ui():
    found={}
    pending=[d.process.pid]
    while pending:
        pid=pending.pop()
        try:
            p=Path('/proc',str(pid))
            if (p/'comm').read_text().strip()=='PacificNative':
                args=(p/'cmdline').read_bytes().split(b'\0')
                found['app' if b'--activity-window' in args else 'shell']=pid
            for path in (p/'task').glob('*/children'):pending.extend(map(int,path.read_text().split()))
        except OSError:pass
    return found
def wait(f,seconds=6):
    stop=time.monotonic()+seconds
    while time.monotonic()<stop:
        if f():return
        time.sleep(.02)
    raise AssertionError((ui(),d('windows'),nav(),d.logs(10)))
def nav():
    return json.loads((d.run/'pacific-pilot/navigation').read_text())
def shot(name):
    time.sleep(.5)
    d('look',path=str(out/(name+'.png')),cursor=False)
    print(name,ui(),nav(),d('windows'),flush=True)
def kill(role,how):
    pid=ui()[role]
    fd=os.pidfd_open(pid)
    try:
        assert ui()[role]==pid
        signal.pidfd_send_signal(fd,how)
    finally:os.close(fd)
def opened():
    return 'app' in ui() and any(w['title']=='Activity Monitor' for w in d('windows')['windows'])
out=Path(sys.argv[2]).resolve()
out.mkdir(exist_ok=True)
with NativeSandbox(native,width=1280,height=800,software=False,settings=dict(aiNoWeekly=1,logoStill=1,dock_hide=1,reduceMotion=1,desktop_icons=0),extra={'NAUTICA_SEPARATE_ACTIVITY':'1'},samples=False) as d:
    shell=ui()['shell']
    d.app('activity')
    wait(opened)
    time.sleep(1)
    shot('monitor')
    app=ui()['app']
    d('click',x=202,y=150)
    wait(lambda:not any(w.get("active") and w["title"]=="Activity Monitor" for w in d("windows")["windows"]))
    d.app("activity")
    wait(lambda:any(w.get("active") and w["title"]=="Activity Monitor" for w in d("windows")["windows"]))
    assert ui()["app"]==app
    d('click',x=182,y=150)
    wait(lambda:'app' not in ui())
    d.app("activity")
    wait(opened)
    assert ui()["app"]!=app
    print("Minimize, reactivate, close and relaunch passed.")
    kill('app',signal.SIGSTOP)
    d('click',x=58,y=420)
    d.app('calculator')
    wait(lambda:nav()['app']=='math')
    d('key',keys='super+space')
    wait(lambda:nav()['overlay']=='spotlight')
    shot('frozen')
    d('key',keys='Escape')
    kill('app',signal.SIGKILL)
    wait(lambda:'app' not in ui())
    assert ui()['shell']==shell and nav()['app']=='math'
    shot('survived')
    d.app('activity')
    wait(opened)
    app=ui()['app']
    shot('relaunched')
    start=time.monotonic()
    kill('shell',signal.SIGKILL)
    wait(lambda:ui().get('shell',shell)!=shell and nav()['app']=='desktop',10)
    print('Shell restart through first navigation in ms',round((time.monotonic()-start)*1000,2))
    assert ui()['app']==app and opened()
    shot('restored')
    d('click',x=58,y=420)
    d('key',keys='super+space')
    wait(lambda:nav()['overlay']=='spotlight')
    d('key',keys='Escape')
    wait(lambda:nav()['overlay']=='none')
    assert ui()['app']==app and opened()
    print('Fault containment and independent app survival passed.')
    # Check the compositor lock survives another Swift shell failure, only in this temporary seat.
    assert d.env["WLR_BACKENDS"]=="headless" and d.env["XDG_RUNTIME_DIR"]==str(d.run)
    lock=sp.Popen([sys.executable,'-IB',native/'naut.py',native/'host/desktop/lock_service.ndesk','keep'],
                  env=dict(d.env,PACIFIC_NATIVE_SEAT='1',GDK_BACKEND='wayland'),start_new_session=True,
                  stdout=sp.DEVNULL,stderr=sp.DEVNULL,stdin=sp.DEVNULL)
    try:
        held=d.run/'lock/held'
        wait(held.exists,7)
        time.sleep(.5)
        def side():
            return sp.check_output(["grim","-g","32,240 80x80","-t","ppm","-"],env=d.env,timeout=4)
        secure=side()
        assert len(set(secure[40:]))>8
        shell=ui()['shell']
        kill('shell',signal.SIGKILL)
        wait(lambda:ui().get('shell',shell)!=shell,6)
        time.sleep(.6)
        assert held.exists() and lock.poll() is None and ui()['app']==app
        assert side()==secure
        print("Headless lock survived a second shell crash, original app still running.")
    finally:
        if lock.poll() is None:os.killpg(lock.pid,signal.SIGTERM)
        lock.wait(4)
