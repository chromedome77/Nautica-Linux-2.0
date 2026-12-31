#!/usr/bin/python3 -IB
"""Add or remove a private recovery kit on the current workstation's systemd-boot ESP."""
from pathlib import Path
import fcntl
import hashlib
import json
import os
import re
import shutil
import struct
import subprocess as sp
import sys
import tempfile

HERE=Path(__file__).resolve().parent
FOLDER="nautica-startup-1.4.2"
FILES=("linux","linux-lts","initrd","recovery-initrd")
MAX=128<<20
BLOB="workstation.bin"
IMAGE="Nautica-Startup-x64.img"
NEW=("nautica-142-menu.conf","0")
OLD=["nautica-"+key+".conf" for key in ("menu","startup","desk","console")]
V12=[name.replace("nautica-","nautica-12-") for name in OLD]
V121=[name.replace("nautica-","nautica-121-") for name in OLD]
V13=[name.replace("nautica-","nautica-13-") for name in OLD]
V14=[name.replace("nautica-","nautica-14-") for name in OLD]
PREVIOUS=()
for group in (OLD,V12,V121,V13,V14):
    PREVIOUS+=tuple(group+older for older in ([],*PREVIOUS))
ARCH=("arch.conf","arch-safe.conf","arch-lts.conf")

def require(ok,message):
    if not ok:raise ValueError(message)

def digest(data):
    return hashlib.sha256(data).hexdigest()

def entries(binding=""):
    result={NEW[0]:f"title Nautica OS 1.4.2   (graphical menu)\nsort-key 00-nautica\nversion 24\nefi /{FOLDER}/Nautica.efi\n".encode()}
    for version,key,title,mode in (("23","startup","Nautica Hardware tools 1.4.2","startup"),
                           ("22","desk","Nautica Recovery Desk 1.4.2 (LTS)","desk"),
                           ("21","console","Nautica Recovery console 1.4.2 (LTS)","desk nautica.boot=plain")):
        kernel,ram=("linux","initrd") if mode=="startup" else ("linux-lts","recovery-initrd")
        result[f"nautica-142-{key}.conf"]=(f"title {title}\nsort-key 00-nautica\nversion {version}\nlinux /{FOLDER}/{kernel}\ninitrd /{FOLDER}/{ram}\n"
            f"options console=tty0 console=ttyS0,115200 quiet loglevel=3 nautica.mode={mode}{binding}\n").encode()
    return result

def root_binding(configs,source):
    device,kind,part,volume=source.lower().split()
    require(kind=="ext4" and re.fullmatch(r"/dev/nvme[0-9]+n[0-9]+p[0-9]+",device) and
            all(re.fullmatch(r"[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}",v) for v in (part,volume)) and
            ("root=UUID="+volume).encode() in configs["arch.conf.cfg"].split(),
            "Cannot verify the installed Arch root against the regular boot entry")
    return f" nautica.arch={part},{volume}"

def picker_configs(files):
    result={}
    for key in ("startup","desk","console"):
        lines=files[f"nautica-142-{key}.conf"].splitlines()
        initrd,options=[line.split(b" ",1)[1] for line in lines[-2:]]
        result[key+".cfg"]=b"initrd="+initrd.replace(b"/",b"\\")+b" "+options
    return result

def arch_configs(root):
    result={}
    for name in ARCH:
        fields={}
        raw=(root/"loader/entries"/name).read_bytes()
        require(0<len(raw)<=4096 and re.fullmatch(rb"(?:[ -~\t]|\r?\n)+",raw),"Malformed Arch entry "+name)
        for line in raw.decode("ascii").splitlines():
            if not line.strip() or line.lstrip().startswith("#"):continue
            key,val=line.split(None,1)
            require(key in ("title","linux","initrd","options") and key not in fields,"Unsupported Arch entry "+name)
            fields[key]=val.strip()
        lts="-lts" if name=="arch-lts.conf" else ""
        require(fields.keys()>={"linux","initrd","options"},"Incomplete Arch entry "+name)
        kernel,ram=fields["linux"],fields["initrd"]
        require(kernel=="/vmlinuz-linux"+lts and ram=="/initramfs-linux"+lts+".img","Unexpected Arch paths")
        for f in (kernel,ram):
            path=root/f[1:]
            require(path.is_file() and path.stat().st_size>0 and not path.is_symlink(),"Missing Arch boot file")
        args=fields["options"].split()
        require("root=" not in args and sum(a.startswith("root=") for a in args)==1 and
                all(re.fullmatch(r"[a-zA-Z0-9_.,=:/+@%-]+",a) for a in args),"Unsupported Arch command line")
        options=("initrd=\\"+ram[1:]+" "+" ".join(args)).encode("ascii")
        require(len(options)<=2048 and not any(a.startswith("initrd=") for a in args),"Unsupported initrd or command length")
        result[name+".cfg"]=options
    return result

