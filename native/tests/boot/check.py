"""Networkless systemd-boot tests. Use only scratch disks and disposable OVMF variables."""
import argparse
from pathlib import Path
import re
import shutil
import subprocess as sp
import tempfile


def disk(work, kernels, trial):
    esp = work/"esp"
    entries = esp/"loader/entries"
    entries.mkdir(parents=True)
    (esp/"EFI/BOOT").mkdir(parents=True)
    shutil.copyfile("/usr/lib/systemd/boot/efi/systemd-bootx64.efi", esp/"EFI/BOOT/BOOTX64.EFI")
    for package, (image, _) in kernels.items():
        shutil.copyfile(image,esp/package)
    for entry, package, version, action in (
        ("trial+1" if trial else "main","linux",2,"fail" if trial else "stage"),
        ("lts","linux-lts",1,"stable"),
    ):
        (entries/(entry+".conf")).write_text(
            f"title Nautica {entry}\nsort-key nautica\nversion {version}\nlinux /{package}\n"
            f"initrd /initrd\noptions console=ttyS0,115200 quiet panic=1 -- {action}\n")
    (esp/"loader/loader.conf").write_text("timeout 0\neditor no\n"+("" if trial else "default main.conf\n"))
    sp.run(["cc","-Wall","-Wextra","-Werror","-static","-Os",Path(__file__).with_name("init.c").resolve(),
            "-o","init"],cwd=work,check=True)
    for folder in ("sys","vars"):
        (work/folder).mkdir()
    with (esp/"initrd").open("xb") as out:
        sp.run(["cpio","--quiet","--owner=0:0","-o","-H","newc"],cwd=work,input=b"sys\nvars\ninit\n",stdout=out,check=True)
    with (work/"disk").open("xb") as f:
        f.truncate(130 << 20)
    sp.run(["sfdisk","--quiet","disk"],cwd=work,check=True,input=b"label: gpt\nstart=2048, size=262144, type=uefi\n")
    sp.run(["mkfs.fat","--invariant","-F32","-C","esp.fat","131072"],cwd=work,check=True)
    sp.run(["mcopy","-i","esp.fat","-s",*esp.iterdir(),"::/"],cwd=work,check=True)
    with (work/"disk").open("r+b") as dest,(work/"esp.fat").open("rb") as esp_image:
        dest.seek(1 << 20)
        shutil.copyfileobj(esp_image,dest)


def boot(runtime, work, log, accel):
    fw = runtime/"firmware"
    cmd = [runtime/"bin/ld-linux-x86-64.so.2","--inhibit-cache","--library-path",runtime/"lib",
           runtime/"bin/qemu-system-x86_64","-no-user-config","-L",fw,"-machine","q35","-accel",accel,
           "-cpu","host" if accel=="kvm" else "max","-m","1024","-smbios","type=1,product=Nautica Boot Test",
           "-nic","none","-display","none","-monitor","none","-serial","stdio","-no-reboot",
           "-drive","if=pflash,format=raw,readonly=on,file="+str(fw/"OVMF_CODE.4m.fd").replace(",",",,"),
           "-drive","if=pflash,format=raw,file=vars.fd","-drive","if=virtio,format=raw,file=disk"]
    with log.open("xb") as out:
        sp.run(cmd,cwd=work,env={"QEMU_MODULE_DIR":str(runtime/"modules")},timeout=120,check=True,stdout=out,stderr=sp.STDOUT)
    return log.read_text(errors="replace")


def check(args):
    kernels = {}
    for path in Path("/usr/lib/modules").iterdir():
        if (path/"pkgbase").is_file() and (path/"vmlinuz").is_file():
            package=(path/"pkgbase").read_text().strip()
            if package in ("linux","linux-lts"):
                if package in kernels:
                    raise ValueError("Ambiguous image for "+package)
                kernels[package]=(path/"vmlinuz",path.name)
    if args.kernel:
        release=(args.kernel/"include/config/kernel.release").read_text().strip()
        if release not in ("7.3.11-nautica","7.3.11-nautica-shoal","7.3.11-nautica-shoal-usb"):
            raise ValueError("Expected a Nautica build")
        kernels["linux"]=(args.kernel/"arch/x86/boot/bzImage",release)
    if len(kernels)!=2:
        raise ValueError("Both linux and linux-lts images are required")
    args.proof.mkdir(mode=0o700)
    for trial, cases in [
        (False, [("baseline","linux"),("once","linux-lts"),("restored","linux")]),
        (True, [("failed","linux"),("fallback","linux-lts"),("persistent","linux-lts")]),
    ]:
        with tempfile.TemporaryDirectory(dir=args.proof) as scratch:
            work=Path(scratch).resolve()
            disk(work,kernels,trial)
            shutil.copyfile(args.runtime/"firmware/OVMF_VARS.4m.fd",work/"vars.fd")
            for name, package in cases:
                log=args.proof/(name+".log")
                output=boot(args.runtime,work,log,args.accel)
                efi={k:bytes.fromhex(v)[4:].decode("utf-16le").rstrip("\0") for k,v in
                     re.findall(r"^EFI (Loader\w+) ([a-f0-9]+)$",output,re.M)}
                selected=efi.get("LoaderEntrySelected")
                expected="trial.conf" if name=="failed" else "main.conf" if package=="linux" else "lts.conf"
                if selected!=expected or selected not in efi.get("LoaderEntries","").split("\0"):
                    raise RuntimeError(f"Wrong boot loader entry in {log}")
                print(name,selected,kernels[package][1],flush=True)
                if ("KERNEL "+kernels[package][1]+"\n") not in output:
                    raise RuntimeError(f"Unexpected kernel, see {log}")
                if name=="failed":
                    if "TRIAL REJECTED" not in output or "Kernel panic" not in output or "BOOT OK" in output:
                        raise RuntimeError("Expected failed trial")
                    sp.run(["mdir","-i","disk@@1M","::/loader/entries/trial+0-1.conf"],cwd=work,check=True)
                elif "BOOT OK" not in output:
                    raise RuntimeError("Boot failed")
                if name=="baseline" and "STAGED" not in output:
                    raise RuntimeError("Could not stage the single boot")
                if name in ("once","restored") and efi.get("LoaderEntryDefault")!="absent.conf":
                    raise RuntimeError("Lost stale EFI default")
                if "LoaderEntryOneShot" in efi:
                    raise RuntimeError("Single boot request persisted")


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("runtime",type=Path)
    p.add_argument("proof",type=Path)
    p.add_argument("--kernel",type=Path)
    p.add_argument("--accel",choices=("kvm","tcg"),default="kvm")
    args=p.parse_args()
    args.runtime=args.runtime.resolve(strict=True)
    check(args)
