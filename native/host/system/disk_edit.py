#!/usr/bin/python3 -I
"""Shared inventory and policy. Pacific Admin runs a fixed, installed copy for one reviewed edit."""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys

MIB=1<<20
LINUX="0fc63daf-8483-4772-8e79-3d69d8477de4"
BASIC="ebd0a0a2-b9e5-4433-87c0-68b6b72699c7"
ROLES={"c12a7328":"EFI System","21686148":"BIOS boot","bc13c2ff":"Linux boot","4f68bce3":"Linux system",
       "de94bba4":"Windows recovery","e3c9e316":"Windows reserved","e6d6d379":"Linux LVM","0657fd6d":"Linux swap",
       "7c3457ef":"Apple APFS","48465300":"Apple HFS","426f6f74":"Apple boot","5265636f":"Recovery"}
FIELDS="NAME,TYPE,MAJ:MIN,SIZE,DISK-SEQ,MODEL,TRAN,RM,RO,LOG-SEC,PTTYPE,PTUUID,PARTN,PARTUUID,PARTTYPE,PARTFLAGS,PARTLABEL,START,FSTYPE,UUID,LABEL,MOUNTPOINTS"
ENV={"PATH":"/usr/bin","LC_ALL":"C.UTF-8"}
EDITS={"create","resize","move","rename","delete","format"}
MEDIA=("/media/","/run/media/","/mnt/")
SYSTEM="Startup disk • Changing this drive could prevent Nautica OS from starting."
OTHER="Possible operating system • Changes could destroy boot files or recovery data."
UNKNOWN="Unverified layout • This drive may contain another system or protected data."
BUSY="In use • Unmount every volume on this data disk before editing."
GUID=r"[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}"


def check(ok):
    if not ok:
        raise ValueError("Disk identity, layout or protection check failed.")


def read(*args):
    return subprocess.check_output(args,stdin=subprocess.DEVNULL,stderr=subprocess.DEVNULL,env=ENV,timeout=8)


def scan():
    rows=json.loads(read("/usr/bin/lsblk","-Jb","--properties-by","udev" if Path("/run/udev/data").is_dir() else "blkid","-o",FIELDS))["blockdevices"]
    return {d["name"]:d for d in rows if d["type"]=="disk" and d["size"] and
            re.fullmatch(r"(?:[svh]d[a-z]+|nvme\d+n\d+|mmcblk\d+|xvd[a-z]+)",d["name"])}


def parts(d):
    return sorted(d.get("children",[]),key=lambda p:p.get("start") or 0)


def mounts(p):
    return [m for m in p["mountpoints"] if m]


def role(p):
    return ROLES.get((p.get("parttype") or "").lower()[:8],"")


def identity(d):
    # Includes kernel disk sequence (also changes on reconnect), GUIDs, geometry and mounts.
    return hashlib.sha256(json.dumps(d,sort_keys=True).encode()).hexdigest()


def node(name,number):
    return name+("p" if name[-1].isdigit() else "")+str(number)


