"""Build an independent offline QEMU boot source. The console writes it to an empty emulated USB."""
from pathlib import Path
import hashlib,json,os,shutil,subprocess as sp,sys,tempfile

def create(root):
    root=root.resolve(strict=True)
    info=json.loads((root/"inventory.json").read_text())
    for name in ("linux-lts","desk-initrd"):
        with (root/name).open("rb") as f:
            if hashlib.file_digest(f,"sha256").hexdigest()!=info["digests"][name]:
                raise ValueError("Recovery input changed: "+name)
    with tempfile.TemporaryDirectory(dir=root) as temp:
        work=Path(temp)
        esp=work/"esp"
        (esp/"EFI/BOOT").mkdir(parents=True)
        (esp/"loader/entries").mkdir(parents=True)
        shutil.copyfile("/usr/lib/systemd/boot/efi/systemd-bootx64.efi",esp/"EFI/BOOT/BOOTX64.EFI")
        (esp/"loader/loader.conf").write_text("default recovery.conf\ntimeout 0\neditor no\n")
        for name,extra in (("recovery",""),("text"," nautica.boot=plain")):
            (esp/"loader/entries"/(name+".conf")).write_text("title Nautica OS "+name+"\nlinux /linux-lts\ninitrd /desk-initrd\noptions console=ttyS0,115200 quiet panic=1 nautica.mode=console"+extra+"\n")
        sp.run(["mkfs.fat","--invariant","-F32","-n","NAUTICA","-C","fat","129024"],cwd=work,check=True)
        sp.run(["mcopy","-i","fat","-s",*esp.iterdir(),root/"linux-lts",root/"desk-initrd","::/"],cwd=work,check=True)
        disk=work/"boot.raw"
        with disk.open("xb") as f:f.truncate(128<<20)
        sp.run(["sfdisk","--quiet",disk],input=b"label: gpt\nstart=2048, size=258048, type=uefi\n",check=True)
        with disk.open("r+b") as f,(work/"fat").open("rb") as volume:
            f.seek(1<<20)
            shutil.copyfileobj(volume,f)
            f.seek(0)
            digest=hashlib.file_digest(f,"sha256").hexdigest()
        os.link(disk,root/"boot.raw")
        (root/"boot.sha256").write_text(digest+"\n")

if __name__=="__main__":
    os.umask(0o077)
    create(Path(sys.argv[1]))
