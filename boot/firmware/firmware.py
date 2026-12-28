"""Launch the Nautica x64 Q35 firmware with isolated pflash and read-only guest media."""
import argparse
import fcntl
import hashlib
import os
from pathlib import Path
import shutil
import struct
from uuid import UUID
import subprocess as sp
import tempfile

RUNTIME=Path.home()/"Downloads/Pacific Arch Desktop VM/runtime"
CODE="OVMF_CODE.4m.fd"
VARS="OVMF_VARS.4m.fd"
DRIVES=("NAUTICA.img","NAUTICA-LTS.img")

def verify(folder):
    hashes={name:digest for digest,name in (line.split("  ",1) for line in (folder/"SHA256SUMS").read_text().splitlines())}
    for name in (CODE,VARS,*DRIVES):
        p=folder/name
        if p.is_symlink() or not p.is_file():
            raise ValueError("Expected a regular file: "+name)
        with p.open("rb") as f:
            if hashlib.file_digest(f,"sha256").hexdigest()!=hashes[name]:
                raise ValueError("Checksum mismatch: "+name)

def hardware(data):
    # Read only the pinned EDK II X64 authenticated store. Never use guest
    # strings as arguments, file names or numbers outside these choices.
    default=(4,4096)
    if len(data)!=540672 or data[40:44]!=b"_FVH":
        return default
    base=struct.unpack_from("<H",data,48)[0]
    if data[base:base+16]!=UUID("aaf32c78-947b-439a-a180-2e144ec37792").bytes_le:
        return default
    end=base+struct.unpack_from("<I",data,base+16)[0]
    if end>len(data) or data[base+20:base+22]!=b"\x5a\xfe":
        return default
    pos=base+28
    name="NauticaSetup\0".encode("utf-16-le")
    owner=UUID("9d0647f3-bec6-4790-814c-53d337f91354").bytes_le
    while pos+60<=end and data[pos:pos+2]==b"\xaa\x55":
        n,size=struct.unpack_from("<II",data,pos+36)
        start=pos+60+n
        if start+size>end:
            break
        if (data[pos+2]==0x3f and n==len(name) and size==808 and data[pos+44:pos+60]==owner
                and data[pos+60:start]==name):
            version,delay,accent,clock,page,cpu,ram=struct.unpack_from("<I6B",data,start)
            if version==2 and delay<=10 and accent<3 and clock<2 and page<6 and cpu<3 and ram<4:
                return (2,4,8)[cpu],(3072,4096,6144,8192)[ram]
            break
        pos=(start+size+3)&~3
    return default

def start(folder,work,runtime,setup=True,cpus=None,memory=None,headless=False,drives=DRIVES):
    def path(p):
        return str(p).replace(",",",,")
    nvram=work/"nvram.fd"
    if not os.path.lexists(nvram):
        with nvram.open("xb") as f, (folder/VARS).open("rb") as src:
            shutil.copyfileobj(src,f)
    if nvram.is_symlink() or not nvram.is_file() or nvram.stat().st_nlink!=1 or nvram.stat().st_size!=(folder/VARS).stat().st_size:
        raise ValueError("Expected a private variable store")
    saved_cpu,saved_ram=hardware(nvram.read_bytes())
    cpus,memory=cpus or saved_cpu,memory or saved_ram
    kvm=os.access("/dev/kvm",os.R_OK|os.W_OK)
    cmd=[runtime/"bin/ld-linux-x86-64.so.2","--inhibit-cache","--library-path",runtime/"lib",
         runtime/"bin/qemu-system-x86_64","-no-user-config","-L",runtime/"firmware",
         "-name","Nautica UEFI 1.0.0","-machine","q35,smm=on",
         "-global","driver=cfi.pflash01,property=secure,value=on","-global","ICH9-LPC.disable_s3=1",
         "-accel","kvm" if kvm else "tcg,thread=multi","-cpu","host" if kvm else "max",
         "-smp",str(cpus),"-m",str(memory),"-rtc","base=localtime","-nic","none",
         "-display","none" if headless else "gtk,gl=off,zoom-to-fit=on,clipboard=off",
         "-monitor","unix:monitor,server=on,wait=off" if headless else "none",
         "-serial","file:serial" if headless else "null",
         "-drive","if=pflash,format=raw,readonly=on,file="+path(folder/CODE),
         "-drive","if=pflash,format=raw,file=nvram.fd",
         "-vga","none","-device","VGA,xres=1280,yres=800","-device","virtio-tablet-pci"]
    if headless: cmd+=["-qmp","unix:qmp,server=on,wait=off"]
    if setup:
        cmd+=["-fw_cfg","name=opt/org.nautica/Setup,string=1"]
    for n,name in enumerate(drives):
        cmd+=["-drive",f"if=none,id=d{n},format=raw,readonly=on,file="+path(folder/name),
              "-device",f"virtio-blk-pci,drive=d{n},serial=NAUTICA-{n}"]
    return sp.Popen(cmd,cwd=work,env=dict(os.environ,QEMU_MODULE_DIR=str(runtime/"modules"),GSETTINGS_SCHEMA_DIR=str(runtime)))

if __name__=="__main__":
    os.umask(0o077)
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--boot",action="store_true",help="Observe the saved delay and boot priority instead of opening setup")
    p.add_argument("--reset",action="store_true",help="Archive this VM's variable store and start from a clean template")
    p.add_argument("--cpus",type=int,choices=[2,4,8,16],help="Override saved vCPUs for this launch")
    p.add_argument("--memory",type=int,choices=[3072,4096,6144,8192,16384],help="Override saved memory in MiB for this launch")
    p.add_argument("--runtime",type=Path,default=RUNTIME)
    args=p.parse_args()
    folder=Path(__file__).resolve().parent
    state=folder/"State"
    state.mkdir(mode=0o700,exist_ok=True)
    if state.is_symlink(): raise SystemExit("Expected a local State directory")
    with (state/"lock").open("a") as lock:
        try: fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        except BlockingIOError: raise SystemExit("The UEFI preview is already running")
        verify(folder)
        nvram=state/"nvram.fd"
        if args.reset and nvram.is_file() and not nvram.is_symlink():
            backup=Path(tempfile.mkdtemp(prefix="backup-",dir=state))
            nvram.rename(backup/nvram.name)
            print("Archived the previous variable store in",backup)
        vm=start(folder,state,args.runtime.resolve(),not args.boot,args.cpus,args.memory)
        try: raise SystemExit(vm.wait())
        except KeyboardInterrupt:
            vm.terminate()
            vm.wait()