def protection(d):
    ps=parts(d)
    def family(x):
        yield x
        for child in x.get("children",[]):yield from family(child)
    members=list(family(d))
    locations=[m for p in members for m in mounts(p)]
    if any(m in ("/","/boot","/efi","/boot/efi","/usr","/home","/var") for m in locations):return SYSTEM
    if any(role(p) or p.get("partflags") not in (None,"","0x0") or
           p.get("fstype") in ("ntfs","vfat","BitLocker","apfs","swap","crypto_LUKS","LVM2_member","linux_raid_member") or
           re.search(r"boot|windows|recover|system|root|efi|rescue|linux|ubuntu|macos|nautica",str(p.get("partlabel") or "")+" "+str(p.get("label") or ""),re.I)
           for p in members):return OTHER
    if any(p.get("ro") is not False for p in members):return "Read-only device • Writing is disabled."
    if any(not m.startswith(MEDIA) for m in locations):return UNKNOWN
    if (d.get("pttype")!="gpt" or d.get("log-sec")!=512 or not d.get("disk-seq") or d.get("fstype")
        or not re.fullmatch(GUID,d.get("ptuuid") or "") or len(ps)>128 or d["size"]<66*MIB):return UNKNOWN
    end=MIB
    seen=set()
    for p in ps:
        n=p.get("partn")
        if (p["type"]!="part" or not n or not 1<=n<=128 or n in seen or p.get("children")
            or p["name"]!=node(d["name"],n) or p.get("parttype") not in (LINUX,BASIC)
            or not re.fullmatch(GUID,p.get("partuuid") or "") or p.get("fstype") not in (None,"ext4","exfat")
            or not p.get("start") or p["start"]*512<end or p["start"]%2048 or not p["size"] or p["size"]%MIB):return UNKNOWN
        end=p["start"]*512+p["size"]
        seen.add(n)
    if end>d["size"]-33*512:return UNKNOWN
    return BUSY if locations else ""


def gaps(d):
    start=1
    for p in parts(d):
        at=p["start"]//2048
        if at>start:yield start,at-start
        start=at+p["size"]//MIB
    last=(d["size"]-33*512)//MIB
    if last>start:yield start,last-start


def plan(d,action,number,value):
    check(not protection(d) and action in EDITS)
    if action in ("create","resize","move"):check(re.fullmatch("[0-9]{1,13}",value))
    if action=="create":
        check(any(start==number and 64<=int(value)<=size for start,size in gaps(d)))
        return None
    p=next((p for p in parts(d) if p["partn"]==number),None)
    check(p)
    if action=="delete":check(value=="erase")
    if action=="rename":check(re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9 _.-]{0,34}",value))
    if action=="format":check(value in ("ext4","exfat"))
    if action in ("move","resize"):
        start=p["start"]//2048
        size=p["size"]//MIB
        free=dict(gaps(d))
        if action=="resize":
            check(p.get("fstype") in (None,"ext4") and 64<=int(value)<=size+free.get(start+size,0) and int(value)!=size)
        else:
            before=next((a for a,b in free.items() if a+b==start),start)
            check(before<=int(value)<=start+free.get(start+size,0) and int(value)!=start)
    return p


