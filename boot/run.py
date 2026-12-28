"""Start only guest images in a private build directory. No host mounts or port forwarding."""
import argparse
import os
import hashlib
import json
from pathlib import Path
import subprocess as sp
import tempfile
import time


def command(runtime,folder,mode,network=False,plain=False,headless=True):
    inventory=json.loads((folder/"inventory.json").read_text())
    console_net=network and mode=="normal" and inventory["kernels"]["linux"]=="7.3.11-nautica-shoal"
    if network and not console_net and mode not in ("repair","console"):
        raise ValueError("Network access requires Shoal consoles or a recovery profile")
    if mode not in ("normal","current","backup","repair","console"):
        raise ValueError(mode)
    digests=inventory["digests"]
    def image(name):
        path=folder/name
        if path.is_symlink() or not path.is_file():
            raise ValueError(f"Expected a guest file: {name}")
        if name!="system.raw":
            expected=(folder/"rescue.sha256").read_text().strip() if name=="rescue.raw" else digests[name]
            with path.open("rb") as f:
                if hashlib.file_digest(f,"sha256").hexdigest()!=expected:
                    raise ValueError("Guest image integrity check failed for "+name)
        return path
    kernel=image({"normal":"linux","current":"current"}.get(mode,"linux-lts"))
    initrd=image({"normal":"initrd","current":"current-initrd"}.get(mode,"recovery-initrd"))
    cmd=[runtime/"bin/ld-linux-x86-64.so.2","--inhibit-cache","--library-path",runtime/"lib",
         runtime/"bin/qemu-system-x86_64","-no-user-config","-L",runtime/"firmware",
         "-name","Nautica OS / "+mode.capitalize(),"-machine","q35","-accel","kvm","-cpu","host","-smp","4","-m","4096",
         "-smbios","type=1,product=Nautica Boot Test",*(["-netdev","user,id=net","-device","virtio-net-pci,netdev=net,disable-legacy=on,romfile="] if network else ["-nic","none"]),
         "-display","none" if headless else "gtk,gl=off,zoom-to-fit=on,clipboard=off","-monitor","unix:monitor,server,nowait" if headless else "none",
         "-serial","stdio" if headless else "null","-no-reboot","-vga","std","-kernel",kernel,"-initrd",initrd,
         "-append","console=ttyS0,115200 quiet panic=1 nautica.mode="+mode+(" nautica.console-net=1" if console_net else "")+(" nautica.boot=plain" if plain else "")+(" nautica.proof=1" if headless else "")]
    for name,label in [("system.raw","TEST"),("rescue.raw","TOOLS")]:
        if name=="rescue.raw" and not console_net and mode not in ("repair","console"): continue
        if name=="system.raw" and mode in ("console","backup","current") and not os.path.lexists(folder/name):
            continue
        slot="d"+label
        cmd+=["-drive","if=none,format=raw,id="+slot+",file="+str(image(name)).replace(",",",,")+
              (",readonly=on" if label=="TOOLS" else "" ),
              "-device","virtio-blk-pci,drive="+slot+",serial=NAUTICA-"+label]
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
    p.add_argument("mode",choices=["normal","current","backup","repair","console"])
    p.add_argument("--runtime",type=Path,default=Path.home()/"Downloads/Pacific Arch Desktop VM/runtime")
    p.add_argument("--network",action="store_true")
    p.add_argument("--plain",action="store_true")
    args=p.parse_args()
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
        sp.run(command(runtime,folder,mode,network,args.plain,False),env=env,cwd=tmp,check=True)
