"""Boot an entirely local, single-NIC (dummy) lab with a disposable recovery disk."""
import os, platform, re, shutil, subprocess as sp, sys, tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
BIN = Path(sys.argv[1]).resolve()
MODULES = Path('/usr/lib/modules') / platform.release()
ARCHIVE = Path(os.environ['NAUTICA_LEGACY']).resolve() if 'NAUTICA_LEGACY' in os.environ else None
ENV = dict(PATH='/usr/bin', LC_ALL='C')

def run(*args, **kwargs):
    return sp.run(args, check=True, env=ENV, **kwargs)

def image(root, initrd):
    def write(path, data):
        p = root / path
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(data)

    for name in 'dev proc sys etc/systemd etc/NetworkManager/system-connections var/lib/NetworkManager run tmp guard usr/bin usr/lib/systemd opt'.split():
        (root / name).mkdir(parents=True, exist_ok=True)
    for name, target in [('bin','usr/bin'),('lib','usr/lib'),('lib64','usr/lib'),('usr/lib64','lib'),('usr/bin/sh','bash')]:
        (root / name).symlink_to(target)
    for file in [HERE/'init', HERE.parents[1]/'recovery/watch', HERE.parents[1]/'recovery/legacy']:
        shutil.copyfile(file, root / file.name)
        (root / file.name).chmod(0o755)
    # Only clean program files and synthetic guest settings go into the image.
    files = ['usr/bin/'+app for app in ('bash udevadm mount umount nsenter setpriv ip insmod getent '
            'dbus-daemon dbus-uuidgen NetworkManager nmcli resolvectl timeout').split()]
    files += ['usr/lib/systemd/systemd-resolved','usr/lib/libnss_dns.so.2','usr/lib/systemd/systemd-udevd']
    programs = {p:Path('/')/p for p in files}
    programs['usr/bin/busybox']=Path('/usr/lib/initcpio/busybox')
    for app in ('nmcli','nautica-networkd','resolvectl','nm-online'):
        programs['opt/'+app]=BIN/app
    libraries = set()
    for dest, src in programs.items():
        ldd = sp.run(['ldd',src],env=ENV,stdout=sp.PIPE,stderr=sp.STDOUT,text=True)
        if 'not found' in ldd.stdout or (ldd.returncode and 'not a dynamic executable' not in ldd.stdout):
            raise RuntimeError(ldd.stdout)
        libraries.update(re.findall(r'(/usr/lib(?:64)?/[^ ]+) \(',ldd.stdout))
        if ARCHIVE and dest in {'usr/bin/nmcli','usr/bin/NetworkManager','usr/bin/resolvectl',
                              'usr/bin/dbus-daemon','usr/lib/systemd/systemd-resolved'}:
            original=ARCHIVE/dest
            if original.read_bytes()!=src.read_bytes():
                raise RuntimeError(f'Legacy version mismatch for {dest}')
            src=original
        shutil.copyfile(src,root/dest)
        (root/dest).chmod(0o755)
    for path in libraries:
        dest=root/path.lstrip('/')
        dest.parent.mkdir(parents=True,exist_ok=True)
        shutil.copy(path,dest)
    run('zstd','-dq',MODULES/'kernel/drivers/net/dummy.ko.zst','-o',root/'dummy.ko')
    write('etc/passwd','root:x:0:0::/:/bin/sh\nsystemd-resolve:x:192:192::/:/bin/sh\nlab:x:1000:1000::/:/bin/sh\n')
    write('etc/group','root:x:0:\nsystemd-resolve:x:192:\nlab:x:1000:\n')
    write("etc/udev/rules.d/80-lab.rules",'SUBSYSTEM=="net", ENV{ID_NET_MANAGED_BY}="org.freedesktop.NetworkManager"\n')
    write('etc/nsswitch.conf','passwd: files\ngroup: files\nhosts: dns\n')
    write('etc/resolv.conf','nameserver 127.0.0.53\noptions timeout:1 attempts:1\n')
    write('etc/hosts','127.0.0.1 localhost\n192.0.2.31 link.nautica.test\n')
    write('etc/NetworkManager/system-connections/Lagoon.nmconnection','''[connection]
id=Lagoon
type=dummy
interface-name=lab0
autoconnect=false

[dummy]

[ipv4]
method=manual
address1=192.0.2.31/24,192.0.2.1

[ipv6]
method=disabled
''')
    (root/'etc/NetworkManager/system-connections/Lagoon.nmconnection').chmod(0o600)
    write('etc/systemd/resolved.conf','[Resolve]\nFallbackDNS=\nLLMNR=no\nMulticastDNS=no\nDNSSEC=no\n')
    write('etc/NetworkManager/NetworkManager.conf','[main]\ndns=none\nrc-manager=unmanaged\nauth-polkit=false\n[connectivity]\nenabled=false\n')
    write('etc/guest-bus.conf','''<busconfig><type>system</type>
<listen>unix:path=/run/dbus/system_bus_socket</listen><auth>EXTERNAL</auth>
<policy context="default"><allow user="root"/><allow user="systemd-resolve"/><allow own="*"/><allow send_destination="*"/>
<allow receive_sender="*"/></policy></busconfig>''')
    with initrd.open('wb') as f:
        run('cpio','--quiet','-o','-H','newc','--owner=0:0',cwd=root,stdout=f,
            input=''.join(str(p.relative_to(root))+'\n' for p in sorted(root.rglob('*'))).encode())

