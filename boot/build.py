"""Assemble a private QEMU desktop with a separate LTS boot archive and writable guest disk."""
import argparse
import gzip
import hashlib
import json
import secrets
from pathlib import Path
import os
import plistlib
import re
import shutil
import subprocess as sp
import tempfile
import sys
sys.path.insert(0,str(Path(__file__).resolve().parent))
import brand

HERE=Path(__file__).resolve().parent
ENV={"PATH":"/usr/bin","LC_ALL":"C"}


def copy(source, target):
    target.parent.mkdir(parents=True,exist_ok=True)
    if source.is_dir():
        shutil.copytree(source,target,symlinks=True)
    else:
        shutil.copyfile(source,target)
        target.chmod(source.stat().st_mode & 0o755)


def write(root,name,data):
    target=root/name
    target.parent.mkdir(parents=True,exist_ok=True)
    target.write_text(data)


def closure(root, programs, bundle=None):
    libraries={}
    for program in programs:
        result=sp.check_output(["ldd",program],env=ENV,text=True)
        for line in result.splitlines():
            if "not found" in line:
                raise ValueError(line)
            match=re.match(r"\s*(?:(\S+) => )?(/\S+) \(",line)
            if match:
                name,path=match.groups()
                path=Path(path).resolve(strict=True)
                if bundle and path.is_relative_to(bundle):
                    continue
                if not path.is_relative_to("/usr/lib"):
                    raise ValueError(path)
                libraries[Path(name or path.name).name]=path
    for name,path in libraries.items():
        copy(path,root/"usr/lib"/name)
    return sorted(libraries)


def theme(root):
    # Only TCSS color variables. Resolve them once so the VT needs no interpreter.
    colors={}
    for line in (HERE/"console.tcss").read_text().splitlines():
        name,value=re.fullmatch(r"\$([a-z-]+):\s*#([0-9A-Fa-f]{6});",line).groups()
        colors[name]=value
    slots={0:"background",4:"selection",6:"secondary",7:"foreground",12:"accent",14:"highlight",15:"selected-text"}
    write(root,"etc/console.palette","".join(f"\x1b]P{i:X}{colors[name]}" for i,name in slots.items()))
    pairs={"background":colors["background"],"foreground":colors["foreground"]}
    for i,name in slots.items():
        pairs[("regular" if i<8 else "bright")+str(i%8)]=colors[name]
    write(root,"etc/foot.ini","[colors-dark]\n"+"".join(f"{k}={v}\n" for k,v in pairs.items()))