def checked(folder,name):
    expected={p:h for h,p in (s.split("  ",1) for s in (folder/"SHA256SUMS").read_text().splitlines())}
    with (folder/name).open("rb") as f:
        require(hashlib.file_digest(f,"sha256").hexdigest()==expected[name],"Checksum failed for "+name)
    return expected[name]

def prepare(out,preview,efi):
    require(os.geteuid()!=0,"Prepare the files as an ordinary user")
    out.mkdir(mode=0o700)
    checked(preview,"inventory.json")
    spec=json.loads((preview/"inventory.json").read_bytes())
    require(checked(preview,IMAGE)==spec["image"],"Image does not match inventory")
    parts=[]
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        for name in FILES:
            path=Path(tmp)/name
            sp.run(["mcopy","-i",str(preview/IMAGE)+"@@1M","::/"+name,path],check=True)
            data=path.read_bytes()
            require({"bytes":len(data),"sha256":digest(data)}==spec["files"][name],"Wrong file "+name)
            parts.append(data)
    menu=efi.read_bytes()
    require(menu.startswith(b"MZ") and 0<len(menu)<(12<<20),"Invalid menu")
    parts.append(menu)
    blob=struct.pack("<5I",*map(len,parts))+b"".join(parts)
    require(len(blob)<=MAX,"Kit exceeds limit")
    copies={BLOB:blob,**{p:(HERE/p).read_bytes() for p in ("workstation.py","workstation.md")}}
    for name,data in copies.items():
        with (out/name).open("xb") as dest:dest.write(data)
    (out/"workstation.py").chmod(0o700)
    with (out/"SHA256SUMS").open("a") as record:
        for name,data in copies.items():record.write(f"{digest(data)}  {name}\n")

def unpack(data,expected):
    require(20<len(data)<=MAX and digest(data)==expected,"Invalid kit checksum")
    sizes=struct.unpack("<5I",data[:20])
    require(min(sizes)>0 and sum(sizes)==len(data)-20,"Invalid lengths")
    parts={}
    offset=20
    for name,size in zip((*FILES,"Nautica.efi"),sizes):
        parts[name]=memoryview(data)[offset:offset+size]
        offset+=size
    return parts

def variable(name):
    p,=Path("/sys/firmware/efi/efivars").glob(name+"-*")
    return p.read_bytes()[4:]

def value(name):
    return variable(name).decode("utf-16-le").rstrip("\0")

def settings():
    return value("LoaderEntryDefault"),value("LoaderConfigTimeout")

def set_option(option,param):
    sp.run(["/usr/bin/bootctl",option,param],check=True)

def live():
    for name in ("LoaderEntryOneShot","LoaderEntryPreferred","LoaderConfigTimeoutOneShot"):
        require(not any(Path("/sys/firmware/efi/efivars").glob(name+"-*")),"Existing boot override")
    fs,uuid,opts=sp.check_output(["/usr/bin/findmnt","-nr","-M","/boot","-o","FSTYPE,PARTUUID,OPTIONS"],text=True).split()
    require(fs=="vfat" and "rw" in opts.split(",") and uuid.lower()==value("LoaderDevicePartUUID").lower(),
            "Expected the mounted, writable EFI partition used for this boot")
    require(value("LoaderInfo").startswith("systemd-boot ") and value("LoaderEntrySelected") in ("arch.conf",NEW[0],V14[0],V13[0],V121[0],V12[0],OLD[0]),
            "Run from the regular Arch entry under systemd-boot")
    require(variable("SecureBoot")==b"\0","Unsigned kit requires Secure Boot already off")
    root=Path("/boot")
    lines=(root/"loader/loader.conf").read_text().splitlines()
    require(not any(line.split()[:2]==["default","@saved"] for line in lines),"Saved-entry mode could change startup")
    return root