def boot(work, mode, expected):
    command = ['qemu-system-x86_64']
    env = ENV.copy()
    if 'QEMU_RUNTIME' in os.environ:
        r=Path(os.environ['QEMU_RUNTIME']).resolve()
        env['QEMU_MODULE_DIR']=str(r/'modules')
        command=[r/'bin/ld-linux-x86-64.so.2','--inhibit-cache','--library-path',r/'lib',
                 r/'bin/qemu-system-x86_64','-L',r/'firmware']
    command += ['-nodefaults','-no-user-config','-no-reboot','-nic','none','-display','none',
                '-serial','stdio','-monitor','none','-m','512','-accel','kvm','-cpu','host',
                '-kernel',MODULES/'vmlinuz','-initrd','root.cpio','-append',
                f'console=ttyS0 quiet panic=-1 nautica_case={mode}',
                '-drive','file=state.img,format=raw,if=virtio']
    try:
        result=sp.run(command,env=env,cwd=work,timeout=28,stdin=sp.DEVNULL,
                      stdout=sp.PIPE,stderr=sp.STDOUT)
        log=result.stdout.decode(errors='replace')
    except sp.TimeoutExpired as e:
        print((e.stdout or b'').decode(errors='replace')[-3000:])
        raise
    if result.returncode or any(s not in log for s in expected) or 'FAIL:' in log or 'PASS: FINISHED' not in log or (mode in ('startup','reboot') and 'PREVIEW READY' in log):
        raise RuntimeError(log[-4000:])
    print(mode, ' '.join(line for line in log.splitlines() if line.startswith('PASS:')),flush=True)

if os.geteuid()==0:
    sys.exit('Run as an unprivileged account.')
with tempfile.TemporaryDirectory() as folder:
    work=Path(folder)
    image(work/'root',work/'root.cpio')
    seed=work/'seed'
    seed.mkdir()
    (seed/'trial').touch()
    for case in ['crash','freeze','startup','missing']:
        disk=work/'state.img'
        with disk.open('wb') as f:
            f.truncate(24*1024*1024)
        run('mke2fs','-q','-F','-t','ext4','-d',seed,disk)
        events={'crash':['PREVIEW READY','PASS: owner exited'],
                'freeze':['PREVIEW READY','PASS: 3 failed health checks'],
                'missing':['PREVIEW READY','PASS: 3 failed health checks','PASS: adapter missing'],
                'startup':['PASS: startup failed']}
        boot(work,case,events[case]+['PASS: LEGACY'])
        if case=='crash':
            boot(work,'reboot',['REBOOT','PASS: LEGACY'])
