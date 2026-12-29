"""Executed only by the outer KVM fixture on a fresh RAM filesystem."""
from pathlib import Path
import json
import os
import resource
import shutil
import subprocess as sp
import time

MiB=1<<20
limit=resource.RLIMIT_MEMLOCK
initial=(8*MiB,8*MiB)
home=Path('/tmp/seat')
sock=home/'libvirt/virtqemud-sock'
env=dict(HOME=str(home),XDG_RUNTIME_DIR=str(home),PATH='/usr/bin:/bin',LIBVIRT_AUTOSTART='0',LC_ALL='C')


def user():
    resource.setrlimit(limit,initial)
    os.setgroups([])
    os.setgid(1000)
    os.setuid(1000)


def vir(*args,fail=False):
    result=sp.run(['virsh','-c',f'qemu+unix:///session?socket={sock}',*args],preexec_fn=user,env=env,
                  capture_output=True,timeout=25,text=True)
    assert bool(result.returncode)==fail,(args,result.stdout,result.stderr)
    return result.stderr if fail else result.stdout


def wait(check,interval=.1):
    deadline=time.monotonic()+30
    while time.monotonic()<deadline:
        if check():return
        time.sleep(interval)
    raise TimeoutError('Guest state did not settle')


def released():
    if not vir('list','--name').strip():return True
    # List can lag QEMU. Ask the monitor directly, but still require libvirt to release the domain.
    try:
        reply=vir('qemu-monitor-command','trial','{"execute":"query-status"}')
    except AssertionError:
        if not vir('list','--name').strip():return True
        raise
    print('Waiting for release. QEMU reports',json.loads(reply)['return']['status'])
    return False


def exercise(daemon,act,devices,check_access):
    pair=''.join(f"<hostdev mode='subsystem' type='pci' managed='no'><source><address domain='0x0000' bus='0x00' slot='0x0{i}' function='0x0'/></source></hostdev>" for i in (5,6))
    xml=home/'domain.xml'
    serial=home/'serial'
    store=home/'vars.fd'
    def launch(hard,mode):
        serial.unlink(missing_ok=True)
        shutil.copyfile('/template.fd',store)
        os.chown(store,1000,1000)
        xml.write_text(f"""<domain type='kvm'><name>trial</name><memory unit='MiB'>4096</memory><vcpu>1</vcpu>
<os><type arch='x86_64' machine='q35'>hvm</type><loader readonly='yes' type='pflash'>/code.fd</loader>
<nvram>{store}</nvram><kernel>/linux</kernel><initrd>/inner.cpio</initrd>
<cmdline>console=ttyS0,115200 quiet panic=1</cmdline></os><features><acpi/><apic/><smm state='on'/></features>
<cpu mode='host-passthrough'/><devices><emulator>/qemu-system-x86_64</emulator>
<serial type='file'><source path='{serial}'/></serial><video><model type='vga'/></video>
{pair if mode!='control' else ''}</devices></domain>""")
        xml.chmod(0o644)
        assert daemon.poll() is None and resource.prlimit(daemon.pid,limit)==initial
        resource.prlimit(daemon.pid,limit,(initial[0],hard*MiB))
        try:
            result=vir('create',str(xml),'--paused',fail=mode=='reject')
        finally:
            resource.prlimit(daemon.pid,limit,initial)
        print('libvirt',mode,'hard limit',hard,'MiB',flush=True)
        if mode=='reject':
            assert 'cannot limit locked memory' in result and '5368709120' in result,result
            assert not vir('list','--name').strip()
            check_access()
            return
        assert 'paused' in vir('domstate','trial')
        if mode!='control':
            try:act('detach')
            except RuntimeError as err:
                assert 'Cannot reserve group' in str(err),err
                assert all((d/'driver').resolve().name=='vfio-pci' for d in devices)
                print('Paused VM kept both groups')
            else:raise AssertionError('Allowed a busy detach')
        if mode=='interrupt':
            vir('destroy','trial')
        else:
            vir('resume','trial')
            wait(lambda:serial.exists() and 'Power down' in serial.read_text(errors='replace'))
            text=serial.read_text(errors='replace')
            assert 'L2-BOOT-OK pair='+('0' if mode=='control' else '2') in text,text[-400:]
            if mode!='control':
                assert any(int(v,16)-int(u,16)+1==8<<30 and int(u,16)>0 for line in text.splitlines()
                    if line.startswith('0x') for u,v,_ in [line.split()]),text[-400:]
                print('Inner Linux reported both devices and an 8 GiB BAR')
        # The final kernel message precedes libvirt's release of both devices.
        time.sleep(.25)
        wait(released,.5)
        check_access()
        assert resource.prlimit(daemon.pid,limit)==initial
        print('Domain released')

    launch(8,'control')
    launch(8,'reject')
    launch(5119,'reject')
    launch(5120,'interrupt')
    launch(5120,'boot')
    launch(5120,'boot')
    launch(8,'reject')


def test(act,devices,check_access):
    if os.getppid()!=1 or 'arc_fixture=1' not in Path('/proc/cmdline').read_text().split() or \
       [p.name for p in devices]!=['0000:00:05.0','0000:00:06.0'] or \
       any((p/'device').read_text().strip()!='0x0005' or (p/'vendor').read_text().strip()!='0x1b36' for p in devices):
        raise RuntimeError('Expected the disposable VT-d fixture')
    sp.run(['/usr/bin/modprobe','kvm_intel'],check=True)
    os.chown('/dev/kvm',1000,1000)
    conf=home/'.config/libvirt'
    conf.mkdir(parents=True)
    (conf/'qemu.conf').write_text('stdio_handler="file"\nmax_core=0\n')
    for p in [home,*home.rglob('*')]:os.chown(p,1000,1000)
    with sp.Popen(['virtqemud','-t','60'],preexec_fn=user,env=env,stdin=sp.DEVNULL,stderr=sp.DEVNULL) as daemon:
        try:
            wait(sock.is_socket)
            assert not vir('list','--name').strip()
            exercise(daemon,act,devices,check_access)
        finally:
            daemon.terminate()
            try:daemon.wait(8)
            except sp.TimeoutExpired:
                daemon.kill()
                raise
    print('NESTED-VFIO-PASS')
