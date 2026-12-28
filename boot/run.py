"""Start only guest images in a private build directory. No host mounts or port forwarding."""
import argparse
import fcntl
import re
import os
import hashlib
import json
from pathlib import Path
import subprocess as sp
import tempfile
import time


SETUP_SHA="7ab9ac9a9e682e89069b58481ce8698560ef0880edb3b0a94b4a05301d540dc7"

def export(folder,name,digest):
    # Work is an ext4 guest directory. Keep the volume unmounted and read only one named file.
    if os.geteuid()==0 or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]{0,72}\.(iso|img)",name) or not re.fullmatch("[A-Fa-f0-9]{64}",digest):
        raise ValueError("Use an ordinary account, a simple .iso or .img name and the publisher's SHA-256")
    dest=folder/name
    disk=folder/"system.raw"
    if os.path.lexists(dest) or disk.is_symlink() or not disk.is_file():
        raise ValueError("File already exists or guest disk unavailable")
    with disk.open("rb") as volume,tempfile.TemporaryDirectory(dir=folder) as scratch:
        try:fcntl.lockf(volume,fcntl.LOCK_SH|fcntl.LOCK_NB)
        except BlockingIOError:raise ValueError("Shut down the guest before exporting") from None
        tmp=Path(scratch)/"image"
        sha=hashlib.sha256()
        with tmp.open("xb") as out,sp.Popen(["/usr/bin/debugfs","-R","cat /Work/"+name,"/proc/self/fd/"+str(volume.fileno())],
                pass_fds=[volume.fileno()],stdout=sp.PIPE,stderr=sp.DEVNULL) as proc:
            while block:=proc.stdout.read(1<<20):
                if out.tell()+len(block)>2<<30:
                    proc.kill()
                    raise ValueError("Image exceeds 2 GiB")
                sha.update(block)
                out.write(block)
            if proc.wait() or not out.tell() or sha.hexdigest()!=digest.lower():
                raise ValueError("Image missing or checksum mismatch. Nothing exported.")
            out.flush()
            os.fsync(out.fileno())
        tmp.chmod(0o600)
        os.link(tmp,dest)
    print("Verified image",dest.resolve())
    return dest


def finish_usb(path,expected):
    with path.open("rb") as f:
        if hashlib.file_digest(f,"sha256").hexdigest()!=expected:
            print("No verified USB. Discard the incomplete file",path)
            return
    dest=path.with_suffix(".img")
    os.link(path,dest)
    path.unlink()
    print("Verified USB image",dest)
    return dest

