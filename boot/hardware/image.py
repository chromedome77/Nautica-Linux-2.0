"""Build a private, disk-independent UEFI hardware trial. Ordinary files only."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import secrets
import shutil
import subprocess as sp
import sys
import tempfile

HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent))
from build import assemble,copy,write,closure

MAIN="7.3.11-nautica-hw"
LTS="6.18.71-2-lts"
MODULES="""nvme ahci sd_mod xhci_pci usbhid hid_generic usb_storage uas psmouse uinput
virtio_pci virtio_blk virtio_net bochs nvidia_drm nvidia_uvm i915 xe realtek r8169
iwlwifi iwlmvm btusb snd_hda_intel snd_hda_codec_nvhdmi snd_hda_codec_intelhdmi
snd_usb_audio kvm_intel vfio_pci vfio_iommu_type1 iommufd""".split()
PCI={"10de:2c02":"nvidia","8086:56a5":"i915","10ec:8126":"r8169","8086:2725":"iwlwifi",
     "144d:a809":"nvme","8086:7f62":"ahci","8086:7f6e":"xhci_pci","8086:7ec0":"xhci_pci"}


def digest(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f,"sha256").hexdigest()


def check(ok,reason):
    if not ok: raise ValueError(reason)


def kmod(tree,release,*args):
    return sp.check_output(["modprobe","-C","/dev/null","-d",tree,"-S",release,*args],text=True).splitlines()


def drivers(root,tree,release,modules=None):
    workstation=modules is None
    if workstation:modules=MODULES
    relpath=Path("lib/modules")/release
    src=tree/relpath
    dest=root/relpath
    for item in ("modules.order","modules.builtin","modules.builtin.modinfo"):
        copy(src/item,dest/item)
    paths=set()
    for name in modules:
        for line in kmod(tree,release,"--show-depends",name):
            if line.startswith("builtin "): continue
            check(line.startswith("insmod "),line)
            paths.add(Path(line.split()[1]).resolve(strict=True))
    for path in paths:
        name=path.relative_to(src.resolve())
        if release==MAIN:
            signer=sp.check_output(["modinfo","-F","signer",path],text=True).strip()
            check(signer,"Unsigned driver "+str(name))
        vermagic=sp.check_output(["modinfo","-F","vermagic",path],text=True)
        check(vermagic.startswith(release+" "),"Wrong driver ABI "+str(name))
        copy(path,dest/name)
    # Retain order only for the modules present in this image.
    order=dest/"modules.order"
    order.write_text("".join(x+"\n" for x in order.read_text().splitlines()
                             if (dest/x).exists() or (dest/(x+".zst")).exists()))
    sp.run(["depmod","-b",root,release],check=True)
    for name in modules:
        check(kmod(root,release,"--show-depends",name),"Missing "+name)
    if not workstation:return sorted(str(p.relative_to(src.resolve())) for p in paths)
    for ident,name in PCI.items():
        vendor,device=ident.upper().split(":")
        cls={"nvidia":"030000","i915":"030000","nvme":"010802","ahci":"010601","xhci_pci":"0C0330",
             "r8169":"020000","iwlwifi":"028000"}[name]
        alias=f"pci:v0000{vendor}d0000{device}sv00000000sd00000000bc{cls[:2]}sc{cls[2:4]}i{cls[4:]}"
        check(name in kmod(root,release,"-R",alias),"Unmatched "+ident)
    nv=sp.check_output(["modinfo","-b",root,"-k",release,"-F","version","nvidia"],text=True).strip()
    check(nv=="620.85.02","NVIDIA runtime and module version differ")
    return sorted(str(p.relative_to(src.resolve())) for p in paths)


def firmware(root,regdb):
    check(digest(regdb)=="e2649b989481da296a5a1793c3375d136ea27ed3faa4025b898a7119b213f823","Wrong regulatory data")
    fw=Path("/usr/lib/firmware")
    for pattern in ("nvidia/620.85.02/gsp_*.bin","nvidia/620.85.02/ucodes_*.bin","i915/dg2*.zst",
                    "iwlwifi-ty-a0-gf-a0-*.ucode.zst","iwlwifi-ty-a0-gf-a0.pnvm.zst",
                    "intel/ibt-*.sfi.zst","intel/ibt-*.ddc.zst","rtl_nic/rtl8126a-*.fw.zst"):
        files=sorted(fw.glob(pattern))
        check(files,"Missing firmware "+pattern)
        for path in files:
            copy(path,root/"usr/lib/firmware"/path.relative_to(fw))
    sp.run(["bsdtar","-xf",regdb,"--no-same-owner","usr/lib/firmware/regulatory.db",
            "usr/lib/firmware/regulatory.db.p7s"],cwd=root,check=True)


def pack(root,out):
    names=sorted(p.relative_to(root).as_posix() for p in root.rglob("*"))
    with out.open("ab") as f, sp.Popen(["zstd","-T4","-4","-q","-c"],stdin=sp.PIPE,stdout=f) as z:
        sp.run(["cpio","--quiet","--owner=0:0","-o","-H","newc","-0"],cwd=root,
               input=("\0".join(names)+"\0").encode(),stdout=z.stdin,check=True)
        z.stdin.close()
        check(z.wait()==0,"Initramfs compression failed")


def efi(out):
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        tree=Path(tmp)
        copy(Path("/usr/lib/systemd/boot/efi/systemd-bootx64.efi"),tree/"EFI/BOOT/BOOTX64.EFI")
        write(tree,"loader/loader.conf","default nautica.conf\ntimeout 5\neditor no\n")
        for i,(entry,title,kernel,archive,mode) in enumerate([
                ("nautica","Workstation","linux","initrd","desktop"),
                ("backup","LTS workstation","linux-lts","recovery-initrd","desktop"),
                ("console","Basic display and console","linux","initrd","console"),
                ("lts-safe","LTS basic display and console","linux-lts","recovery-initrd","console")]):
            write(tree,"loader/entries/"+entry+".conf",
                  f"title Nautica OS - {title}\nsort-key nautica\nversion {4-i}\nlinux /{kernel}\ninitrd /{archive}\n"
                  f"options console=tty0 console=ttyS0,115200 quiet loglevel=3 nautica.mode={mode}\n")
        disk=out/"Nautica-Hardware.img"
        with disk.open("xb") as f: f.truncate(1026<<20)
        sp.run(["sfdisk","--quiet",disk],input=b"label: gpt\nstart=2048, size=2097152, type=uefi\n",check=True)
        sp.run(["mkfs.fat","--invariant","-F32","-n","NAUTICA","--offset=2048",disk,"1048576"],check=True)
        sp.run(["mcopy","-i",str(disk)+"@@1M","-s",tree/"EFI",tree/"loader",
                *(out/n for n in ("linux","initrd","linux-lts","recovery-initrd")),"::/"],check=True)


def build(args):
    check(os.geteuid()!=0,"Use a normal account")
    os.umask(0o022)
    out=args.output.resolve()
    out.mkdir(mode=0o700)
    hw=args.kernel.resolve(strict=True)
    check((hw/"include/config/kernel.release").read_text().strip()==MAIN,"Wrong kernel")
    manifest=json.loads((args.workspace/"Desktop/nautica.json").read_text())["packages"]["pacific-native"]
    archive=(args.workspace/"Packages"/("pacific-native-"+manifest["version"]+"-x86_64.pkg.tar.zst")).resolve(strict=True)
    check(digest(archive)==manifest["sha256"],"Native archive mismatch")
    code=secrets.token_hex(8)
    write(out,"guest-code",code+"\n")
    (out/"guest-code").chmod(0o600)
    copy(hw/".config",out/"linux.config")
    copy(hw/"arch/x86/boot/bzImage",out/"linux")
    copy(Path("/usr/lib/modules")/LTS/"vmlinuz",out/"linux-lts")
    record={"native":manifest["version"],"kernels":{"linux":MAIN,"linux-lts":LTS},"drivers":{},"pci":PCI}
    with tempfile.TemporaryDirectory(dir=out) as temp:
        root=Path(temp)
        assemble(root,archive,manifest["version"],code,hardware=True)
        copy(Path("/usr/bin/kmod"),root/"usr/bin/kmod")
        (root/"usr/bin/modprobe").symlink_to("kmod")
        closure(root,[root/"usr/bin/kmod"])
        write(root,"etc/modprobe.d/display.conf","options nvidia_drm modeset=1 fbdev=1\n")
        firmware(root,args.regdb.resolve(strict=True))
        for release,tree,name in [(MAIN,hw/"drivers","initrd"),(LTS,Path("/"),"recovery-initrd")]:
            paths=drivers(root,tree,release)
            record["drivers"][release]=paths
            print(release,len(paths),"modules verified",flush=True)
            with tempfile.TemporaryDirectory(dir=out) as early:
                microcode="kernel/x86/microcode/GenuineIntel.bin"
                copy(Path("/usr/lib/firmware/intel-ucode/06-c6-02"),Path(early)/microcode)
                with (out/name).open("xb") as f:
                    sp.run(["cpio","--quiet","--owner=0:0","-o","-H","newc"],cwd=early,
                           input=(microcode+"\n").encode(),stdout=f,check=True)
            pack(root,out/name)
            shutil.rmtree(root/"usr/lib/modules"/release)
    efi(out)
    record["digests"]={n:digest(out/n) for n in ("linux","linux-lts","initrd","recovery-initrd","linux.config","Nautica-Hardware.img")}
    write(out,"inventory.json",json.dumps(record,indent=2)+"\n")


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("output",type=Path)
    p.add_argument("--kernel",type=Path,required=True)
    p.add_argument("--regdb",type=Path,required=True)
    p.add_argument("--workspace",type=Path,default=Path.home()/"Projects/NauticaOS")
    build(p.parse_args())