def assemble(root,archive,release,code,*,hardware=False,startup=False):
    for directory in ("proc","sys","dev","tmp","run","etc","var","home","system","rescue","usr/bin","usr/lib"):
        (root/directory).mkdir(parents=True,exist_ok=True)
    for name,target in (("lib","usr/lib"),("lib64","usr/lib"),("bin","usr/bin"),("sbin","usr/bin")):
        (root/name).symlink_to(target)
    theme(root)
    if not startup:
        native=Path("usr/lib/pacific-native")
        parts=["PacificNative","Info.plist","icons","windowserver/labwc","labwc/rc.xml",
               "share/themes/PacificNativeDark","LumenOS-Wallpaper-Dark.png"]
        if hardware:parts.append("Pacific.png")
        sp.run(["bsdtar","-xf",archive,"--no-same-owner",*(native/p for p in parts)],cwd=root,check=True)
        app=root/native
        meta=plistlib.loads((app/"Info.plist").read_bytes())
        if meta["CFBundleShortVersionString"]+"-"+meta["CFBundleVersion"]!=release:
            raise ValueError("Native metadata and archive differ")
        views={v["Identifier"]:v for v in meta["PacificViews"]}
        ids=("files","textedit","math","stickies","about")
        if hardware:ids+=("settings","preview","pictures")
        write(root,"etc/views","".join(f'{i}\t{views[i]["DisplayName"]}\t{views[i]["Icon"]}\n' for i in ids))
    write(root,"etc/passwd","root:x:0:0::/:/nonexistent\nnautica:x:1000:1000::/home/nautica:/nonexistent\n")
    write(root,"etc/group","root:x:0:\nnautica:x:1000:\n")
    write(root,"etc/fonts/fonts.conf",'<fontconfig><dir>/usr/share/fonts</dir><cachedir prefix="xdg">fontconfig</cachedir></fontconfig>')
    write(root,"etc/udev/rules.d/60-vm.rules",'SUBSYSTEM=="input", IMPORT{builtin}="input_id", TAG+="seat"\nSUBSYSTEM=="drm", TAG+="seat"\n')
    assets=("usr/lib/locale/C.utf8","usr/share/X11/xkb","usr/share/X11/locale/en_US.UTF-8/Compose","usr/share/X11/locale/compose.dir",
                 "usr/share/icons/Pacific/cursors","usr/share/libinput","usr/share/fonts/inter/Inter.ttc",
                 "usr/share/glvnd/egl_vendor.d/50_mesa.json")
    if startup:assets=("usr/lib/locale/C.utf8","usr/share/fonts/inter/Inter.ttc")
    for path in assets:
        copy(Path("/")/path,root/path)
    if not startup:write(root,"etc/pam.d/nautica","auth required pam_unix.so\naccount required pam_unix.so\n")
    hashed="!" if startup else sp.check_output(["openssl","passwd","-6","-stdin"],input=code+"\n",text=True,env=ENV).strip()
    write(root,"etc/shadow",f"root:!:::::::\nnautica:{hashed}:::::::\n")
    (root/"etc/shadow").chmod(0o600)
    copy(Path("/usr/lib/initcpio/busybox"),root/"usr/bin/busybox")
    for name in "sh ls cat ps uname dmesg free df grep less sha256sum ip sleep rm sync mv cp head tail clear mkdir date".split():
        (root/"usr/bin"/name).symlink_to("busybox")
    programs=["usr/bin/"+p for p in ("seatd","bwrap","udevadm","unix_chkpwd","setfont")]
    programs+=["usr/lib/security/pam_unix.so","usr/lib/libkmod.so.2","usr/lib/libEGL_mesa.so.0","usr/lib/dri/swrast_dri.so"]
    if startup:
        programs=["usr/lib/libkmod.so.2","usr/lib/security/pam_unix.so","usr/lib/security/pam_succeed_if.so"]
        programs+=["usr/bin/"+name for name in """setfont kmod unix_chkpwd bash id whoami lsblk blkid findmnt mount umount
                    fdisk fsck e2fsck find xargs tr top journalctl lspci lsusb""".split()]
        for name in """awk basename chgrp chmod chown chroot cut dd dirname du env gzip hexdump install
                       kill killall ln mktemp mountpoint paste pgrep pidof printf pwd readlink realpath rmdir
                       sed seq sort stat strings tar tee touch tree uniq uptime vi wc which xxd xz""".split():
            (root/"usr/bin"/name).symlink_to("busybox")
        for name in ("lsmod","modinfo"):(root/"usr/bin"/name).symlink_to("kmod")
        (root/"usr/bin/fsck.ext4").symlink_to("e2fsck")
        (root/"etc/mtab").symlink_to("/proc/self/mounts")
        for name in ("usr/share/terminfo/l/linux","usr/share/hwdata/pci.ids","usr/share/hwdata/usb.ids"):
            copy(Path("/")/name,root/name)
        for name in ("mnt","root"):(root/name).mkdir(mode=0o700)
        write(root,"etc/pam.d/nautica-repair","auth required pam_unix.so\naccount required pam_unix.so\naccount required pam_succeed_if.so quiet user ingroup wheel\n")
    for path in programs:
        copy(Path("/")/path,root/path)
    if not startup:
        (root/"usr/lib/systemd").mkdir()
        for name,link in [("usr/share/fonts/TTF","/rescue/usr/share/fonts/TTF"),("usr/share/terminfo","/rescue/usr/share/terminfo"),
                          ("etc/ssl","/rescue/etc/ssl"),("usr/lib/cef","/rescue/usr/lib")]:
            (root/name).symlink_to(link)
        (root/"usr/lib/systemd/systemd-udevd").symlink_to("../../bin/udevadm")
    sp.run(["c++","-std=c++20","-Os","-Wall","-Wextra","-Werror","-fstack-protector-strong","-D_FORTIFY_SOURCE=3",
            "-fPIE","-pie","-Wl,-z,relro,-z,now",*(["-DNAUTICA_HARDWARE"] if hardware else []),*(["-DNAUTICA_RAM_DESK"] if startup else []),"-I/usr/include/libdrm",HERE/"init.cpp","-o",root/"init","-ldrm","-lseccomp","-lpam","-lpam_misc",*(["-lblkid"] if startup else [])],env=ENV,check=True)
    sp.run(["c++","-std=c++20","-Os","-Wall","-Wextra","-Werror","-fstack-protector-strong","-D_FORTIFY_SOURCE=3",
            "-fPIE","-pie","-Wl,-z,relro,-z,now",HERE/"menu.cpp","-o",root/"usr/bin/nautica-console","-lcairo"],env=ENV,check=True)
    (root/"usr/bin/nano").symlink_to("nautica-console")
    if not startup:copy(HERE/"tools/reader",root/"usr/bin/reader")
    with gzip.open("/usr/share/kbd/consolefonts/LatGrkCyr-12x22.psfu.gz") as f:
        (root/"etc/console.psfu").write_bytes(f.read())
    if (Path("/usr/share/fonts/TTF/JetBrainsMono-Medium.ttf")).exists():
        with tempfile.TemporaryDirectory() as tmp:
            tool=Path(tmp)/"mono"
            sp.run(["c++","-std=c++20","-Wall","-Wextra","-Werror","-I/usr/include/freetype2",HERE/"mono.cpp","-lfreetype","-o",tool],env=ENV,check=True)
            (root/"etc/nautica.psfu").write_bytes(sp.check_output([tool],env=ENV))
            copy(Path("/usr/share/licenses/ttf-jetbrains-mono/LICENSE"),root/"etc/nautica-font.LICENSE")
    if not hardware:
        sp.run(["c++","-std=c++20","-Os","-Wall","-Wextra","-Werror","-fstack-protector-strong","-D_FORTIFY_SOURCE=3",
                "-fPIE","-pie","-Wl,-z,relro,-z,now",HERE/"fetch_image.cpp","-o",root/"usr/bin/fetch-image","-lcurl","-lcrypto"],env=ENV,check=True)
        copy(Path("/etc/ssl/certs/ca-certificates.crt").resolve(),root/"etc/nautica-ca.crt")
        closure(root,[root/"usr/bin/fetch-image"])
    if startup:
        (root/"usr/bin/modprobe").symlink_to("kmod")
        return closure(root,[root/"init",root/"usr/bin/nautica-console",root/"usr/bin/busybox",*(root/p for p in programs)])
    brand.install(root)
    return closure(root,[root/"init",root/"usr/bin/nautica-console",root/"usr/bin/busybox",app/"PacificNative",app/"windowserver/labwc",*(root/p for p in programs)])