def command(runtime,folder,mode,network=False,plain=False,headless=True,*,usb=False,media=False,memory=None,installer=False,output=None):
    inventory=json.loads((folder/"inventory.json").read_text())
    small=mode=="desk"
    if memory is None:
        available=next((int(row.split()[1]) for row in Path("/proc/meminfo").read_text().splitlines() if row.startswith("MemAvailable:")),0)
        memory=4096 if not small or available>6*1024*1024 else 768
    if memory<512 or memory>8192:raise ValueError("Use 512 to 8192 MiB")
    console_net=network and mode=="normal" and inventory["kernels"]["linux"] in ("7.3.11-nautica-shoal","7.3.11-nautica-shoal-usb")
    if network and not console_net and mode not in ("repair","console","desk"):
        raise ValueError("Network access requires Shoal consoles or a recovery profile")
    if mode not in ("normal","current","backup","repair","console","desk"):
        raise ValueError(mode)
    digests=inventory["digests"]
    def image(name):
        path=folder/name
        if path.is_symlink() or not path.is_file():
            raise ValueError(f"Expected a guest file: {name}")
        if name!="system.raw":
            expected=path.with_suffix(".sha256").read_text().strip() if name in ("rescue.raw","boot.raw") else digests[name]
            with path.open("rb") as f:
                if hashlib.file_digest(f,"sha256").hexdigest()!=expected:
                    raise ValueError("Guest image integrity check failed for "+name)
        return path
    kernel=image({"normal":"linux","current":"current"}.get(mode,"linux-lts"))
    initrd=image({"normal":"initrd","current":"current-initrd","desk":"desk-initrd"}.get(mode,"recovery-initrd"))
    cmd=[runtime/"bin/ld-linux-x86-64.so.2","--inhibit-cache","--library-path",runtime/"lib",
         runtime/"bin/qemu-system-x86_64","-no-user-config","-L",runtime/"firmware",
         "-name","Nautica OS / "+mode.capitalize(),"-machine","q35,vmport=off","-accel","kvm","-cpu","host","-smp","4","-m",str(memory),
         "-smbios","type=1,product=Nautica Boot Test",*(["-netdev","user,id=net","-device","virtio-net-pci,netdev=net,disable-legacy=on,romfile="] if network else ["-nic","none"]),
         "-display","none" if headless else "gtk,gl=off,zoom-to-fit=on,clipboard=off","-monitor","unix:monitor,server,nowait" if headless else "none",
         "-serial","stdio" if headless else "null","-no-reboot","-vga","std","-kernel",kernel,"-initrd",initrd,
         "-append","console=ttyS0,115200 quiet panic=1 nautica.mode="+("console" if small else mode)+(" nautica.console-net=1" if console_net else "")+(" nautica.boot=plain" if plain else "")+(" nautica.proof=1" if headless else "")]
    extra=small and memory>=3072 and (folder/"rescue.raw").exists()
    if small and network and not extra:cmd[cmd.index("-append")+1]+=" nautica.direct-net=1"
    for name,label in [("system.raw","TEST"),("rescue.raw","TOOLS")]:
        if name=="rescue.raw":
            if small:
                if not extra:continue
            elif not console_net and mode not in ("repair","console","desk"):continue
        if name=="system.raw" and mode in ("console","backup","current","desk") and not os.path.lexists(folder/name):
            continue
        slot="d"+label
        cmd+=["-drive","if=none,format=raw,id="+slot+",file="+str(image(name)).replace(",",",,")+
              (",readonly=on" if label=="TOOLS" else "" ),
              "-device","virtio-blk-pci,drive="+slot+",serial=NAUTICA-"+label]
    media=media or installer
    if usb or media:
        if mode=="normal" and not inventory["kernels"]["linux"].endswith("-usb"):
            raise ValueError("Use the USB kernel or LTS")
        cmd+=["-device","qemu-xhci,id=usb"]
    if usb:
        cmd+=["-device","usb-kbd,bus=usb.0,id=keys","-device","usb-mouse,bus=usb.0,id=pointer"]
    if media:
        if mode not in ("console","desk") or network or not (folder/"system.raw").exists():
            raise ValueError("USB creation needs an offline console with the test disk attached")
        cmd[cmd.index("-append")+1]+=" nautica.media=1"
        size=128<<20
        if installer:
            size=7<<30
            # Setup/releases/1.3.0-usb.sha256 pins the entire offline USB preview.
            src=Path.home()/"Projects/NauticaOS/Installers/USB/Pacific-Arch-x86_64-Setup-1.3.0-build-0.4.0-40.1-2026-12-26.img"
            if src.is_symlink() or not src.is_file() or src.stat().st_size!=size:raise ValueError("Setup 1.3.0 USB image unavailable")
            with src.open("rb") as f:
                if hashlib.file_digest(f,"sha256").hexdigest()!=SETUP_SHA:
                    raise ValueError("Setup USB checksum mismatch")
            cmd[cmd.index("-append")+1]+=" nautica.installer=1"
        else:src=image("boot.raw")
        stat=os.statvfs(folder)
        if stat.f_bavail*stat.f_frsize<size+(128<<20):raise ValueError("Not enough space for a new USB image")
        # Create a new, private file. Never truncate a previous stick or follow a link.
        fd,name=tempfile.mkstemp(prefix="Nautica-Setup-" if installer else "Nautica-USB-",suffix=".partial",dir=folder)
        with os.fdopen(fd,"wb") as f:f.truncate(size)
        if output is not None:output.extend([Path(name),SETUP_SHA if installer else (folder/"boot.sha256").read_text().strip()])
        print("Pending USB output",name,flush=True)
        cmd+=["-drive","if=none,id=template,format=raw,readonly=on,file="+str(src).replace(",",",,"),
              "-device","virtio-blk-pci,drive=template,serial=NAUTICA-MEDIA",
              "-drive","if=none,id=stick,format=raw,file="+name.replace(",",",,"),
              "-device","usb-storage,bus=usb.0,drive=stick,removable=on,serial=NAUTICA-BLANK"]
    return cmd


