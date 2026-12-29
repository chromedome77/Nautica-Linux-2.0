"""Use the installed Nautica launch command with Pilot's disposable home, bus and compositor."""
import os, subprocess, sys, tempfile, time
from pathlib import Path
sys.path.insert(0,"/usr/lib/pacific-native")
import naut
from host.apps import app_service, shared_apps

home = Path.home()
assert home.name=="home" and home.parent.name.startswith("pacific-pilot-") and os.environ["PACIFIC_TEST"]=="1"
app = Path(sys.argv[1]).resolve()
bundle = home/"Applications/Tern.app"
assert not bundle.exists()
subprocess.run(["cp","-a","--reflink=auto",app,bundle],check=True)
root = Path(__file__).resolve().parents[1]
entry = shared_apps.Shared("local.app.Tern","Tern",("/usr/bin/pacific","open",str(bundle),"https://www.google.com/"),str(home),native=True)
os.environ["PACIFIC_NATIVE_SEAT"]="1"
with tempfile.TemporaryDirectory(dir=home) as work:
    args,env = app_service.command(entry.key,entry.argv[0],work,home,entry)
    assert args[1].startswith("DBUS_SESSION_BUS_ADDRESS=")
    args[1]="DBUS_SESSION_BUS_ADDRESS="+os.environ["DBUS_SESSION_BUS_ADDRESS"]
    env.pop("PIPEWIRE_RUNTIME_DIR",None)
    env.pop("PULSE_SERVER",None)
    env.update(PACIFIC_TEST="1",PACIFICWEB_QUIET="1",LIBGL_ALWAYS_SOFTWARE="1",DBUS_SYSTEM_BUS_ADDRESS=os.environ["DBUS_SYSTEM_BUS_ADDRESS"])
    child = subprocess.Popen(args,cwd=work,env=env)
    try:
        for _ in range(60):
            assert child.poll() is None
            time.sleep(.1)
        subprocess.run(["grim","-s","0.75",str(root/".build/launch.png")],check=True)
        print("Captured the test window")
        assert child.wait(45)==0
        print("Native launcher exited successfully")
    finally:
        if child.poll() is None:child.terminate()
