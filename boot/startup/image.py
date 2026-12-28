"""Build removable x64 EFI media. Never mount a device or write host boot files."""
from pathlib import Path
import argparse
import base64
import json
import os
import secrets
import shutil
import subprocess as sp
import sys
import tempfile

HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent))
from build import assemble,copy,write
from hardware.image import MAIN,LTS,check,digest,drivers,pack

MODULES="""nvme ahci sd_mod xhci_pci usbhid hid_generic usb_storage uas
hid_logitech_dj hid_logitech_hidpp hid_logitech psmouse uinput virtio_pci virtio_blk bochs coretemp vmd""".split()
DISK="Nautica-Startup-x64.img"

def screens(root):
    # No image decoder runs in PID 1.
    wallpaper=base64.b64encode((HERE/"Waves.jpg").read_bytes()).decode()
    for step,title in enumerate(("Linux kernel","Memory ready","Input and video","RAM-only session","Console ready","Startup tools",
                                 "Recovery Desk","Code rejected"),start=1):
        login=step>6
        bar=''.join(f'<rect x="{108+i*60}" y="307" width="54" height="5" rx="2.5" fill="{("#86f3e2" if i<step else "#345074")}"/>' for i in range(6))
        caption=("Enter your recovery code and press Enter" if step==7 else "Check your code and try again") if login else f"{title}    /    {step} of 6"
        svg=f'''<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="1280" height="800" viewBox="0 0 1280 800">
<image width="1280" height="800" preserveAspectRatio="xMaxYMid slice" xlink:href="data:image/jpeg;base64,{wallpaper}"/>
<g transform="translate(108 112) scale(.48)">
<path d="M24 0H51L27 96H0ZM101 0H128L104 96H77Z" fill="#86f3e2"/>
<path d="M49 0H76L103 96H76Z" fill="#fff"/>
</g>
<g fill="#f5f7fc" font-family="Inter">
<text x="192" y="149" font-weight="800" letter-spacing="6" font-size="34">NAUTICA</text>
<text x="105" y="232" font-size="47" font-weight="650">{"Recovery Desk" if login else "Linux Startup"}</text>
<text x="108" y="279" font-size="21" fill="{"#ffb8af" if step==8 else "#e3efff"}">{caption}</text>
{'<text x="108" y="318" font-size="17" fill="#9fdfec">Input stays hidden</text>' if login else bar}</g></svg>'''
        png=sp.check_output(["rsvg-convert"],input=svg.encode())
        raw=sp.check_output(["ffmpeg","-loglevel","error","-i","pipe:0","-threads","1","-pix_fmt","bgra","-f","rawvideo","pipe:1"],input=png)
        check(len(raw)==1280*800*4,"Frame size")
        (root/"etc/nautica"/str(step)).write_bytes(raw)

