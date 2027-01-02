#!/usr/bin/python3 -I
"""One reviewed image to one removable USB disk. The writer accepts no device or image paths."""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys

if __name__=="__main__":
    sys.path.insert(0,str(Path(__file__).resolve().parent))
    import disk_edit as disks
else:
    from . import disk_edit as disks

MIB=1<<20
CHUNK=4*MIB
LIMIT=64<<30
check=disks.check


def refusal(d,length):
    if d.get("tran")!="usb" or d.get("rm") is not True:return "Only removable USB sticks are eligible."
    if not d.get("disk-seq") or d.get("log-sec")!=512 or d.get("ro") is not False:return "Unsupported or read-only USB."
    if d["size"]<length:return "Too small for this image."
    ps=disks.parts(d)
    for p in [d,*ps]:
        if disks.mounts(p):return "In use. Unmount the stick first."
        if p.get("ro") is not False or disks.role(p) or p.get("partflags") not in (None,"","0x0"):
            return "System or protected partition."
        if re.search("boot|efi|linux|rescue|windows|system|installer|recover|macos",str(p.get("partlabel"))+str(p.get("label")),re.I):
            return "Possible boot media."
    if not ps and not d.get("pttype") and not d.get("fstype"):return ""
    if len(ps)==1 and not d.get("fstype") and d.get("pttype") in ("dos","gpt"):
        p=ps[0]
        if (p["type"]=="part" and p["name"]==disks.node(d["name"],1) and not p.get("children")
            and p.get("parttype") in (disks.BASIC,"0xb","0xc","0x7") and p.get("fstype") in ("vfat","exfat")):return ""
    return "Protected layout. Use a blank stick or one FAT or exFAT data partition."


def hash_stream(source,size,progress):
    sha=hashlib.sha256()
    for pos in range(0,size,CHUNK):
        count=min(size-pos,CHUNK)
        block=source.read(count)
        check(len(block)==count)
        sha.update(block)
        progress((pos+count)*100//size)
    return sha.hexdigest()


def copy_and_verify(source,target,size,digest,progress,flush):
    source.seek(0)
    target.seek(0)
    for pos in range(0,size,CHUNK):
        count=min(size-pos,CHUNK)
        block=source.read(count)
        check(len(block)==count and target.write(block)==count)
        progress("Writing USB",(pos+count)*100//size)
    flush(target)
    target.seek(0)
    check(hash_stream(target,size,lambda n:progress("Reading back USB",n))==digest)


def inspect_target(d,device):
    # A USB transport alone is not proof of removable media.
    sysdev=Path("/sys/class/block",d["name"])
    check(re.search(r"/usb[0-9]+/",str(sysdev.resolve(strict=True))) and (sysdev/"removable").read_text().strip()=="1")
    info=os.fstat(device.fileno())
    check(stat.S_ISBLK(info.st_mode) and f"{os.major(info.st_rdev)}:{os.minor(info.st_rdev)}"==d["maj:min"])
    check(int.from_bytes(fcntl.ioctl(device,0x80081280,bytes(8)),sys.byteorder)==d["disk-seq"])
    check(int.from_bytes(fcntl.ioctl(device,0x80081272,bytes(8)),sys.byteorder)==d["size"])
    block=os.pread(device.fileno(),MIB,0)
    if not disks.parts(d):
        check(block==bytes(MIB) and os.pread(device.fileno(),MIB,d["size"]-MIB)==bytes(MIB))
        return
    check(len(block)==MIB and not any(block[:440]) and not block[446] and not any(block[462:510]))
    p=disks.parts(d)[0]
    table=json.loads(disks.read("/usr/bin/sfdisk","-J","/dev/"+d["name"]))["partitiontable"]
    entry,=table["partitions"]
    check(table["label"]==d["pttype"] and entry["start"]==p["start"] and entry["size"]*512==p["size"]
          and not entry.get("bootable") and not entry.get("attrs") and entry["type"].lower()==p["parttype"].removeprefix("0x"))
    path="/dev/"+p["name"]
    check(disks.read("/usr/bin/blkid","-p","-s","TYPE","-o","value",path).strip()==p["fstype"].encode())
    if p["fstype"]=="vfat":
        listing=disks.read("/usr/bin/fsck.fat","-nl",path)
        check(not re.search(rb"efi|boot|grub|isolinux|windows|casper|vmlinuz|rescue|syslinux",listing,re.I))
    else:
        # Standard exFAT writes a minimal non-bootable stub. Protect custom boot code.
        with open(path,"rb") as part:
            boot=part.read(512)
            check(boot[3:11]==b"EXFAT   " and hashlib.sha256(boot[120:510]).hexdigest()=="5e27604db0d6112224a4fb03bbe1dab70206f41366d963db00948fce3297a806")


def flush_block(device):
    os.fsync(device.fileno())
    fcntl.ioctl(device,0x1261)  # BLKFLSBUF before the independent read-back


def write_usb(source,size,digest,name,identity,progress):
    check(0<size<=LIMIT and size%512==0 and re.fullmatch("[a-f0-9]{64}",digest))
    check(hash_stream(source,size,lambda n:progress("Verifying image",n))==digest)
    d=disks.scan()[name]
    check(disks.identity(d)==identity and not refusal(d,size))
    with open("/dev/"+name,"r+b",buffering=0,opener=lambda path,flags:os.open(path,flags|os.O_EXCL|os.O_NOFOLLOW)) as device:
        fcntl.flock(device,fcntl.LOCK_EX|fcntl.LOCK_NB)
        inspect_target(d,device)
        check(disks.identity(disks.scan()[name])==identity)
        try:
            if d.get("pttype")=="gpt" and size<d["size"]:
                check(os.pwrite(device.fileno(),bytes(512),d["size"]-512)==512)
            copy_and_verify(source,device,size,digest,progress,flush_block)
            fcntl.ioctl(device,0x125f)  # BLKRRPART
        except (OSError,ValueError):
            return 21
    return 0


def main(name,identity,pid,fd,size,digest):
    check(os.geteuid()==0 and pid.isdecimal() and fd.isdecimal())
    uid=int(os.environ["SUDO_UID"])
    check(uid>0 and Path("/proc",pid).stat().st_uid==uid)
    path=Path("/proc",pid,"fd",fd)
    prior=path.stat()
    check(prior.st_uid==uid and stat.S_ISREG(prior.st_mode) and not prior.st_nlink)
    # Only the caller's unlinked, already prepared regular file. Never reopen a user-supplied path.
    with open(path,"rb",buffering=0) as source:
        info=os.fstat(source.fileno())
        check(os.path.samestat(prior,info) and info.st_uid==uid and stat.S_ISREG(info.st_mode) and not info.st_nlink and info.st_size==int(size))
        last=None
        def progress(label,n):
            nonlocal last
            if last!=(label,n):
                try:os.write(1,f"{label}\t{n}\n".encode())
                except OSError:pass  # Losing a progress listener must not interrupt a write.
                last=label,n
        return write_usb(source,info.st_size,digest,name,identity,progress)


if __name__=="__main__":
    try:sys.exit(main(*sys.argv[1:]))
    except (OSError,ValueError,KeyError,TypeError,subprocess.SubprocessError):sys.exit(20)
