"""Exercise the real bootctl ordering and the additive installer on a disposable tree."""
from pathlib import Path
import os
import shutil
import subprocess as sp
import sys
import tempfile
sys.path.insert(0,str(Path(__file__).resolve().parent))
import workstation as w

def reject(f):
    try:f()
    except ValueError:return
    raise AssertionError("Unsafe change accepted")

def layout(root,parts):
    import uuid
    part,volume=str(uuid.uuid4()),str(uuid.uuid4())
    source=f"/dev/nvme0n1p2 ext4 {part} {volume}"
    configs={"arch.conf.cfg":("root=UUID="+volume+" rw").encode()}
    binding=w.root_binding(configs,source)
    assert binding==f" nautica.arch={part},{volume}"
    for trial in (source.replace("nvme0n1p2","sda1"),source.replace("ext4","vfat"),source.replace(volume,part),source.replace(part,"x")):
        reject(lambda:w.root_binding(configs,trial))
    for name,options in w.picker_configs(w.entries(binding)).items():
        assert binding.encode() in options and options.startswith(("initrd=\\"+w.FOLDER+"\\").encode())
        assert (b"nautica.boot=plain" in options)==(name=="console.cfg")
    conf=root/"loader/entries"
    conf.mkdir(parents=True)
    for name in ("vmlinuz-linux","vmlinuz-linux-lts","initramfs-linux.img","initramfs-linux-lts.img"):
        (root/name).write_bytes(b"placeholder")
    for name,title in zip(w.ARCH,["Arch Linux","Arch Linux (safe)","Arch Linux (LTS)"]):
        suffix="-lts" if name=="arch-lts.conf" else ""
        extra="nomodeset systemd.unit=multi-user.target " if name=="arch-safe.conf" else ""
        (conf/name).write_text(f"title {title}\nlinux /vmlinuz-linux{suffix}\ninitrd /initramfs-linux{suffix}.img\n"
                              f"options root=UUID=EXAMPLE rw {extra}console=ttyS0,115200 loglevel=7 panic=1 -- stable\n")
    config=root/"loader/loader.conf"
    config.write_text("default arch.conf\ntimeout 8\n")
    # Simulate only the persistent EFI preferences. bootctl still parses the resulting menu.
    initial=("missing.conf","8")
    state=list(initial)
    def set_option(option,value):
        state[int(option=="set-timeout")]=value
        selected=state[0] if state[0]!=initial[0] else w.ARCH[0]
        config.write_text(f"default {selected}\ntimeout {state[1]}\n")
    def apply(action,inspect=w.menu,setter=set_option):
        return w.apply(root,parts,action,lambda:tuple(state),setter,inspect)
    def snapshot():
        return {str(p.relative_to(root)):p.read_bytes() if p.is_file() else None for p in root.rglob("*")}
    safe=conf/"arch-safe.conf"
    original=safe.read_bytes()
    safe.write_bytes(original.replace(b"nomodeset",b"nomodeset;echo"))
    reject(lambda:apply("install"))
    safe.write_bytes(original)
    old=snapshot()
    target=root/w.FOLDER
    target.mkdir()
    reject(lambda:apply("install"))
    target.rmdir()
    clash=conf/next(iter(w.entries()))
    clash.write_text("title Taken\nlinux /linux\n")
    reject(lambda:apply("install"))
    assert clash.read_text().startswith("title Taken")
    clash.unlink()
    def changed(folder):
        ids,selected=w.menu(folder)
        return ids+(["unexpected"] if target.exists() else []),selected
    reject(lambda:apply("install",changed))
    assert snapshot()==old and tuple(state)==initial
    def interrupted(option,value):
        if option=="set-timeout":raise ValueError("Simulated timeout write failure")
        set_option(option,value)
    reject(lambda:apply("install",setter=interrupted))
    assert snapshot()==old and tuple(state)==initial
    installed=apply("install")
    assert installed[:7]==[*w.entries(),*w.ARCH] and tuple(state)==w.NEW
    reject(lambda:apply("install"))
    clash.write_bytes(w.entries()[clash.name]+b"# modified\n")
    reject(lambda:apply("remove"))
    assert clash.read_text().endswith("# modified\n")
    clash.write_bytes(w.entries()[clash.name])
    assert not list(target.glob("arch*.cfg"))
    for bad in [b"options root=evil\n",b"unknown field\n",b"#"+b"x"*4096,b"#\x00"]:
        safe.write_bytes(original+bad)
        reject(lambda:apply("remove"))
        assert tuple(state)==w.NEW and target.is_dir()
    changed_options=original.replace(b"nomodeset",b"nomodeset loglevel=3")
    safe.write_bytes(changed_options)
    assert b"loglevel=3" in w.arch_configs(root)["arch-safe.conf.cfg"]
    apply("remove")
    assert safe.read_bytes()==changed_options
    safe.write_bytes(original)
    assert snapshot()==old and tuple(state)==initial
    for group in w.PREVIOUS:
        for rank,name in enumerate(group):
            (conf/name).write_text(f"title Original\nsort-key 00-nautica\nversion {len(group)-rank}\nlinux /vmlinuz-linux\n")
        state[:]=[group[0],"0"]
        config.write_text("default "+group[0]+"\ntimeout 0\n")
        prior=snapshot()
        before=list(state)
        def reject_default(option,value):
            set_option(option,value)
            if value==w.NEW[0]:raise ValueError("Interrupted after writing default")
        reject(lambda:apply("install",setter=reject_default))
        assert snapshot()==prior and state==before
        expected=[*w.entries(),*group,*w.ARCH]
        assert apply("install")[:len(expected)]==expected
        apply("remove")
        assert snapshot()==prior and state==before
        (conf/group[-1]).unlink()
        reject(lambda:apply("install"))
        for name in group[:-1]:(conf/name).unlink()
    state[:]=initial
    config.write_text("default missing.conf\ntimeout 8\n")
    assert apply("install")[:7]==installed[:7]
    print("Install, removal, collision, rollback and stale default passed")