def media(out,tree):
    write(tree,"loader/loader.conf","default startup.conf\ntimeout 2\neditor no\nauto-entries no\nauto-firmware no\n")
    for i,(entry,title,kernel,initrd,options) in enumerate((
        ("startup","Nautica Linux Startup 1.1.0","linux","initrd","startup"),
        ("desk","Recovery Desk   (independent LTS)","linux-lts","recovery-initrd","desk"),
        ("text","Recovery console   (LTS, text only)","linux-lts","recovery-initrd","desk nautica.boot=plain"))):
        write(tree,"loader/entries/"+entry+".conf",
              f"title {title}\nsort-key nautica\nversion {3-i}\nlinux /{kernel}\ninitrd /{initrd}\n"
              f"options console=tty0 console=ttyS0,115200 quiet loglevel=3 nautica.mode={options}\n")
    copy(Path("/usr/lib/systemd/boot/efi/systemd-bootx64.efi"),tree/"EFI/BOOT/BOOTX64.EFI")
    files=[p for p in tree.rglob("*") if p.is_file()]
    payload=sum(p.stat().st_size for p in files)
    mib=max(128,((payload+(128<<20)-1)//(64<<20))*64)
    disk=out/DISK
    with disk.open("xb") as f:f.truncate((mib+2)<<20)
    sp.run(["sfdisk","--quiet",disk],check=True,input=f"label: gpt\nstart=2048, size={mib*2048}, type=uefi\n".encode())
    fat=tree.parent/"system.fat"
    sp.run(["mkfs.fat","--invariant","-F32","-n","NAUTICA","-C",fat,str(mib*1024)],check=True)
    sp.run(["mcopy","-s","-i",fat,*sorted(tree.iterdir()),"::/"],check=True)
    sp.run(["fsck.fat","-n",fat],check=True)
    with disk.open("r+b") as f,fat.open("rb") as src:
        f.seek(1<<20)
        shutil.copyfileobj(src,f)
    disk.chmod(0o400)
    sp.run(["sfdisk","--verify",disk],check=True)
    parts={}
    for path in files:
        name=path.relative_to(tree).as_posix()
        test=tree.parent/"extract"
        sp.run(["mcopy","-i",str(disk)+"@@1M","::/"+name,test],check=True)
        check(digest(test)==digest(path),"EFI read-back failed for "+name)
        parts[name]={"bytes":path.stat().st_size,"sha256":digest(path)}
        test.unlink()
    return {"payload":payload,"partition_mib":mib,"files":parts,"image":digest(disk)}

def build(args):
    check(os.geteuid()!=0,"Use an ordinary account")
    os.umask(0o022)
    out=args.output.absolute()
    out.mkdir(mode=0o700)
    out=out.resolve(strict=True)
    hw=args.kernel.resolve(strict=True)
    check((hw/"include/config/kernel.release").read_text().strip()==MAIN,"Unexpected kernel")
    config=(hw/".config").read_text().splitlines()
    for option in ("DRM_EFIDRM","DRM_BOCHS","EFI_STUB","INPUT_UINPUT","SENSORS_CORETEMP"):
        check(f"CONFIG_{option}=y" in config,"Missing "+option)
    code=secrets.token_hex(8)
    write(out,"recovery-code",code+"\n")
    (out/"recovery-code").chmod(0o600)
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        work=Path(tmp)
        tree=work/"efi"
        root=work/"root"
        copy(hw/"arch/x86/boot/bzImage",tree/"linux")
        copy(Path("/usr/lib/modules")/LTS/"vmlinuz",tree/"linux-lts")
        assemble(root,None,None,code,hardware=True,startup=True)
        (root/"etc/nautica").mkdir()
        screens(root)
        microcode="kernel/x86/microcode/GenuineIntel.bin"
        copy(Path("/usr/lib/firmware/intel-ucode/06-c6-02"),work/microcode)
        for release,modules,archive in ((MAIN,hw/"drivers","initrd"),(LTS,Path("/"),"recovery-initrd")):
            drivers(root,modules,release,MODULES)
            with (tree/archive).open("xb") as f:
                sp.run(["cpio","--quiet","--owner=0:0","-o","-H","newc"],cwd=work,
                       input=(microcode+"\n").encode(),stdout=f,check=True)
            paths=[root/"init",*(root/"usr").rglob("*"),*(root/"etc/nautica").glob("[1-8]")]
            paths=sorted(p for p in paths if p.is_file() and not p.is_symlink())
            # The signing tree is private. Only shipped binaries and data are readable by the checker.
            for p in paths:p.chmod((p.stat().st_mode & 0o111)|0o644)
            write(root,"etc/nautica/kit.sha256","".join(f"{digest(p)}  /{p.relative_to(root)}\n" for p in paths))
            print(release,len(paths),"files in recovery check")
            pack(root,tree/archive)
            shutil.rmtree(root/"usr/lib/modules"/release)
        record=media(out,tree)
        record["kernels"]=[MAIN,LTS]
        print("EFI payload",record["payload"],"bytes. Partition",record["partition_mib"],"MiB.")
    write(out,"inventory.json",json.dumps(record,indent=2)+"\n")
    for name in ("Start","preview.py","README.md"):
        copy(HERE/name,out/name)
    write(out,"SHA256SUMS","".join(digest(out/n)+"  "+n+"\n" for n in (DISK,"Start","preview.py","inventory.json","README.md")))

if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("output",type=Path)
    p.add_argument("--kernel",type=Path,required=True)
    build(p.parse_args())