def reaches_login(cmd,work,env,timeout=25):
    # Probe a disposable overlay. Never kill a VM writing to the real guest disk.
    with tempfile.TemporaryDirectory(dir=work) as scratch:
        log=Path(scratch)/"serial"
        with log.open("xb") as out:
            proc=sp.Popen([*cmd,"-snapshot"],env=env,cwd=scratch,stdout=out,stderr=sp.STDOUT)
            try:
                until=time.monotonic()+timeout
                while time.monotonic()<until and proc.poll() is None:
                    if b"LOGIN 10" in log.read_bytes():return True
                    time.sleep(.1)
                return False
            finally:
                if proc.poll() is None:
                    proc.terminate()
                    try:proc.wait(4)
                    except sp.TimeoutExpired:proc.kill();proc.wait()


def choose(runtime,folder,mode,network,work,env,probe=reaches_login,*,plain=False):
    if mode not in ("normal","current"):
        return mode,network
    options=[mode]
    if mode=="normal" and "current" in json.loads((folder/"inventory.json").read_text())["kernels"]:
        options.append("current")
    for option in options:
        net=network and option==mode
        try:
            trial=command(runtime,folder,option,net,plain=plain)
            if probe(trial,work,env):return option,net
        except (ValueError,OSError) as error:
            print(error,flush=True)
        print(option,"did not reach sign-in. Trying the next offline kernel.",flush=True)
    return "backup",False


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("directory",type=Path)
    p.add_argument("mode",choices=["normal","current","backup","repair","console","desk","export"])
    p.add_argument("--runtime",type=Path,default=Path.home()/"Downloads/Pacific Arch Desktop VM/runtime")
    p.add_argument("--network",action="store_true")
    p.add_argument("--plain",action="store_true")
    p.add_argument("--memory",type=int,help="Guest memory in MiB")
    p.add_argument("--usb",action="store_true",help="Add a virtual USB keyboard and mouse")
    p.add_argument("--installer",action="store_true",help="Make a new virtual stick from verified Setup 1.3.0")
    p.add_argument("--media",action="store_true",help="Attach the trusted rescue source and a new virtual USB disk")
    args=p.parse_args()
    if args.mode=="export":
        try:export(args.directory,input("Image name in Work   "),input("Publisher SHA-256   "))
        except (OSError,ValueError) as error:raise SystemExit(str(error))
        raise SystemExit
    runtime=args.runtime.resolve(strict=True)
    with tempfile.TemporaryDirectory() as tmp:
        if os.geteuid()==0:
            raise ValueError("Run QEMU as your usual account")
        os.environ.pop("LD_LIBRARY_PATH",None)
        os.environ.pop("LD_PRELOAD",None)
        os.environ["GSETTINGS_SCHEMA_DIR"]=str(runtime)
        folder=args.directory.resolve(strict=True)
        env=dict(os.environ,QEMU_MODULE_DIR=str(runtime/"modules"))
        mode,network=choose(runtime,folder,args.mode,args.network,tmp,env,plain=args.plain)
        print("Starting",mode,flush=True)
        output=[]
        cmd=command(runtime,folder,mode,network,args.plain,False,usb=args.usb,media=args.media,memory=args.memory,installer=args.installer,output=output)
        sp.run(cmd,env=env,cwd=tmp,check=True)
        if output:finish_usb(*output)
