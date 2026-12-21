#!/usr/bin/python3 -I
"""Build a Native-only offline distribution from signed Arch package cache entries."""
from concurrent.futures import ThreadPoolExecutor
import hashlib
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
CACHE = Path("/var/cache/pacman/pkg")
KEYRING = Path("/usr/share/pacman/keyrings/archlinux.gpg")


def digest(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f,"sha256").hexdigest()


def resolve(directory, names):
    lines = subprocess.check_output(["pacman","-Sp","--noconfirm","--config",directory/"local.conf",
        "--dbpath",directory,"--print-format","%n %v %f %h",*sorted(set(names))],text=True)
    result = {}
    for line in lines.splitlines():
        name, version, filename, sha = line.split()
        if re.match(r"^(gtk[234]|libadwaita|qt[456]-|nix$|gnustep|pacific-|cocoa|argon$|nvidia|lib32-)",name):
            raise ValueError("Unexpected provider "+name)
        if Path(filename).name!=filename or not re.fullmatch(r"[a-f0-9]{64}",sha):
            raise ValueError("Unexpected archive metadata")
        result[name] = version,filename,sha
    return result


def build(package, target):
    identity = subprocess.check_output(["pacman","-Qp",package],text=True).split()
    if len(identity)!=2 or identity[0]!="pacific-native" or not re.fullmatch(r"[0-9.-]+",identity[1]):
        raise ValueError("Expected a Native package")
    info = subprocess.check_output(["bsdtar","-xOf",package,".PKGINFO"],text=True)
    deps = [row[9:] for row in info.splitlines() if row.startswith("depend = ")]
    version = identity[1]
    with tempfile.TemporaryDirectory() as folder:
        work = Path(folder)
        for sub in ("local","sync","keys"):
            (work/sub).mkdir(mode=0o700)
        for name in ("core.db","extra.db"):
            shutil.copyfile(Path("/var/lib/pacman/sync")/name,work/"sync"/name)
        (work/"local.conf").write_text("[options]\nArchitecture = auto\nSigLevel = Required DatabaseOptional\n[core]\n[extra]\n")
        primary = deps+["base","mesa","ttf-liberation","sudo","wlr-randr","wayland-utils","desktop-file-utils",
                        "python-dbus","xorg-xwayland","diffutils","patch"]
        minimal = resolve(work,primary)
        complete = resolve(work,primary+["ffmpeg","libpulse","pipewire-jack","pipewire-pulse","wireplumber",
                                         "networkmanager","bluez","ufw","pacman-contrib","arch-audit","libnotify"])
        if not minimal.items()<=complete.items():
            raise ValueError("The two profiles selected different providers")
        ring = work/"keys/arch.gpg"
        if KEYRING.read_bytes().startswith(b"-----BEGIN"):
            subprocess.run(["gpg","--no-options","--homedir",work/"keys","--batch","--dearmor",
                            "--output",ring,KEYRING],check=True)
        else:
            shutil.copyfile(KEYRING,ring)
        base = work/("Pacific-Native-"+version)
        packages = base/"packages"
        packages.mkdir(parents=True)

        def stage(name):
            v,filename,sha = complete[name]
            source = CACHE/filename
            destination = packages/filename
            shutil.copyfile(source,destination)
            shutil.copyfile(str(source)+".sig",str(destination)+".sig")
            if digest(destination)!=sha:
                raise ValueError("Archive checksum failed for "+name)
            subprocess.run(["gpgv","--homedir",work/"keys","--keyring",ring,str(destination)+".sig",destination],
                           check=True,stderr=subprocess.PIPE)
            return ("minimal" if name in minimal else "extras",name,v,"packages/"+filename)

        with ThreadPoolExecutor(max_workers=6) as pool:
            records = list(pool.map(stage, sorted(complete)))
        native = packages/f"pacific-native-{version}-x86_64.pkg.tar.zst"
        shutil.copyfile(package,native)
        records.append(("release",identity[0],version,"packages/"+native.name))
        (base/"packages.tsv").write_text("".join("\t".join(row)+"\n" for row in records))
        shutil.copyfile(HERE/"Native-offline.txt",base/"README.txt")
        sums = base/"SHA256SUMS"
        inputs = sorted(f for f in base.rglob("*") if f.is_file())
        sums.write_text("".join(digest(f)+"  "+f.relative_to(base).as_posix()+"\n" for f in inputs))
        script = base/"Install.sh"
        script.write_text((HERE/"native-install.in").read_text().replace("@MANIFEST@",digest(sums)))
        script.chmod(0o755)
        subprocess.run([script,"verify"],check=True)
        target.parent.mkdir(parents=True,exist_ok=True)
        with zipfile.ZipFile(target,"w",compression=zipfile.ZIP_STORED) as archive:
            for f in sorted(base.rglob("*")):
                if f.is_file():
                    archive.write(f,f.relative_to(work))
        checksum = digest(target)
        Path(str(target)+".sha256").write_text(f"{checksum}  {target.name}\n")
        print(len(complete),"signed Arch archives and one local Pacific-Native package")
        print(target,checksum)


if __name__=="__main__":
    if len(sys.argv)!=3:
        sys.exit("Usage: native-offline.py ARCH_NATIVE_PACKAGE OUTPUT.zip")
    build(Path(sys.argv[1]).resolve(strict=True),Path(sys.argv[2]).absolute())
