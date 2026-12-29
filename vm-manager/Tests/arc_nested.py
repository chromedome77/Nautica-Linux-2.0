"""Stage a second, diskless Nautica boot using only the installed VM Manager runtime."""
from pathlib import Path
import os
import shutil
import tempfile
import build
from build import copy,closure


def stage(root, hw, kit, uefi, pack):
    with tempfile.TemporaryDirectory() as scratch:
        inner=Path(scratch)
        for d in ('dev','sys','proc','bin','usr/lib'):
            (inner/d).mkdir(parents=True,exist_ok=True)
        for d in ('lib','lib64'):
            (inner/d).symlink_to('usr/lib')
        copy(Path('/usr/lib/initcpio/busybox'),inner/'bin/busybox')
        copy(Path('/usr/bin/mount'),inner/'bin/mount')
        closure(inner,[inner/'bin/mount',inner/'bin/busybox'])
        (inner/'init').write_text("""#!/bin/busybox sh
/bin/mount -t devtmpfs devtmpfs /dev
/bin/mount -t proc proc /proc
/bin/mount -t sysfs sysfs /sys
n=0
for dev in /sys/bus/pci/devices/*; do
    read v < "$dev/vendor"
    read d < "$dev/device"
    if [ "$v:$d" = "0x1b36:0x0005" ]; then
        n=$((n+1))
        /bin/busybox head -n 3 "$dev/resource"
    fi
done
echo "L2-BOOT-OK pair=$n"
/bin/busybox poweroff -f
""")
        (inner/'init').chmod(0o755)
        pack(inner,root/'inner.cpio')
    copy(hw/'arch/x86/boot/bzImage',root/'linux')
    copy(uefi/'OVMF_CODE.4m.fd',root/'code.fd')
    copy(uefi/'OVMF_VARS.4m.fd',root/'template.fd')
    copy(Path(__file__).with_name('arc_libvirt.py'),root/'nested')
    copy(kit/'qemu-system-x86_64',root/'qemu-system-x86_64')
    for part in ('bin','lib','modules','firmware'):
        shutil.copytree(kit/'runtime'/part,root/'runtime'/part,symlinks=True)
    shutil.copytree(kit/'usr',root/'usr',dirs_exist_ok=True)
    (root/'usr/bin/sh').symlink_to('busybox')
    copy(Path('/usr/bin/dirname'),root/'usr/bin/dirname')
    build.ENV['LD_LIBRARY_PATH']=str(kit/'usr/lib')
    closure(root,[*(kit/'usr/bin').glob('*'),*(kit/'usr/lib/libvirt/connection-driver').glob('*qemu*.so'),
                  *(kit/'usr/lib').glob('*.so*')],kit)
    (root/'etc/hosts').write_text('127.0.0.1 localhost\n')
    (root/'var/tmp').mkdir(parents=True)
    for p in root.rglob('*'):
        if not p.is_symlink():
            p.chmod(0o755 if p.is_dir() or os.access(p,os.X_OK) else 0o644)
    for p in ('var/tmp','tmp'):
        (root/p).chmod(0o1777)
