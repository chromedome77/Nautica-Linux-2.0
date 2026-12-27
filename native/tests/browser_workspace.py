"""Private desktop only. Verify an offline Firefox fixture under the existing guest policy."""
from pathlib import Path
import os
import subprocess
import sys
import time

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.core.isolation import Workspace, guest_command
from host.core.registry import REGISTRY
from host.core.safety import no_dumps

# A fixed local page, never a command line URL. Check two rendered color bands.
runner = """
import os,sys,socket
from pathlib import Path
assert set(socket.if_nameindex())=={(1,"lo")}
assert set(os.listdir("/run"))=={"pacific","display"}
assert not Path("/home/pacific/Documents").exists()
assert not Path("/dev/dri").exists()
sys.path.insert(0,"/etc")
from restrict import restrict
program="/usr/lib/firefox/firefox"
os.mkdir("/home/pacific/profile",0o700)
os.environ["MOZ_ENABLE_WAYLAND"]="1"
page="file:///home/pacific/sample.html"
Path("/home/pacific/sample.html").write_text("<!doctype html><title>Pacific offline test</title><body style='margin:0;background:rgb(18,157,114)'><div style='height:50vh;background:rgb(103,61,211)'></div>")
Path("/home/pacific/profile/user.js").write_text('user_pref("browser.startup.homepage_override.mstone","ignore");\\nuser_pref("browser.aboutwelcome.enabled",false);\\n')
restrict(program)
os.execv(program,[program,"-no-remote","-profile","/home/pacific/profile","-url",page])
"""


def main():
    no_dumps()
    if os.getenv("PACIFIC_TEST")!="1":
        raise SystemExit("Use a private Pacific test desktop.")
    # Run the existing namespace, bus and child restrictions first.
    subprocess.run([sys.executable,"-IB",str(Path(__file__).with_name("boundary.py"))],
                   check=True,timeout=24,stdout=sys.stderr)
    workspace=Workspace(REGISTRY["terminal"],[])
    try:
        root=Path(workspace.folder.name)
        for _ in range(100):
            sock=next((s for s in root.glob("wayland-*") if s.is_socket()),None)
            if sock:break
            time.sleep(.05)
        assert sock
        guest=guest_command(str(sock),["/usr/bin/python3","-I","-c",runner],interactive=True)
        assert "--unshare-net" in guest and "--disable-userns" in guest
        workspace.client=subprocess.Popen(guest,env={"PATH":"/usr/bin"},stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL)
        for _ in range(45):
            if workspace.client.poll() is not None:
                raise AssertionError("Firefox did not stay open under the guest restrictions")
            frame=subprocess.run(["/usr/bin/grim","-s","0.25","-t","ppm","-"],timeout=2,
                env={"XDG_RUNTIME_DIR":str(root),"WAYLAND_DISPLAY":sock.name},capture_output=True)
            if all(frame.stdout.count(color)>400 for color in (bytes([18,157,114]),bytes([103,61,211]))):
                print("Firefox rendered the offline page on the private Labwc socket.",file=sys.stderr)
                return
            time.sleep(.3)
        raise AssertionError("Offline page could not be verified")
    finally:
        workspace.close()
        assert not root.exists()


if __name__=="__main__":
    main()