def menu(root):
    extra=[] if root==Path("/boot") else ["--variables=no","--boot-path="+str(root)]
    rows=json.loads(sp.check_output(["/usr/bin/bootctl","--esp-path="+str(root),*extra,
                                     "--json=short","--no-pager","list"]))
    rows=[r for r in rows if r["type"]!="reported"]
    ids=[r["id"] for r in rows]
    selected=[r["id"] for r in rows if r.get("isDefault")] or ids[:1]
    require(len(selected)==1,"Ambiguous startup selection")
    return ids,selected[0]

def verify(path,data):
    require(path.is_file() and not path.is_symlink() and path.read_bytes()==data,"Read-back mismatch for "+path.name)

def originals(root):
    originals=[root/"loader/entries"/name for name in ARCH]
    if root==Path("/boot"):
        originals.extend([root/"loader/loader.conf",root/"EFI/BOOT/BOOTX64.EFI",
                          *(root/f for f in ("vmlinuz-linux","initramfs-linux.img","vmlinuz-linux-lts","initramfs-linux-lts.img"))])
    hashes={}
    for path in originals:
        with path.open("rb") as f:hashes[path]=hashlib.file_digest(f,"sha256").hexdigest()
    return hashes

def apply(root,parts,action,settings,set_option,inspect=menu):
    conf=root/"loader/entries"
    target=root/FOLDER
    require(conf.is_dir() and conf.resolve()==conf,"Unexpected entries directory")
    configs=arch_configs(root)
    binding=root_binding(configs,sp.check_output(["/usr/bin/findmnt","-nr","-M","/","-o","SOURCE,FSTYPE,PARTUUID,UUID"],
                                                text=True)) if root==Path("/boot") else ""
    files=entries(binding)
    before,default=inspect(root)
    keep=originals(root)
    current=settings()
    present=[i for i in before if i in files]
    parts={**parts,**picker_configs(files)}
    adding=action=="install"
    require(adding or action=="remove","Invalid action")
    saved=target/"previous.json"
    if adding:
        require(not present and not any(os.path.lexists(p) for p in (target,*(conf/k for k in files))),"Name already in use")
        require(shutil.disk_usage(root).free>sum(map(len,parts.values()))+(128<<20),"Insufficient ESP space")
        previous=current
        desired=NEW
    else:
        require(before[:4]==list(files) and default==NEW[0] and current==NEW,"Boot preferences changed")
        require(target.is_dir() and not target.is_symlink() and saved.is_file() and not saved.is_symlink() and
                set(p.name for p in target.iterdir())==set(parts)|{saved.name},"Unexpected recovery installation")
        previous=desired=tuple(json.loads(saved.read_bytes())["prior"])
    prior,seconds=previous
    prior_ids=before if adding else before[len(files):]
    legacy=[i for i in prior_ids if i in OLD or i in V12 or i in V121 or i in V13 or i in V14]
    require(not legacy or legacy in PREVIOUS,"Unexpected prior Nautica entries")
    original=[*legacy,*ARCH]
    require(prior_ids[:len(original)]==original and (not adding or default==original[0]),"Prior menu changed")
    if legacy:
        require((prior,seconds)==(legacy[0],"0"),"Unexpected prior Nautica settings")
    else:
        require(re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_.-]{0,240}\.conf",prior) and prior not in (*files,*OLD,*V12,*V121,*V13,*V14) and
                seconds.isdecimal() and 1<=int(seconds)<=60,"Unexpected prior boot settings")
    parts[saved.name]=json.dumps({"prior":previous,"sha256":digest(json.dumps(previous).encode())}).encode()
    paths={**{target/k:v for k,v in parts.items()},**{conf/k:v for k,v in files.items()}}
    if not adding:
        for path,data in paths.items():verify(path,data)
    with tempfile.TemporaryDirectory(dir=root,prefix=".nautica-") as tmp:
        work=Path(tmp)
        if adding:
            (work/FOLDER).mkdir()
            for path,data in paths.items():
                staged=work/path.relative_to(root) if path.parent==target else work/path.name
                with staged.open("xb") as out:
                    out.write(data)
                    out.flush()
                    os.fsync(out.fileno())
                verify(staged,data)
        moves=[(work/FOLDER,target)]+[(work/k,conf/k) for k in files]
        if not adding:moves=[(b,a) for a,b in reversed(moves)]
        completed=[]
        undo=[]
        def select():
            for option,old,new in zip(("set-default","set-timeout"),current,desired):
                if old!=new:
                    undo.append((option,old))
                    set_option(option,new)
            require(settings()==desired,"Boot preference read-back failed")
        try:
            require(settings()==current,"Boot preferences changed during staging")
            if not adding:select()
            for src,dest in moves:
                require(not os.path.lexists(dest),"Refusing to replace "+dest.name)
                src.rename(dest)
                completed.append((src,dest))
                syncdir(dest.parent)
                syncdir(src.parent)
            if adding:
                for path,data in paths.items():verify(path,data)
                select()
            require(originals(root)==keep,"Existing boot files changed")
            after,selected=inspect(root)
            require(after[:4]==list(files) and selected==NEW[0] if adding else selected==original[0],
                    "Wrong boot order or default")
            require([i for i in after if i not in files]==[i for i in before if i not in files] and
                    [i for i in after if i in files]==(list(files) if adding else []),"Unexpected boot menu change")
        except BaseException:
            try:
                for option,old in reversed(undo):
                    if settings()[int(option=="set-timeout")]!=old:set_option(option,old)
            finally:
                for src,dest in reversed(completed):
                    dest.rename(src)
                    syncdir(src.parent)
            raise
    syncdir(root)
    return after

