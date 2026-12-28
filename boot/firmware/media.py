"""Create two private EFI disks from the verified RAM trial. Never mount a disk."""
from hashlib import file_digest
import json
from pathlib import Path
import shutil
import subprocess as sp
import sys
import tempfile

source, out=map(Path,sys.argv[1:])
digests=json.loads((source/"inventory.json").read_text())["digests"]
for label,kernel,archive in [("NAUTICA","linux","initrd"),("NAUTICA-LTS","linux-lts","recovery-initrd")]:
    with tempfile.TemporaryDirectory(dir=out) as work:
        root=Path(work)
        (root/"EFI/BOOT").mkdir(parents=True)
        (root/"loader/entries").mkdir(parents=True)
        shutil.copyfile("/usr/lib/systemd/boot/efi/systemd-bootx64.efi",root/"EFI/BOOT/BOOTX64.EFI")
        (root/"loader/loader.conf").write_text("default desktop.conf\ntimeout 0\neditor no\n")
        for mode in ("desktop","console"):
            (root/"loader/entries"/(mode+".conf")).write_text(
                f"title {label} / {mode}\nlinux /{kernel}\ninitrd /{archive}\n"
                f"options console=tty0 console=ttyS0,115200 quiet loglevel=3 nautica.mode={mode}\n")
        for name in (kernel,archive):
            if (source/name).is_symlink() or not (source/name).is_file():
                raise ValueError(name)
            shutil.copyfile(source/name,root/name)
            with (root/name).open("rb") as f:
                if file_digest(f,"sha256").hexdigest()!=digests[name]:
                    raise ValueError("Guest checksum mismatch for "+name)
        disk=root/(label+".img")
        with disk.open("xb") as f: f.truncate(322<<20)
        sp.run(["sfdisk","--quiet",disk],input=b"label: gpt\nstart=2048, size=655360, type=uefi\n",check=True)
        sp.run(["mkfs.fat","--invariant","-F32","-n",label,"--offset=2048",disk,"327680"],check=True)
        sp.run(["mcopy","-i",str(disk)+"@@1M","-s",root/"EFI",root/"loader",root/kernel,root/archive,"::/"],check=True)
        disk.chmod(0o400)
        (out/disk.name).hardlink_to(disk)