def rehearse(src,preview,out):
    expected=w.checked(src,w.BLOB)
    blob=(src/w.BLOB).read_bytes()
    reject(lambda:w.unpack(blob[:-1],expected))
    reject(lambda:w.unpack(blob[:-1],w.digest(blob[:-1])))
    parts=w.unpack(blob,expected)
    w.checked(preview,w.IMAGE)
    out.mkdir(mode=0o700)
    os.environ.update(SYSTEMD_RELAX_ESP_CHECKS="1",SYSTEMD_RELAX_XBOOTLDR_CHECKS="1")
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        root=Path(tmp)
        layout(root,parts)
        disk=out/w.IMAGE
        shutil.copyfile(preview/w.IMAGE,disk)
        fat=str(disk)+"@@1M"
        sp.run(["mdeltree","-i",fat,"::/loader"],check=True)
        sp.run(["mdel","-i",fat,*("::/"+n for n in w.FILES)],check=True)
        assert (root/"loader/loader.conf").read_text()==f"default {w.NEW[0]}\ntimeout 0\n"
        for folder in Path("/usr/lib/modules").iterdir():
            if not (folder/"pkgbase").is_file():continue
            name=(folder/"pkgbase").read_text().strip()
            if name in ("linux","linux-lts"):shutil.copyfile(folder/"vmlinuz",root/("vmlinuz-"+name))
        probe=Path(__file__).resolve().parents[2]/"native/tests/boot/init.c"
        sp.run(["cc","-Wall","-Wextra","-Werror","-Os","-static",probe,"-o",root/"init"],check=True)
        for folder in ("sys","vars"):(root/folder).mkdir()
        for name in ("initramfs-linux.img","initramfs-linux-lts.img"):
            with (root/name).open("wb") as f:
                sp.run(["cpio","--quiet","--owner=0:0","-o","-H","newc"],input=b"sys\nvars\ninit\n",cwd=root,stdout=f,check=True)
        sp.run(["mcopy","-s","-i",fat,root/w.FOLDER,root/"loader",*root.glob("vmlinuz-*"),*root.glob("initramfs-*"),"::/"],check=True)
        disk.chmod(0o400)
        shutil.copyfile(Path(__file__).with_name("preview.py"),out/"preview.py")
        (out/"SHA256SUMS").write_text("".join(f"{w.digest(p.read_bytes())}  {p.name}\n" for p in (disk,out/"preview.py")))

if __name__=="__main__":
    assert os.geteuid()!=0
    os.umask(0o077)
    rehearse(*map(Path,sys.argv[1:]))
