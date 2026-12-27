"""An unprivileged comparison only. Never sync pacman's database, fetch packages or run an installer."""
import os
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile
import time

from host.core import safety

MIRROR = "https://fastly.mirror.pkgbuild.com"
LOCAL = Path("/var/lib/pacman/local")
INTERVAL = 12*3600
ENV = {"LC_ALL":"C", "PATH":"/usr/bin"}


def compare(root, stopped):
    enabled = safety.output(["/usr/bin/pacman-conf","--repo-list"],env=ENV,timeout=4).decode().splitlines()
    repos = [r for r in ("core","extra","multilib") if r in enabled]
    if not repos or set(enabled).intersection({"core-testing","extra-testing","multilib-testing","core-staging","extra-staging","multilib-staging"}):
        raise ValueError
    sync = root/"sync"
    sync.mkdir(exist_ok=True)
    if not (root/"local").is_symlink():
        (root/"local").symlink_to(LOCAL)
    config = root/"pacman.conf"
    config.write_text("[options]\nArchitecture = x86_64\nSigLevel = Required TrustedOnly DatabaseOptional\n"+
                      "".join(f"[{r}]\n" for r in repos))
    for repo in repos:
        if stopped():
            raise InterruptedError
        db = sync/(repo+".db")
        tmp = sync/"download"
        # No curlrc, redirects or fallback to configured third-party mirrors. Revalidate the RAM cache.
        cmd = ["/usr/bin/curl","-q","--proto","=https","--silent","--fail","--max-time","35","--connect-timeout","8",
               "--max-filesize","33554432","--remote-time","--output",str(tmp),"--write-out","%{http_code}"]
        if db.is_file():
            cmd += ["--time-cond",str(db)]
        code = safety.output(cmd+[f"{MIRROR}/{repo}/os/x86_64/{repo}.db"],env=ENV,timeout=38,limit=8)
        if code == b"304" and db.is_file():
            continue
        if code != b"200" or not 0 < tmp.stat().st_size <= 33554432:
            raise ValueError
        os.replace(tmp,db)
    if LOCAL.parent.joinpath("db.lck").exists():
        raise ValueError
    # pacman -Qu returns 1 with no output for an empty set as well as on a query error.
    args = ["/usr/bin/pacman","--dbpath",str(root),"--config",str(config),"--color","never","-Qu"]
    result = subprocess.run(args,env=ENV,timeout=12,stdin=subprocess.DEVNULL,capture_output=True)
    if result.stderr or len(result.stdout)>1048576 or result.returncode not in (0,1) or result.returncode and result.stdout:
        raise ValueError
    text = result.stdout.decode()
    rows = []
    for line in text.splitlines():
        match = re.fullmatch(r"([a-zA-Z0-9@+_.-]{1,128}) ([-A-Za-z0-9+_.:~@]{1,96}) -> ([-A-Za-z0-9+_.:~@]{1,96})",line)
        if not match:
            raise ValueError
        rows.append(match.groups())
    return rows


def monitor(folder, stop):
    if stop.wait(8):
        return
    with tempfile.TemporaryDirectory(dir="/dev/shm", prefix="pacific-arch-") as tmp:
        due = 0
        stamp = None
        while not stop.is_set():
            try:
                installed = LOCAL.stat().st_mtime_ns
                if (LOCAL.parent/"db.lck").exists():
                    stamp=None
                    raise ValueError
                if time.monotonic()>=due or installed!=stamp:
                    stamp = installed
                    rows = compare(Path(tmp),stop.is_set)
                    if LOCAL.stat().st_mtime_ns!=stamp or (LOCAL.parent/"db.lck").exists():
                        raise ValueError
                    result = dict(total=len(rows),items=rows[:128])
                    due = time.monotonic()+INTERVAL
                else:
                    stop.wait(60)
                    continue
            except (OSError, ValueError, subprocess.SubprocessError):
                result = dict(total=-1,items=[])
                due = time.monotonic()+1800
            if stop.is_set():
                break
            pending = folder/"Arch.next"
            pending.write_bytes(plistlib.dumps(dict(version=1,checked=int(time.time()),**result),fmt=plistlib.FMT_BINARY))
            os.replace(pending,folder/"Arch.plist")
            stop.wait(60)
