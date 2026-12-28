"""Start a disposable preview of the actual removable image."""
from pathlib import Path
import argparse
import hashlib
import os
import shutil
import stat
import subprocess as sp
import sys
import tempfile

RUNTIME=Path(__file__).resolve().parent/"runtime"
if not RUNTIME.is_dir():RUNTIME=Path.home()/"Downloads/Pacific Arch Desktop VM/runtime"
IMAGE="Nautica-Startup-x64.img"

def checked(folder):
    disk=folder/IMAGE
    if not stat.S_ISREG(disk.lstat().st_mode):raise ValueError("Expected a regular image")
    expected={p:h for h,p in (s.split("  ",1) for s in (folder/"SHA256SUMS").read_text().splitlines())}
    with disk.open("rb") as f:
        if hashlib.file_digest(f,"sha256").hexdigest()!=expected[IMAGE]:raise ValueError("Image checksum failed")
    return disk

def command(runtime,disk,work,headless=False,video="VGA"):
    fw=runtime/"firmware"
    shutil.copyfile(fw/"OVMF_VARS.4m.fd",work/"vars.fd")
    kvm=os.access("/dev/kvm",os.R_OK|os.W_OK)
    return [runtime/"bin/ld-linux-x86-64.so.2","--inhibit-cache","--library-path",runtime/"lib",
            runtime/"bin/qemu-system-x86_64","-no-user-config","-nodefaults","-L",fw,"-name","Nautica Linux Startup",
            "-machine","q35,vmport=off","-accel","kvm" if kvm else "tcg,thread=multi","-cpu","host" if kvm else "max",
            "-smp","4","-m","2048","-nic","none","-no-reboot",
            "-display","none" if headless else "gtk,gl=off,zoom-to-fit=on,clipboard=off",
            "-monitor","unix:monitor,server=on,wait=off" if headless else "none",
            "-serial","stdio" if headless else "null","-vga","none","-device",video,
            "-drive","if=pflash,readonly=on,format=raw,file="+str(fw/"OVMF_CODE.4m.fd").replace(",",",,"),
            "-drive","if=pflash,format=raw,file=vars.fd","-device","qemu-xhci",
            "-device","usb-kbd","-device","usb-mouse",
            "-drive","if=none,format=raw,id=boot,readonly=on,file="+str(disk).replace(",",",,"),
            "-device","virtio-blk-pci,drive=boot,bootindex=1"]

if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runtime",type=Path,default=RUNTIME)
    parser.add_argument("--code",action="store_true",help="Show the local sign-in code on this terminal")
    args=parser.parse_args()
    folder=Path(__file__).resolve().parent
    disk=checked(folder)
    if args.code:
        if not sys.stdout.isatty():raise SystemExit("Use a private terminal to view the recovery code.")
        print((folder/"recovery-code").read_text().strip())
        sys.exit()
    rt=args.runtime.resolve()
    with tempfile.TemporaryDirectory() as tmp:
        work=Path(tmp)
        sys.exit(sp.call(command(rt,disk,work),cwd=work,env=dict(os.environ,QEMU_MODULE_DIR=str(rt/"modules"),GSETTINGS_SCHEMA_DIR=str(rt))))
