"""Run only inside the disposable access VM. The browser receives a local URL."""
import ctypes
import http.server
import os
from pathlib import Path
import socket
import subprocess
import sys
import threading

assert Path("/nautica-test-disk").exists() and os.getuid() == 1000
assert Path.home() == Path("/home/tester") and not os.getgroups()
sys.path.insert(0, "/opt/nautica-linux-2.0/usr/lib/pacific-native")
import naut
from host.core.safety import no_dumps
from host.apps import app_service, terminal_service, fedora_access

no_dumps()
lib = ctypes.CDLL(None)
assert lib.prctl(66,0,0,0,0) == 3 and lib.prctl(3,0,0,0,0) == 0
print("Broker denies executable memory gains and dumps. No supplementary groups.")
base = Path.home()
home = base/fedora_access.PRIVATE
home.mkdir(parents=True, exist_ok=True)
assert fedora_access.account(home) == base
os.environ.update(HOME=str(home), WAYLAND_DISPLAY="wayland-probe")
display = socket.socket(socket.AF_UNIX)
display.bind("/run/user/1000/wayland-probe")
seen = set()


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.end_headers()
        self.wfile.write(b"<html><body>browser probe</body></html>")
        seen.add(self.path)


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
threading.Thread(target=server.serve_forever, daemon=True).start()
url = "http://127.0.0.1:%d/" % server.server_port
child, fd = terminal_service.spawn_pty(home)
try:
    os.write(fd, f"""set -e
trap 'exit 1' ERR
test "$HOME" = /home/tester
test "$PWD" = "$HOME"
echo user > "$HOME/file"
echo shared > /mnt/work/mounted
if touch /etc/denied || touch /home/other/denied; then exit 2; fi
python3 -IB -c 'import urllib.request; assert b"browser probe" in urllib.request.urlopen("{url}shell").read()'
exit 0
""".encode())
    assert child.wait(timeout=50) == 0
finally:
    os.close(fd)
assert (base/"file").read_text().strip() == "user" and Path("/mnt/work/mounted").read_text().strip() == "shared"
assert "/shell" in seen and not os.access("/etc", os.W_OK) and not os.access("/home/other", os.W_OK)
print("Terminal wrote home and mount, reached HTTP and could not write /etc or another user's home.")

controller = app_service.Controller()
controller.open(base)
# Under QEMU software emulation, importing GTK can exceed the normal five seconds.
from host.core import safety
original_output = safety.output
def guest_output(args, *, timeout, **kw):
    return original_output(args, timeout=max(35,timeout), **kw)
safety.output = guest_output
controller.look()
safety.output = original_output
print("Guest launchers", len(controller.shared), len(controller.spaces))
if not controller.shared:
    libdir = "/opt/nautica-linux-2.0/usr/lib/pacific-native"
    subprocess.run(["python3","-IB",libdir+"/naut.py",libdir+"/host/apps/shared_apps.napp","list"],check=True)
item = next(a for a in controller.shared.values() if a.launcher == "org.mozilla.firefox")
args, stamp = controller.spec(item.key, item)
plan = controller.policy(item.key, stamp, args, item.launcher)
assert plan.mode == "account" and plan.account_home == base


def headless(command, env, cwd):
    assert env["HOME"] == str(base) and "--no-sandbox" not in command
    env.update(MOZ_HEADLESS="1", MOZ_DISABLE_LANGPACKS="1", GIO_USE_VFS="local")
    return subprocess.Popen([*command, "--headless", "--screenshot", str(base/"browser.png"), url+"firefox"],
                            env=env, cwd=cwd)


controller.spawn = headless
assert controller.launch(item.key, lambda:False) == "started"
browser = controller.children[item.key][0]
assert browser.wait(timeout=150) == 0 and "/firefox" in seen
assert (base/"browser.png").read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"
assert not (home/"browser.png").exists()
server.shutdown()
display.close()
print("Firefox rendered a loopback page and wrote a PNG to the Fedora home.")
