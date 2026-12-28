"""Start only guest images in a private build directory. No host mounts or port forwarding."""
import argparse
import os
import hashlib
import json
from pathlib import Path
import subprocess as sp
import tempfile


def command(runtime,folder,mode,network=False,plain=False,headless=True):
    if network and mode not in ("repair","console"):
        raise ValueError("Networking belongs to the recovery profile")
    if mode not in ("normal","backup","repair","console"):
        raise ValueError(mode)
    digests=json.loads((folder/"inventory.json").read_text())["digests"]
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
    kernel=image("linux" if mode=="normal" else "linux-lts")
    cmd=[runtime/"bin/ld-linux-x86-64.so.2","--inhibit-cache","--library-path",runtime/"lib",
         runtime/"bin/qemu-system-x86_64","-no-user-config","-L",runtime/"firmware",
         "-name","Nautica OS / "+mode.capitalize(),"-machine","q35","-accel","kvm","-cpu","host","-smp","4","-m","4096",
         "-smbios","type=1,product=Nautica Boot Test",*(["-netdev","user,id=net","-device","virtio-net-pci,netdev=net,romfile="] if network else ["-nic","none"]),
         "-display","none" if headless else "gtk,gl=off,zoom-to-fit=on,clipboard=off","-monitor","unix:monitor,server,nowait" if headless else "none",
         "-serial","stdio" if headless else "null","-no-reboot","-vga","std","-kernel",kernel,"-initrd",image("initrd" if mode=="normal" else "recovery-initrd"),
         "-append","console=ttyS0,115200 quiet panic=1 nautica.mode="+mode+(" nautica.boot=plain" if plain else "")+(" nautica.proof=1" if headless else "")]
    for name,label in [("system.raw","TEST"),("rescue.raw","TOOLS")]:
        if name=="rescue.raw" and mode not in ("repair","console"): continue
        if name=="system.raw" and mode in ("console","backup") and not os.path.lexists(folder/name):
            continue
        slot="d"+label
        cmd+=["-drive","if=none,format=raw,id="+slot+",file="+str(image(name)).replace(",",",,")+
              (",readonly=on" if label=="TOOLS" else "" ),
              "-device","virtio-blk-pci,drive="+slot+",serial=NAUTICA-"+label]
    return cmd


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("directory",type=Path)
    p.add_argument("mode",choices=["normal","backup","repair","console"])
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
        sp.run(command(runtime,args.directory.resolve(strict=True),args.mode,args.network,args.plain,False),
               env=dict(os.environ,QEMU_MODULE_DIR=str(runtime/"modules")),cwd=tmp,check=True)