def syncdir(folder):
    fd=os.open(folder,os.O_DIRECTORY|os.O_RDONLY)
    try:os.fsync(fd)
    finally:os.close(fd)

def main(args):
    os.umask(0o077)
    if os.geteuid()==0:
        require(len(args)==3 and args[0]=="--apply" and args[1] in ("install","remove"),"Use Pacific Admin")
        parts=unpack(sys.stdin.buffer.read(MAX+1),args[2])
        root=live()
        fd=os.open(root,os.O_DIRECTORY|os.O_RDONLY)
        try:
            fcntl.flock(fd,fcntl.LOCK_EX|fcntl.LOCK_NB)
            print("Verified menu:",*apply(root,parts,args[1],settings,set_option))
            print("Verified systemd-boot handoff:",settings()[1],"seconds")
            print("Verified original EFI loader, loader.conf, Arch kernels, initramfs files and entries unchanged")
            if args[1]=="install":print("Verified recovery files, graphical menu and Arch boot options")
        finally:os.close(fd)
    elif len(args)==4 and args[0]=="prepare":
        prepare(*[Path(arg).resolve() for arg in args[1:]])
    elif args[:1] in (["install"],["remove"]) and args[1:] in ([],["--askpass"]):
        checked(HERE,"workstation.py")
        expected=checked(HERE,BLOB)
        why=("Make the Nautica 1.4.2 drive picker the default. Keep automatic Arch startup, earlier menus and administrator repair access."
             if args[0]=="install" else "Restore previous boot selection and timer. Remove only this Nautica recovery kit.")
        broker=["/usr/bin/pacific-admin","--why",why]
        if args[1:]:
            os.environ["SUDO_ASKPASS"]="/usr/bin/pacific-askpass"
            broker=["/usr/bin/sudo","-A","--"]
        with (HERE/BLOB).open("rb") as src:
            return sp.run([*broker,Path(__file__).resolve(),"--apply",args[0],expected],stdin=src).returncode
    else:raise SystemExit("Usage: workstation.py prepare DIRECTORY PREVIEW NAUTICA.EFI | install | remove [--askpass]")

if __name__=="__main__":sys.exit(main(sys.argv[1:]))
