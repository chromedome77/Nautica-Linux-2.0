"""PacificBench in an isolated home, with both its engine and a controlled score stream."""
from pathlib import Path
import os
import signal
import subprocess
import sys
sys.path.insert(0,str(Path(__file__).resolve().parent))
from swift_controls import app, root, Sandbox, wait, refused

worker = '''#!/usr/bin/python3 -I
import os,signal,sys
from pathlib import Path
home = Path.home()
if sys.argv[1] == "scenes":
    for name in ("Architecture","Particles","Photo","Desktop"):
        (Path(sys.argv[2])/(name+".png")).write_bytes(b"")
    sys.exit()
print('{"part":"info","cpu":"Example","fast":1}',flush=True)
if sys.argv[1] == "all":
    score = (home/"points").read_text()
    print('{"part":"score","mode":"single","points":'+score+'}',flush=True)
    if score == "777":
        sys.stderr.write("private-diagnostic"*8192)
        sys.stderr.flush()
        (home/"waiting").write_text(str(os.getpid()))
        signal.alarm(20)
        signal.pause()
'''


def stop_engine(parent, engine, home):
    # Read only children of the app on this private bus. Pin and recheck before signalling it.
    for children in Path(f"/proc/{parent}/task").glob("*/children"):
        try:
            pids = children.read_text().split()
        except FileNotFoundError:
            continue
        for pid in pids:
            child = Path("/proc")/pid
            try:
                fd = os.pidfd_open(int(pid))
                try:
                    if ((child/"exe").samefile(engine)
                            and (child/"cmdline").read_bytes().split(b"\x00")[1:]==[b"all",b""]
                            and b"HOME="+os.fsencode(home) in (child/"environ").read_bytes().split(b"\x00")):
                        signal.pidfd_send_signal(fd,signal.SIGKILL)
                        return True
                finally:
                    os.close(fd)
            except (FileNotFoundError,ProcessLookupError):
                continue


def check(desk,binary):
    name = "local.pacific.Bench"
    with app(desk,name,binary) as ui:
        ui.find("Run Benchmark",enabled=True,stable=True,timeout=14)
        desk("key",keys="super+2")
        ui.find("Start Sustained Load",enabled=True)
        ui.press(ui.find("5 min",stable=True))
        wait(lambda: ui.find("5 min").node.get_description()=="Selected")
        assert ui.find("1 min").node.get_description()!="Selected"
        desk("key",keys="super+1")
        ui.press(ui.find("Run Benchmark",stable=True))
        ui.find("Stop",enabled=True)
        desk("key",keys="super+period")
        ui.find("Run Benchmark",enabled=True,timeout=8)
        ui.find("Single-Core unmeasured","label")
        print("Real engine launched, keyboard navigation and Stop passed.",flush=True)
    helper = desk.home/"worker"
    helper.write_text(worker)
    helper.chmod(0o700)
    env = dict(PACIFIC_BENCH=str(helper), PACIFIC_BENCH_QUIET="1")
    points = desk.home/"points"
    points.write_text("123")
    with app(desk,name,binary,**env) as ui:
        ui.press(ui.find("Run Benchmark",enabled=True,stable=True))
        ui.find("Single-Core 123 points","label",timeout=10)
        ui.find("Run Again",enabled=True)
        saved = wait(lambda: next(desk.home.rglob("Last Results.json"),None))
        previous = saved.read_bytes()
        desk("key",keys="super+shift+c")
        ui.find("The results are on the clipboard.","label")
        assert "123 points" in subprocess.check_output(["wl-paste","-n"],env=desk.env,text=True,timeout=4)
        points.write_text("777")
        desk("key",keys="super+r")
        ui.find("Stop",enabled=True)
        refused(ui,ui.find("Compare",enabled=False))
        ui.find("Single-Core 777 points","label",timeout=10)
        # Only the disposable helper blocked in this test. Pin the process before checking identity.
        pid = int((desk.home/"waiting").read_text())
        fd = os.pidfd_open(pid)
        try:
            args = Path(f"/proc/{pid}/cmdline").read_bytes().split(b"\x00")
            assert args[-3:]==[os.fsencode(helper),b"all",b""]
            signal.pidfd_send_signal(fd,signal.SIGKILL)
        finally:
            os.close(fd)
        ui.find("Measurement failed. Previous results preserved.","label")
        ui.find("Single-Core 123 points","label")
        assert not any("private-diagnostic" in c.name for c in ui.read())
        assert previous==saved.read_bytes()
        points.write_text("456")
        ui.press(ui.find("Run Again",enabled=True,stable=True))
        ui.find("Single-Core 456 points","label",timeout=10)
        ui.find("Save Report",enabled=True)
        desk("key",keys="super+shift+s")
        report = wait(lambda: next((desk.home/"Documents").glob("PacificBench*.html"),None))
        assert "456" in report.read_text()
    with app(desk,name,binary) as ui:
        ui.find("Single-Core 456 points","label")
        run = ui.find("Run Again",enabled=True,stable=True)
        parent = run.node.get_process_id()
        previous = saved.read_bytes()
        ui.press(run)
        wait(lambda: stop_engine(parent,binary.parents[1]/"Helpers/bench",desk.home))
        ui.find("Measurement failed. Previous results preserved.","label")
        ui.find("Single-Core 456 points","label")
        ui.find("Run Again",enabled=True)
        assert saved.read_bytes()==previous
        print("Partial failure, restoration, copy, retry, export, relaunch and real engine termination passed.",flush=True)


if __name__=="__main__":
    if len(sys.argv)==2:
        for scale in (1,2):
            subprocess.run([sys.executable,"-IB",__file__,sys.argv[1],str(scale)],check=True,timeout=100)
    else:
        scale = int(sys.argv[2])
        with Sandbox(root,width=1360*scale,height=940*scale,dark=scale==1,scale=scale,software=True) as desk:
            check(desk,Path(sys.argv[1]).resolve()/"PacificBench.app/Contents/MacOS/PacificBench")
