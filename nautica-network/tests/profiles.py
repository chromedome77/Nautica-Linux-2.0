"""Exercise saved profiles across fresh namespaces, using only disposable storage."""
import os, stat, subprocess as sp, sys, tempfile, time
from contextlib import contextmanager
from pathlib import Path

binary = Path(sys.argv[1]).resolve()

def launch(directory, sock, mode='--lab'):
    return [binary/'nautica-networkd', mode, sock, '--profiles', directory]

def rejected(directory, mode='--lab'):
    result = sp.run(launch(directory,directory.parent/'rejected',mode), capture_output=True, timeout=3)
    assert result.returncode and result.stderr and not (directory.parent/'rejected').exists()

@contextmanager
def lab(directory):
    with tempfile.TemporaryDirectory() as runtime:
        sock=Path(runtime)/'control'
        proc=sp.Popen(launch(directory,sock))
        try:
            for _ in range(100):
                if sock.exists():break
                assert proc.poll() is None
                time.sleep(.02)
            def run(*args,fail=False):
                r=sp.run([binary/'nmcli','--socket',sock,*args],text=True,capture_output=True,timeout=4)
                assert bool(r.returncode)==fail,(args,r.stderr)
                return r.stderr if fail else r.stdout
            yield run
        finally:
            proc.kill()
            proc.wait(timeout=3)

with tempfile.TemporaryDirectory() as root:
    directory=Path(root)/'saved'
    directory.mkdir(0o700)
    data=directory/'profiles'
    rejected(directory,'--observe')
    with lab(directory) as run:
        rejected(directory)
        options='type ethernet ifname lab0 ipv4.method manual ipv4.addresses 192.0.2.7/24 ipv4.gateway 192.0.2.1 ipv6.addresses 2001:db8::7/64 ipv4.dns 127.0.0.1'.split()
        for name in ('Lagoon','Spare'):
            run('con','add','con-name',name,*options)
        assert stat.S_IMODE(data.stat().st_mode)==0o600
        settings=run('con','show','Lagoon')
        assert 'persistent' in settings and '2001:db8::7/64' in settings
        run('con','up','Lagoon')
        run('con','add','con-name','Automatic','type','ethernet','ifname','lab0','ipv4.method','auto')
        assert 'Previous configuration restored' in run('con','up','Automatic',fail=True)
        assert 'Lagoon ready' in run('ready')
        run('con','delete','Automatic')
        token=run('native').split('\t')[1]
        before=data.read_bytes()
        run('con','delete','Lagoon',fail=True)
        assert data.read_bytes()==before
    (directory/'.profiles-abandoned').write_bytes(b'truncated')
    with lab(directory) as run:
        assert run('con','show','Lagoon')==settings
        assert 'Lagoon:ethernet:\n' in run('-t','con','show')
        run('ready',fail=True)
        run('native',token,'up','Lagoon',fail=True)
        run('native',run('native').split('\t')[1],'up','Lagoon')
        assert '192.0.2.1' in run('dev','show','lab0')
        assert '2001:db8::7' in run('dns','query','link.nautica.test','AAAA')
        assert '127.0.0.1' in run('dns','status')
        run('con','delete','Spare')
        pristine=data.read_bytes()
        data.write_bytes(before)
        run('con','add','con-name','Ignored',*options,fail=True)
        assert data.read_bytes()==before and 'Ignored' not in run('con','show')
    for bad in (b'',pristine[:-1],pristine.replace(b'lab0',b'eth0'),b'x'*65537):
        data.write_bytes(bad)
        rejected(directory)
        assert data.read_bytes()==bad
    data.write_bytes(pristine)
    data.chmod(0o644)
    rejected(directory)
    data.chmod(0o600)
    directory.chmod(0o755)
    rejected(directory)
    directory.chmod(0o700)
    other=directory/'other'
    data.rename(other)
    data.symlink_to(other)
    rejected(directory)
    data.unlink()
    other.rename(data)
    with lab(directory) as run:
        assert 'Spare' not in run('con','show')
        run('con','delete','Lagoon')
    with lab(directory) as run:
        assert not run('-t','con','show')
print('Private profiles survived process death. Reconnect, deletion, conflicts, corruption, permissions and stale requests passed.')
