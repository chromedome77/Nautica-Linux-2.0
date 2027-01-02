"""Integration probe for the private test desktop. No test IPC exists in the broker."""
import os
from pathlib import Path
import subprocess
import sys
import time
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.core.isolation import Workspace, guest_command
from host.core.registry import REGISTRY

probe = """
import os, pathlib, socket, subprocess, sys
P=pathlib.Path
assert socket.gethostname()=='pacific-guest'
assert os.getenv('WAYLAND_DISPLAY')=='/run/display'
assert P('/run/display').is_socket()
assert not any(os.getenv(k) for k in ('DISPLAY','WAYLAND_SOCKET','XAUTHORITY','PACIFIC_TEST_SECRET'))
assert not P(sys.argv[1]).exists() and not P(sys.argv[2]).exists()
assert not P('/dev/dri').exists() and not P('/dev/nvidia0').exists()
assert not P('/home/pacific/Documents').exists()
assert not P('/run/native-data').exists()
assert not P('/run/hardware').exists() and not P('/run/system').exists()
assert not P('/run/forecast').exists()
assert not any(P('/run',item).exists() for item in ('console','player','applications','activity','assistant','patch-review','network','firewall'))
assert P('/etc/passwd').read_text().split(':')[0]=='pacific'
assert P('/etc/group').read_text().split(':')[0]=='pacific'
assert set(os.listdir('/run'))=={'pacific','display'}
assert not os.listdir('/usr/share/applications') and not os.listdir('/usr/share/dbus-1/services')
assert set(os.listdir('/proc/sys/net')) and set(socket.if_nameindex())=={(1,'lo')}
for name in ('pid','mnt','user','ipc','net','uts'):
    assert os.readlink('/proc/self/ns/'+name) not in sys.argv[3:]
command=['gdbus','call','--session','--dest','org.freedesktop.DBus',
         '--object-path','/org/freedesktop/DBus','--method','org.freedesktop.DBus.ListActivatableNames']
services=subprocess.check_output(command,text=True)
print('Private bus',services.strip(),flush=True)
assert 'org.freedesktop.DBus' in services and services.count('org.')==1
result=subprocess.run(command[:-1]+['org.freedesktop.DBus.StartServiceByName','org.gnome.Calculator','0'],capture_output=True)
assert result.returncode and b'ServiceUnknown' in result.stderr
subprocess.run(['wayland-info'],stdout=subprocess.DEVNULL,check=True)
subprocess.run([sys.executable,'-I','-c','import os; assert os.getenv("WAYLAND_DISPLAY")=="/run/display"'],check=True)
sys.path.insert(0,'/etc')
from restrict import restrict
restrict('/usr/bin/true')
try:
    subprocess.run(['/usr/bin/false'])
except PermissionError:
    pass
else:
    raise AssertionError('Unapproved child executed')
subprocess.run(['/usr/bin/true'],check=True)
print('Child policy, namespaces, display, D-Bus and mounts passed',flush=True)
"""

seat = Path(os.environ['XDG_RUNTIME_DIR']) / os.environ['WAYLAND_DISPLAY']
namespaces = [os.readlink('/proc/self/ns/'+key) for key in ('pid','mnt','user','ipc','net','uts')]
workspace = Workspace(REGISTRY["terminal"],[])
try:
    root=Path(workspace.folder.name)
    marker=root/"private"
    marker.touch()
    for _ in range(100):
        sock=next((s for s in root.glob("wayland-*") if s.is_socket()),None)
        if sock: break
        time.sleep(.05)
    assert sock and sock!=seat
    command=guest_command(str(sock),["/usr/bin/python3","-I","-c",probe,str(seat),str(marker),*namespaces],interactive=True)
    subprocess.run(command,env={"PATH":"/usr/bin","PACIFIC_TEST_SECRET":"must disappear"},check=True,timeout=15)
finally:
    workspace.close()
assert not root.exists()
print('Guest restrictions passed. Workspace removed.',file=sys.stderr)
