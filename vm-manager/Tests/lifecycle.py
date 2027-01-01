"""Exercise only disposable domains and disks in a fresh libvirt session."""
from pathlib import Path
import hashlib
import json
import os
import signal
import subprocess as sp
import sys
import tempfile
import time
from contextlib import ExitStack
from PIL import Image

tools=Path(sys.argv[1]).resolve()
images=Path(sys.argv[2]).resolve()
with tempfile.TemporaryDirectory(prefix="v-",dir="/tmp") as tmp, ExitStack() as cleanup:
    home=Path(tmp)
    runtime=home/"run"
    runtime.mkdir(mode=0o700)
    path=home/"Projects/NauticaOS/Previews"
    path.mkdir(parents=True)
    (path/"Hardware-7.3.11-nautica").symlink_to(images)
    env={**os.environ,"HOME":tmp,"XDG_RUNTIME_DIR":str(runtime)}
    def call(*args,error=False):
        proc=sp.run([tools/"machines",*args],env=env,capture_output=True,timeout=70)
        result=json.loads(proc.stdout)
        assert (proc.returncode==0)==(not error),result
        return result
    cli=home/"nautica-vm"
    cli.symlink_to(tools/"machines")
    def shell(*args):
        return sp.check_output([cli,*args],env=env,text=True,timeout=45)
    def machine(report,key):
        return next(m for m in report["machines"] if m["id"]==key)
    def virsh(*args):
        uri="qemu+unix:///session?socket="+str(runtime/"nautica-vm/libvirt/virtqemud-sock")
        return sp.run([tools/"usr/bin/virsh","-c",uri,*args],capture_output=True,timeout=15,
                      env={**env,"LD_LIBRARY_PATH":str(tools/"usr/lib")})
    def start(key):
        result=machine(call("headless",key),key)
        cleanup.callback(virsh,"destroy",key)
        return result
    def wait_for_login(key):
        # The guest ignores ACPI power until PID 1 has installed its button handler.
        frame=home/"login.ppm"
        began=time.monotonic()
        while time.monotonic()-began<90:
            frame.unlink(missing_ok=True)
            shot=virsh("screenshot",key,frame)
            assert shot.returncode==0,shot.stderr
            with Image.open(frame) as image:
                if image.size==(1280,800):
                    r,g,b=image.convert("RGB").getpixel((640,270))
                    if r<120 and g>170 and b>160:
                        print("Graphical login after",round(time.monotonic()-began,1),"seconds",flush=True)
                        return
            time.sleep(1)
        raise AssertionError("No graphical login")
    def stop(key):
        for i in range(6):
            if machine(call("list"),key)["state"]=="Off":return
            if i in (0,3):call("shutdown",key)
            time.sleep(2)
        raise AssertionError("Guest did not stop")
    def restart():
        pid=int((runtime/"nautica-vm/libvirt/virtqemud.pid").read_text())
        assert (Path("/proc")/str(pid)/"comm").read_text().strip()=="virtqemud"
        os.kill(pid,signal.SIGTERM)
        for _ in range(80):
            if not Path("/proc",str(pid)).exists():return
            time.sleep(.1)
        raise AssertionError("Session did not stop")
    # A daemon inheriting Swift Foundation's child socket delays completion until it exits.
    r,w=os.pipe()
    try:
        first=sp.run([tools/"machines","list"],env=env,pass_fds=(w,),capture_output=True,timeout=10,check=True)
        os.close(w)
        os.set_blocking(r,False)
        assert os.read(r,1)==b""
        report=json.loads(first.stdout)
    finally:
        os.close(r)
    assert report["kvm"] and report["qemu"]=="11.2.0" and report["session"]=="12.10.0",report
    print(report["gpu"],flush=True)
    key=report["machines"][0]["id"]
    assert "verified" in shell("check","primary")
    assert "Nautica OS LTS" in shell("list")
    assert json.loads(shell("--json","status","backup"))["machines"]==report["machines"][1:]
    call("start","unknown",error=True)
    assert machine(call("cpus",key),key)["cpus"]==8
    if not report["ready"]:
        call("arc",key)
    guest=start(key)
    assert guest["state"]=="Running" and not guest["attached"]
    call("headless",key,error=True)
    call("ram",key,error=True)
    assert "Paused" in shell("pause","primary")
    restart()
    report=call("list")
    assert machine(report,key)["state"]=="Paused" and report["note"],report
    assert machine(call("resume",key),key)["state"]=="Running"
    wait_for_login(key)
    stop(key)
    print("Reconnected to paused VM, resumed and shut down",flush=True)
    raw=home/"guest & disk.raw"
    raw.write_bytes(os.urandom(2<<20))
    original=raw.read_bytes()
    key=call("import",raw)["selected"]
    assert "passed" in call("check",key)["note"]
    disk=home/".local/share/nautica-vm/machines"/key/"system.qcow2"
    copy=call("import",disk)["selected"]
    assert copy!=key and raw.read_bytes()==original
    profile=disk.parent/"profile.json"
    saved=profile.read_bytes()
    profile.write_text('{"kind": []}')
    assert "Skipped" in call("list")["note"] and disk.is_file()
    profile.write_bytes(saved)
    broken=home/"broken.qcow2"
    h=bytearray(disk.read_bytes()[:104])
    h[15]=1
    broken.write_bytes(h)
    assert "standalone" in call("import",broken,error=True)["error"]
    call("import",home,error=True)
    iso=home/"installer.iso"
    iso.write_bytes(original)
    new=call("import",iso)["selected"]
    assert machine(call("net",new),new)["net"]
    assert not machine(call("eject",new),new)["media"]
    print("Independent RAW and QCOW2 copies, invalid imports, ISO provisioning and eject passed",flush=True)
    trial=images/"Nautica-Hardware.img"
    key=call("import",trial)["selected"]
    assert start(key)["state"]=="Running"
    wait_for_login(key)
    stop(key)
    assert "passed" in call("check",key)["note"]
    with trial.open("rb") as f:
        assert hashlib.file_digest(f,"sha256").hexdigest()==json.loads((images/"inventory.json").read_text())["digests"][trial.name]
    cleanup.close()
    restart()
    print("UEFI disk boot and source checksum passed")
