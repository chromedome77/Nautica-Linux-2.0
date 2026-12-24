"""Assemble an account-local CLI runtime from installed Linux ELF programs."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

# Keep this tree out of NativeVolume, the desktop package and all guests.
BINUTILS = "addr2line ar as c++filt elfedit gprof ld nm objcopy objdump ranlib readelf size strings strip"
NETWORK = "curl getent git ip openssl ping scp sftp ssh ssh-keygen ss"
SHELL = ("bash cat chmod cp cut date diff dirname du env find grep head id less ls mkdir mktemp mv "
         "patch printf pwd realpath rg rm sed sort tail tar tee touch tr uname uniq wc which xargs")
AGENTS = ("codex", "codex-code-mode-host", "codex-responses-api-proxy", "claude")
CA = Path("/etc/ssl/certs/ca-certificates.crt")


def prefix(home):
    return home/".local/lib/pacific-native/runtime"


def libraries(files):
    # Inspect ELF metadata without executing the user's CLI or its dependencies.
    pending = list(files)
    result = {}
    names = ["ld-linux-x86-64.so.2", "libnss_dns.so.2", "libnss_files.so.2", "libresolv.so.2"]
    while pending:
        output = subprocess.check_output(["/usr/bin/readelf", "-d", *pending],
                                         env={"LC_ALL": "C", "PATH": "/usr/bin"}, text=True)
        names.extend(re.findall(r"\(NEEDED\).*?\[([^\]]+)\]", output))
        pending = []
        for soname in names:
            if soname in result:
                continue
            if not re.fullmatch(r"[A-Za-z0-9_.+-]+", soname):
                raise ValueError("Invalid library name")
            path = Path("/usr/lib")/soname
            if not path.is_file():
                raise FileNotFoundError(str(path))
            result[soname] = path
            pending.append(path)
        names = []
    return result


def build(home):
    target = prefix(home)
    target.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    sources = {}
    for name in (BINUTILS+" "+NETWORK+" "+SHELL).split()+list(AGENTS):
        source = Path("/usr/bin")/name
        if name in AGENTS and not source.is_file():
            source = home/".local/bin"/name
        if not source.is_file() or not os.access(source, os.X_OK):
            continue
        with source.open("rb") as binary:
            if binary.read(4) == b"\x7fELF":
                sources["bin/"+name] = source
    for name in ("git-remote-http", "git-upload-pack", "git-receive-pack", "git-upload-archive"):
        source = Path("/usr/lib/git-core")/name
        if source.is_file():
            sources["git-core/"+name] = source
    for name in ("bash", "git", "curl", "ld", "as", "readelf"):
        if "bin/"+name not in sources:
            raise FileNotFoundError("/usr/bin/"+name)
    libs = libraries(sources.values())
    sources.update({"lib/"+name: src for name, src in libs.items()})
    sources["etc/ca-bundle.crt"] = CA
    sources["share/terminfo/x/xterm-256color"] = Path("/usr/share/terminfo/x/xterm-256color")
    stage = Path(tempfile.mkdtemp(prefix="runtime-", dir=target.parent))
    link = stage.with_name(stage.name+".next")
    try:
        for rel, src in sources.items():
            dest = stage/rel
            dest.parent.mkdir(exist_ok=True, parents=True)
            shutil.copyfile(src, dest)
            dest.chmod(0o700 if rel.startswith(("bin/", "git-core/")) else 0o600)
        (stage/"bin/sh").symlink_to("bash")
        (stage/"git-core/git-remote-https").symlink_to("git-remote-http")
        (stage/"manifest.json").write_text(json.dumps({
            "glibc": os.confstr("CS_GNU_LIBC_VERSION"), "files": sorted(sources)
        }, indent=2)+"\n")
        link.symlink_to(stage.name)
        os.replace(link, target)
    except BaseException:
        link.unlink(missing_ok=True)
        shutil.rmtree(stage)
        raise
    return stage


def environment(home):
    root = prefix(home).resolve(strict=True)
    if root.parent != prefix(home).parent.resolve() or root.stat().st_uid != os.getuid():
        raise PermissionError("Invalid Pacific runtime")
    if json.loads((root/"manifest.json").read_text())["glibc"] != os.confstr("CS_GNU_LIBC_VERSION"):
        raise OSError("Refresh the runtime after a libc upgrade")
    # A running shell stays on one snapshot even during a refresh.
    ca = str(root/"etc/ca-bundle.crt")
    return dict(PACIFIC_RUNTIME=str(root), PATH=f"{root}/bin:{home}/.local/bin:/usr/local/bin:/usr/bin",
                SHELL=str(root/"bin/bash"), LD_LIBRARY_PATH=str(root/"lib"),
                TERMINFO=str(root/"share/terminfo"), GIT_EXEC_PATH=str(root/"git-core"),
                SSL_CERT_FILE=ca, CURL_CA_BUNDLE=ca, GIT_SSL_CAINFO=ca)
