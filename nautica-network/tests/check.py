"""Run against a build directory. Host networking is only observed."""
import os, socket, subprocess as sp, sys, tempfile, time
from contextlib import contextmanager
from pathlib import Path

BIN=Path(sys.argv[1]).resolve()
@contextmanager
def service(mode):
    with tempfile.TemporaryDirectory() as folder:
        sock=Path(folder)/"service"
        args=[BIN/'nautica-networkd',mode,sock]
        proc=sp.Popen(args)
        try:
            for _ in range(100):
                if sock.exists():break
                assert proc.poll() is None
                time.sleep(.03)
            assert sock.exists()
            def run(*opts,fail=False):
                p=sp.run([BIN/'nmcli','--socket',sock,*opts],capture_output=True,text=True,timeout=6)
                assert bool(p.returncode)==fail, (opts,p.stderr)
                return p.stderr if fail else p.stdout
            conflict=sp.run(args,timeout=4,capture_output=True)
            assert conflict.returncode and b'Cannot claim' in conflict.stderr
            for payload in (b"x"*4097,b"native\nconnection",b"\xff",b"native\t0\tdown\tlab0"):
                with socket.socket(socket.AF_UNIX,socket.SOCK_STREAM) as s:
                    s.settimeout(3)
                    s.connect(str(sock));s.sendall(payload);s.shutdown(socket.SHUT_WR)
                    try:assert not s.recv(64).startswith(b"OK")
                    except ConnectionResetError:pass
            assert proc.poll() is None
            yield run,sock
        finally:
            proc.terminate();proc.wait(timeout=4)

def nim(*args):
    return sp.check_output(['/usr/bin/nmcli',*args],text=True,env={**os.environ,'LC_ALL':'C'},timeout=6)
def status():
    return nim('-t','-f','DEVICE,TYPE,STATE','device','status')
def add(run,name='Lagoon',address='192.0.2.31/24',gateway='192.0.2.1',fail=False):
    run('connection','add','con-name',name,'type','ethernet','ifname','lab0','ipv4.method','manual','ipv4.addresses',address,'ipv4.gateway',gateway,fail=fail)

def check():
    original=status()
    routes=Path('/proc/net/route').read_bytes()
    with service('--observe') as (observer,obs):
        online=observer('-t','-f','DEVICE,TYPE,STATE','device','status').splitlines()
        for line in original.splitlines():
            if ':wifi:' in line or ':ethernet:' in line:assert line in online, "Physical device status differs"
        for name in nim('-t','-f','DEVICE,STATE','device','status').splitlines():
            if not name.endswith(':connected'):continue
            dev=name.rsplit(':',1)[0]
            observed=observer('device','show',dev)
            for value in nim('-g','IP4.ADDRESS,IP4.GATEWAY','device','show',dev).splitlines():
                assert value in observed,"Address or gateway differs"
        assert 'read only' in observer('general','status')
        assert 'No probes' in observer('diagnose')
        assert observer('native').splitlines()[0].split('\t')[3]=='0'
        for cmd in ['connection up Lagoon','connection delete Lagoon','networking off','radio wifi off','ready','dns query link.nautica.test','dns flush-caches','device disconnect lab0','-t -f BAD dev status']:
            observer(*cmd.split(),fail=True)
        with service('--lab') as (run,lab):
            assert set(run('-t','-f','DEVICE','dev').splitlines())=={'lo','lab0'}
            def online(ok):
                p=sp.run([BIN/'nm-online','--socket',lab,'-q','-x','-t','1'],timeout=2,capture_output=True)
                assert p.returncode==(0 if ok else 1) and not p.stdout and not p.stderr
            online(False)
            assert 'private WireGuard guest' in run('vpn','up',fail=True)
            assert 'simulated radio guest' in run('device','wifi','list',fail=True)
            assert 'simulated radio guest' in run('device','wifi','security','Lagoon',fail=True)
            add(run);add(run,fail=True)
            run('con','up','Lagoon')
            online(True)
            assert '192.0.2.1' in sp.check_output([BIN/'resolvectl','--socket',lab,'query','gateway.nautica.test'],timeout=2,text=True)
            check=run('device','show','lab0')
            assert '192.0.2.31/24' in check and '192.0.2.1' in check
            run('con','delete','Lagoon',fail=True)
            add(run,'Invalid',gateway='203.0.113.1',fail=True)
            run('con','up','Missing',fail=True)
            assert run('device','show','lab0')==check
            assert 'lab0' not in observer('-t','-f','DEVICE','dev').splitlines()
            snapshot=run('native')
            assert 'value\tstate\tConnected\n' in snapshot
            token=snapshot.split('\t')[1]
            assert 'value\tstate\tDisconnected' in run('native',token,'down','Lagoon')
            online(False)
            run('native',token,'up','Lagoon',fail=True)
            assert 'No active default route' in run('diagnose')
            run('con','delete','Lagoon')
            assert not run('-t','con','show')
            add(run);run('con','up','Lagoon') # Simulate exit with an active route.
        assert original==status() and routes==Path('/proc/net/route').read_bytes()
    print('Host physical state and addresses match nmcli. Duplicate, malformed, invalid, stale and live-change requests rejected. Lab routes stayed isolated through exit.')

if __name__=='__main__':check()