def build(args):
    os.umask(0o022)
    if os.geteuid()==0:
        raise ValueError("Use an ordinary account")
    out=args.output.resolve()
    out.mkdir(mode=0o700)
    record=json.loads((args.workspace/"Desktop/nautica.json").read_text())["packages"]["pacific-native"]
    version=record["version"]
    archive=(args.workspace/"Packages"/f"pacific-native-{version}-x86_64.pkg.tar.zst").resolve(strict=True)
    with archive.open("rb") as f:
        if hashlib.file_digest(f,"sha256").hexdigest()!=record["sha256"]:
            raise ValueError("Native checksum mismatch")
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        root=Path(tmp)
        code=secrets.token_hex(8)
        write(out,"guest-code",code+"\n")
        (out/"guest-code").chmod(0o600)
        libs=assemble(root,archive,version,code)
        with tempfile.TemporaryDirectory(dir=out) as disk:
            tree=Path(disk)
            (tree/"Work").mkdir(mode=0o700)
            write(tree,".format","nautica-v1\n")
            for path in ("windowserver/labwc","labwc/rc.xml","PacificNative"):
                copy(root/"usr/lib/pacific-native"/path,tree/Path(path).name)
            with (out/"system.raw").open("xb") as f:
                f.truncate(3<<30)
            sp.run(["mkfs.ext4","-q","-F","-L","NAUTICA-TEST","-E","root_owner=0:0","-d",tree,out/"system.raw"],env=ENV,check=True)
            changes="".join("set_inode_field /"+n+" uid 0\nset_inode_field /"+n+" gid 0\n" for n in ("labwc","rc.xml","PacificNative",".format"))
            changes+="set_inode_field /Work uid 1000\nset_inode_field /Work gid 1000\n"
            sp.run(["debugfs","-w","-f","-",out/"system.raw"],input=changes,text=True,check=True,stdout=sp.DEVNULL)
        release=(args.kernel/"include/config/kernel.release").read_text().strip()
        if release not in ("7.3.11-nautica","7.3.11-nautica-shoal","7.3.11-nautica-shoal-usb"):
            raise ValueError("Use the Nautica VM kernel build directory")
        kernels={"linux":release}
        copy(args.kernel/"arch/x86/boot/bzImage",out/"linux")
        copy(args.kernel/".config",out/"linux.config")
        def pack(name,keep=None):
            files=sorted(p.relative_to(root).as_posix() for p in root.rglob("*"))
            if keep:files=list(filter(keep,files))
            with (out/name).open("xb") as f:
                sp.run(["cpio","--quiet","--owner=0:0","-o","-H","newc","-0"],input=("\0".join(files)+"\0").encode(),cwd=root,stdout=f,check=True)
            return len(files)
        shoal=release in ("7.3.11-nautica-shoal","7.3.11-nautica-shoal-usb")
        if shoal != bool(args.shoal):
            raise ValueError("Pair the Shoal kernel with --shoal PATH_TO_SHELL")
        if shoal:
            shell=root/"usr/bin/shoal"
            copy(args.shoal.resolve(strict=True),shell)
            if not sp.check_output([shell,"--version"],env=ENV).startswith(b"Shoal "):
                raise ValueError("Expected the locally built Shoal shell")
            libs=sorted(set(libs)|set(closure(root,[shell])))
            copy(Path("/usr/share/terminfo/l/linux"),root/"etc/terminfo/l/linux")
            (root/"usr/bin/kill").symlink_to("busybox")
        count=pack("initrd")
        if shoal:
            shell.unlink()  # Recovery keeps its own shell, even if Shoal fails.
            (root/"usr/bin/kill").unlink()
        for folder in Path("/usr/lib/modules").iterdir():
            if not (folder/"pkgbase").is_file() or not (folder/"vmlinuz").is_file():
                continue
            pkg=(folder/"pkgbase").read_text().strip()
            if shoal and pkg=="linux":
                pkg="current"
            elif pkg!="linux-lts":
                continue
            if pkg in kernels:
                raise ValueError("Ambiguous kernel "+pkg)
            kernels[pkg]=folder.name
            copy(folder/"vmlinuz",out/pkg)
            for driver in ("bochs","psmouse","virtio_net","uinput","usb_storage"):
                modules=sp.check_output(["modprobe","-S",folder.name,"--show-depends",driver],env=ENV,text=True)
                for n,row in enumerate(modules.splitlines()):
                    if row.startswith("builtin "):
                        continue
                    if not row.startswith("insmod "):
                        raise ValueError(row)
                    with (root/f"{driver}-{folder.name}-{n}.ko").open("xb") as module:
                        sp.run(["zstd","-dc",row.split()[1]],stdout=module,check=True)
            pack("current-initrd" if pkg=="current" else "recovery-initrd")
            if pkg=="linux-lts":
                # The three repair references are data. No compositor, browser or desktop dependencies run here.
                paths=["init","usr/bin/fetch-image","usr/bin/nautica-console","usr/bin/busybox","usr/bin/setfont","usr/bin/unix_chkpwd",
                       "usr/lib/security/pam_unix.so","usr/lib/libkmod.so.2"]
                needed={"usr/lib/"+name for name in closure(root,[root/p for p in paths])}
                needed.update(paths+["usr/bin/reader"]+["usr/lib/pacific-native/"+p for p in ("windowserver/labwc","labwc/rc.xml","PacificNative")])
                def compact(p):
                    if (root/p).is_symlink():return not p.endswith("udevd")
                    return ((root/p).is_dir() or p in needed or p.endswith(".ko") or
                            p.startswith(("usr/lib/locale/","usr/share/fonts/")) or
                            (p.startswith("etc/") and not p.startswith("etc/nautica/")))
                pack("small",compact)
                sp.run(["zstd","-q","-3","--rm",out/"small","-o",out/"desk-initrd"],check=True)
            for module in root.glob("*.ko"): module.unlink()
        if len(kernels)!=(3 if shoal else 2):
            raise ValueError("Missing distribution kernel or LTS backup")
        manifest=dict(native=version,kernels=kernels,libraries=libs,files=count,bytes=(out/"initrd").stat().st_size)
        manifest["digests"]={}
        for name in [*kernels,"initrd","recovery-initrd","desk-initrd"]+(["current-initrd"] if shoal else []):
            with (out/name).open("rb") as f:
                manifest["digests"][name]=hashlib.file_digest(f,"sha256").hexdigest()
        write(out,"inventory.json",json.dumps(manifest,indent=2)+"\n")
        print(version,kernels,len(libs),"dependencies",manifest["bytes"],"bytes")


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("output",type=Path)
    p.add_argument("--kernel",type=Path,required=True)
    p.add_argument("--workspace",type=Path,default=Path.home()/"Projects/NauticaOS")
    p.add_argument("--shoal",type=Path)
    build(p.parse_args())
