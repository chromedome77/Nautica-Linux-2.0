"""Boot an entirely local, virtual networking lab with a disposable recovery disk."""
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
    for file in [HERE/'init', HERE/'prelogin', HERE/'handoff', HERE/'lease', HERE/'wifi', HERE/'vpn', HERE.parents[1]/'recovery/watch', HERE.parents[1]/'recovery/legacy']:
        shutil.copyfile(file, root / file.name)
        (root / file.name).chmod(0o755)
    # Only clean program files and synthetic guest settings go into the image.
    files = ['usr/bin/'+app for app in ('bash udevadm mount umount nsenter setpriv ip insmod getent '
            'dbus-daemon dbus-uuidgen NetworkManager nmcli resolvectl timeout').split()]
    files += ['usr/lib/systemd/systemd-resolved','usr/lib/libnss_dns.so.2','usr/lib/systemd/systemd-udevd']
    if 'prelogin' in cases:
        import runpy
        runpy.run_path(str(HERE/'prelogin.py'))['stage'](root, files, write)
        for driver in ['net/netfilter/nf_tables','net/netfilter/nft_reject','net/ipv6/netfilter/nf_reject_ipv6',
                       'net/ipv4/netfilter/nf_reject_ipv4','net/netfilter/nft_reject_inet']:
            run('zstd','-dq',MODULES/f'kernel/{driver}.ko.zst','-o',root/(Path(driver).name+'.ko'))
    if {'handoff','prelogin'} & set(cases):
        files += ['usr/lib/systemd/systemd','usr/lib/systemd/systemd-executor']
        write('etc/os-release','ID=nautica-guest\n')
        for stage in ['trial', 'legacy']:
            failure = 'OnFailure=nautica-legacy.service' if stage == 'trial' else 'After=nautica-trial.service'
            write(f'etc/systemd/system/nautica-{stage}.service', f"""[Unit]
DefaultDependencies=no
{failure}

[Service]
Type=oneshot
ExecStart=/handoff {stage}
StandardOutput=tty
StandardError=tty
TTYPath=/dev/ttyS0
TimeoutStartSec=18s
""")
    if 'wifi' in cases:
        files += ['usr/bin/wpa_supplicant','usr/bin/wpa_cli']
        for driver in ['lib/crypto/libarc4','net/rfkill/rfkill','net/wireless/cfg80211','net/mac80211/mac80211',
                       'crypto/ccm','crypto/cmac','drivers/net/wireless/virtual/mac80211_hwsim']:
            run('zstd','-dq',MODULES/f'kernel/{driver}.ko.zst','-o',root/(Path(driver).name+'.ko'))
    programs = {p:Path('/')/p for p in files}
    programs['usr/bin/busybox']=Path('/usr/lib/initcpio/busybox')
    for app in ('nmcli','nautica-networkd','resolvectl','nm-online'):
        programs['opt/'+app]=BIN/app
    if 'handoff' in cases:
        programs['opt/dns_time']=root.parent/'dns_time'
        run('cc','-O2','-Wall','-Wextra','-Werror',HERE/'dns_time.c','-o',programs['opt/dns_time'],'-lresolv')
    if 'vpn' in cases or 'prelogin' in cases:
        programs['usr/bin/openssl']=Path('/usr/bin/openssl')
    if 'vpn' in cases:
        for driver in ['net/ipv4/udp_tunnel','net/ipv6/ip6_udp_tunnel','lib/crypto/libcurve25519','drivers/net/wireguard/wireguard']:
            run('zstd','-dq',MODULES/f'kernel/{driver}.ko.zst','-o',root/(Path(driver).name+'.ko'))
    if 'vpn' in cases or 'prelogin' in cases:
        flags=run('pkg-config','--cflags','--libs','libnl-genl-3.0','openssl',stdout=sp.PIPE,text=True).stdout.split()
        for name in (['tunnel'] if 'vpn' in cases else [])+['dot','responder']:
            source=HERE if name=='responder' else HERE.parents[1]/'src/guest'
            program=root.parent/name
            run('cc','-O2','-Wall','-Wextra','-Werror',source/(name+'.c'),'-o',program,*flags)
            programs['opt/'+name]=program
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
        (root/dest).parent.mkdir(exist_ok=True,parents=True)
        shutil.copyfile(src,root/dest)
        (root/dest).chmod(0o755)
    for path in libraries:
        dest=root/path.lstrip('/')
        dest.parent.mkdir(parents=True,exist_ok=True)
        shutil.copy(path,dest)
    run('zstd','-dq',MODULES/'kernel/drivers/net/dummy.ko.zst','-o',root/'dummy.ko')
    if {'dhcp','handoff','prelogin'} & set(cases):
        for driver in ['net/core/failover','drivers/net/net_failover','drivers/net/virtio_net']:
            run('zstd','-dq',MODULES/f'kernel/{driver}.ko.zst','-o',root/(Path(driver).name+'.ko'))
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
    early = mode.startswith('boot-')
    if mode in ('dhcp','handoff') or (early and mode!='boot-offline'):
        # Keep the emulator itself offline. Slirp still serves its virtual gateway and DHCP.
        command=['unshare','-Urn','--',*command]
        command+=['-netdev','user,id=lease,ipv6=off,net=192.0.2.0/24,host=192.0.2.1,dhcpstart=192.0.2.31,dns=192.0.2.2',
                  '-device','virtio-net-pci,netdev=lease,romfile=']
    else:
        command+=['-nic','none']
    command += ['-nodefaults','-no-user-config','-no-reboot','-display','none',
                '-serial','stdio','-monitor','none','-m','1800' if 'prelogin' in cases else '512','-accel','kvm','-cpu','host',
                '-kernel',MODULES/'vmlinuz','-initrd','root.cpio','-append',
                'console=ttyS0 quiet panic=-1 nautica_case='+('prelogin scenario='+mode if early else mode),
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
    if mode in ('boot-live','boot-offline'):
        if log.index('network daemon responsive') >= log.index('greeter starting'):
            raise RuntimeError('Network service started too late')
    print(mode, ' '.join('PASS:'+line.partition('PASS:')[2] for line in log.splitlines() if 'PASS:' in line),flush=True)

cases=['crash','handoff','freeze','startup','missing','dhcp','wifi','vpn']
if sys.argv[2:]:
    if not set(sys.argv[2:]).issubset(cases+['prelogin']):sys.exit('Unknown guest test')
    cases=sys.argv[2:]
if os.geteuid()==0:
    sys.exit('Run as an unprivileged account.')
with tempfile.TemporaryDirectory() as folder:
    work=Path(folder)
    image(work/'root',work/'root.cpio')
    seed=work/'seed'
    seed.mkdir()
    (seed/'trial').touch()
    for case in cases:
        disk=work/'state.img'
        with disk.open('wb') as f:
            f.truncate(24*1024*1024)
        if case=='prelogin':
            for mode in ['boot-live','boot-offline','boot-fail','boot-stall']:
                run('mke2fs','-q','-F','-t','ext4','-d',seed,disk)
                events=['PASS: Pacific Login rendered','PASS: greeter starting']
                if mode in ('boot-live','boot-offline'):
                    events.append('PASS: network daemon responsive')
                if mode=='boot-offline':
                    events.append('PASS: login available without Ethernet')
                else:
                    if mode=='boot-live':
                        events+=['PASS: strict guest DNS','PASS: TLS outage blocked','PASS: preview HTTPS verified']
                    events+=['PASS: encrypted legacy DNS','PASS: legacy HTTPS verified','PASS: LEGACY','PASS: original services recovered',
                             {'boot-fail':'PASS: startup failed','boot-live':'PASS: owner exited',
                              'boot-stall':'PASS: stall before readiness'}[mode]]
                boot(work,mode,events)
            continue
        run('mke2fs','-q','-F','-t','ext4','-d',seed,disk)
        if case=='vpn':
            boot(work,case,['PASS: WireGuard','DNS over TLS rejected a hostname mismatch'])
            continue
        if case=='wifi':
            boot(work,case,['PASS: Wi-Fi'])
            continue
        if case=='dhcp':
            boot(work,case,['PASS: DHCP'])
            continue
        events={'handoff':['PASS: DHCP trial', 'PASS: owner exited', 'PASS: systemd handoff','PASS: Nautica local UDP','PASS: systemd-resolved local UDP'],
                'crash':['PREVIEW READY','PASS: owner exited'],
                'freeze':['PREVIEW READY','PASS: 3 failed health checks'],
                'missing':['PREVIEW READY','PASS: 3 failed health checks','PASS: adapter missing'],
                'startup':['PASS: startup failed']}
        boot(work,case,events[case]+['PASS: LEGACY'])
        if case=='crash':
            boot(work,'reboot',['REBOOT','PASS: LEGACY','PASS: saved preview profile'])
