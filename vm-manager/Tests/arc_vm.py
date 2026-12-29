"""Run the Arc transition code with real Linux VFIO and two QEMU PCI test devices."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess as sp
import sys
import tempfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("native", type=Path)
parser.add_argument("hardware", type=Path, help="private kernel build with signed drivers/")
parser.add_argument("runtime", type=Path)
parser.add_argument('--nested',nargs=2,type=Path,metavar=('HELPERS','UEFI'),
                    help="Also boot a 4 GiB VM under the bundled libvirt in the fixture. Needs nested Intel KVM.")
args = parser.parse_args()
if os.geteuid() == 0:
    sys.exit("Run as an ordinary KVM user.")
here = Path(__file__).resolve().parent
rt = args.runtime.resolve()
hw = args.hardware.resolve()
sys.path.insert(0, str(args.native.resolve() / "boot"))
from build import copy, closure
from hardware.image import drivers, MAIN

def pack(root,image):
    with image.open('xb') as output:
        sp.run(['cpio','--quiet','--owner=0:0','-o','-H','newc','-0'],cwd=root,check=True,stdout=output,
               input=b''.join(os.fsencode(p.relative_to(root))+b'\0' for p in sorted(root.rglob('*'))))

with tempfile.TemporaryDirectory() as work:
    root = Path(work) / 'ram'
    for directory in ('sys', 'dev', 'proc', 'run', 'tmp', 'usr/bin', 'usr/lib', 'etc'):
        (root/directory).mkdir(parents=True)
    for entry in ('lib', 'lib64', 'bin'):
        (root/entry).symlink_to('usr/bin' if entry=='bin' else 'usr/lib')
    for program in ('python3','kmod','mount','getfacl','setfacl','udevadm'):
        copy(Path('/usr/bin')/program,root/'usr/bin'/program)
    copy(Path('/usr/lib/initcpio/busybox'),root/'usr/bin/busybox')
    (root/'usr/bin/modprobe').symlink_to('kmod')
    std = Path('usr/lib')/f'python{sys.version_info.major}.{sys.version_info.minor}'
    shutil.copytree('/'/std, root/std, ignore=shutil.ignore_patterns('site-packages','__pycache__','test','tests',
                                                                  'idlelib','ensurepip','*tkinter*','*dbm*'))
    closure(root,[*(root/'usr/bin').glob('*'),*(root/std/'lib-dynload').glob('*.so')])
    (root/'etc/passwd').write_text('root:x:0:0::/:/bin/sh\ntrial:x:1000:1000::/:/bin/sh\n')
    (root/'etc/group').write_text('root:x:0:\ntrial:x:1000:\n')
    drivers(root,hw/'drivers',MAIN,['vfio_pci','vfio_iommu_type1','iommufd']+(['kvm_intel'] if args.nested else []))
    copy(here.parent/'nautica-arc',root/'nautica-arc')
    copy(here/'arc_guest.py',root/'tester')
    (root/'init').write_text("""#!/bin/busybox sh
/usr/bin/mount -t devtmpfs devtmpfs /dev
/usr/bin/mount -t proc proc /proc
/usr/bin/mount -t sysfs sysfs /sys
/usr/bin/mount -t tmpfs tmpfs /run
/usr/bin/python3 -IBu /tester
/bin/busybox poweroff -f
""")
    (root/'init').chmod(0o755)
    if args.nested:
        sys.path.insert(0,str(here))
        from arc_nested import stage
        stage(root,hw,*(p.resolve() for p in args.nested),pack)
    image = Path(work)/'fixture.cpio'
    pack(root,image)
    result = sp.run([rt/'bin/ld-linux-x86-64.so.2','--inhibit-cache','--library-path',rt/'lib',
        rt/'bin/qemu-system-x86_64','-no-user-config','-L',rt/'firmware','-machine','q35,kernel-irqchip=split',
        '-device','intel-iommu,intremap=on','-accel','kvm','-cpu','host','-smp','2','-m','6656' if args.nested else '1536',
        '-display','none','-nic','none','-serial','stdio','-no-reboot','-monitor','none','-vga','none',
        '-device','pci-testdev,addr=05.0'+(',membar=8G,membar-backed=off' if args.nested else ''),'-device','pci-testdev,addr=06.0','-kernel',hw/'arch/x86/boot/bzImage',
        '-initrd',image,'-append','arc_fixture=1 console=ttyS0,115200 quiet panic=1 intel_iommu=on'],
        timeout=140 if args.nested else 45,check=True,env={**os.environ,'QEMU_MODULE_DIR':str(rt/'modules')},stdout=sp.PIPE,text=True)
    print(result.stdout)
    if 'ARC-FIXTURE-PASS' not in result.stdout.splitlines() or (args.nested and 'NESTED-VFIO-PASS' not in result.stdout.splitlines()):
        sys.exit("Guest VFIO test failed")