def probe(d):
    disk="/dev/"+d["name"]
    table=json.loads(read("/usr/bin/sfdisk","--json",disk))["partitiontable"]
    check(table["label"]=="gpt" and table["id"].lower()==d["ptuuid"] and table["sectorsize"]==512
          and table["unit"]=="sectors" and table["firstlba"]<=2048 and table["lastlba"]>=d["size"]//512-34)
    entries={p["node"]:p for p in table.get("partitions",[])}
    check(len(entries)==len(parts(d)))
    for p in parts(d):
        path="/dev/"+p["name"]
        entry=entries[path]
        check(entry["start"]==p["start"] and entry["size"]*512==p["size"] and not entry.get("attrs")
              and entry["type"].lower()==p["parttype"] and entry["uuid"].lower()==p["partuuid"]
              and (entry.get("name") or "")==(p.get("partlabel") or ""))
        # Never trust a cached udev description when authorizing a write.
        signatures=json.loads(read("/usr/bin/wipefs","--no-act","--json","--output","TYPE,UUID",path))["signatures"]
        # A standard exFAT boot sector ends in 55 AA, also reported as DOS by libblkid.
        if p["fstype"]=="exfat" and len(signatures)==2 and signatures[1]["type"]=="dos":
            with open(path,"rb") as f:
                f.seek(446)
                check(f.read(64)==bytes(64))
            signatures.pop()
        check([(x["type"],x.get("uuid")) for x in signatures]==([(p["fstype"],p["uuid"])] if p["fstype"] else []))
        if p["fstype"]=="ext4":
            listing=read("/usr/bin/debugfs","-R","ls -p /",path)
            names={line.split(b"/")[5] for line in listing.splitlines() if line.count(b"/")>=6}
            check({b".",b".."}<=names and not names.intersection({b"etc",b"boot",b"usr",b"EFI",b"vmlinuz",b"grub",b"loader",b"bin"}))


def available(d):
    # BLKGETDISKSEQ binds even a reused device number to this attachment. O_EXCL
    # also catches mounts in other namespaces that lsblk cannot see.
    fd=os.open("/dev/"+d["name"],os.O_RDONLY|os.O_EXCL|os.O_NOFOLLOW)
    try:
        seq=fcntl.ioctl(fd,0x80081280,bytes(8))
        check(int.from_bytes(seq,sys.byteorder)==d["disk-seq"])
        mbr=os.pread(fd,512,0)
        check(len(mbr)==512 and not any(mbr[:440]) and mbr[446]==0 and mbr[450]==0xee and not any(mbr[462:510]))
    finally:
        os.close(fd)


def execute(d,action,number,value):
    p=plan(d,action,number,value)
    disk="/dev/"+d["name"]
    volume="/dev/"+p["name"] if p else None
    def run(*args,data=b""):
        # No time limit on a write. A partial edit must never be retried automatically.
        available(d)
        subprocess.run(args,input=data,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,env=ENV,check=True)
    def table(*args,line=""):
        run("/usr/bin/sfdisk","--wipe","never","--wipe-partitions","never",*args,disk,data=(line+"\n").encode())
    if action=="create":
        table("--append",line=f"start={number*2048},size={int(value)*2048},type={LINUX}")
    elif action=="delete":
        run("/usr/bin/sfdisk","--delete",disk,str(number))
    elif action=="rename":
        run("/usr/bin/sfdisk","--part-label",disk,str(number),value)
    elif action=="format":
        run("/usr/bin/mkfs."+value,volume)
    elif action=="move":
        table("-N",str(number),"--move-data","--move-use-fsync",line=f"start={int(value)*2048},size={p['size']//512}")
    else:
        size=int(value)
        shrink=size*MIB<p["size"]
        if p["fstype"]:
            run("/usr/bin/e2fsck","-fn",volume)
            run("/usr/bin/e2fsck","-fp",volume)
            if shrink:
                run("/usr/bin/resize2fs",volume,f"{size}M")
                info=read("/usr/bin/dumpe2fs","-h",volume)
                fields=dict(re.findall(rb"^(Block count|Block size):\s+(\d+)$",info,re.M))
                check(0<int(fields[b"Block count"])*int(fields[b"Block size"])<=size*MIB)
        table("-N",str(number),line=f"start={p['start']},size={size*2048}")
        if p["fstype"] and not shrink:
            check(int(Path("/sys/class/block",p["name"],"size").read_text())==size*2048)
            run("/usr/bin/resize2fs",volume,f"{size}M")


def apply(name,digest,action,part,value):
    d=scan()[name]
    check(identity(d)==digest)
    plan(d,action,int(part),value)
    with open("/dev/"+name,"rb",buffering=0) as device:
        fcntl.flock(device,fcntl.LOCK_EX|fcntl.LOCK_NB)
        info=os.fstat(device.fileno())
        check(stat.S_ISBLK(info.st_mode) and f"{os.major(info.st_rdev)}:{os.minor(info.st_rdev)}"==d["maj:min"])
        available(d)
        probe(d)
        check(identity(scan()[name])==digest)
        try:
            execute(d,action,int(part),value)
            os.fsync(device.fileno())
        except (OSError,ValueError,KeyError,subprocess.SubprocessError):
            return 21
    return 0


if __name__=="__main__":
    try:
        check(os.geteuid()==0 and len(sys.argv)==6)
        sys.exit(apply(*sys.argv[1:]))
    except subprocess.CalledProcessError:
        sys.exit(21)
    except (OSError,ValueError,TypeError,KeyError,subprocess.SubprocessError):
        sys.exit(20)
