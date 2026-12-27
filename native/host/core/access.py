#!/usr/bin/python3 -I
"""Machine policy. An account's desktop settings never confer authority."""
import grp
import os
from pathlib import Path
import pwd
import stat
import subprocess
import sys
import tempfile

LEVELS = ("High","Medium","Off")
THEMES = ("WhiteSur","McMojave-circle","Tela-circle")
ICON_POLICY = Path("/etc/pacific-icon-theme.conf")
ICON_ACTIONS = tuple("icons-"+name for name in THEMES)
HELPER = Path("/usr/lib/pacific-native/pacific-access")
POLICY = Path("/etc/pacific-access.conf")
ACTIONS = Path("/usr/share/polkit-1/actions/local.pacific.access.policy")


def admin(uid=None):
    uid = os.getuid() if uid is None else uid
    if uid == 0:
        return True
    if not 0 < uid < 4294967295:
        return False
    try:
        user = pwd.getpwuid(uid)
        return grp.getgrnam("wheel").gr_gid in os.getgrouplist(user.pw_name,user.pw_gid)
    except (KeyError,OSError,OverflowError,ValueError):
        return False


def trusted(info):
    return stat.S_ISREG(info.st_mode) and info.st_uid==0 and not info.st_mode & 0o022 and info.st_nlink==1


def _read(path,choices):
    try:
        fd=os.open(path,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK|os.O_CLOEXEC)
        with os.fdopen(fd,"rb") as stream:
            if trusted(os.fstat(fd)):
                value=stream.read(32)
                for name in choices:
                    if value==(name+"\n").encode():
                        return name
    except OSError:
        pass
    return choices[0]


def level():
    return _read(POLICY,LEVELS)


def icon_theme():
    return _read(ICON_POLICY,THEMES)


def available():
    try:
        return trusted(HELPER.lstat()) and os.access(HELPER,os.X_OK) and trusted(ACTIONS.lstat())
    except OSError:
        return False


def change(value):
    return value in LEVELS and _request(value) and level()==value


def change_icons(theme):
    return theme in THEMES and _request("icons-"+theme) and icon_theme()==theme


def _request(value):
    if value not in LEVELS+ICON_ACTIONS or not admin() or os.getenv("PACIFIC_TEST")=="1" or not available():
        return False
    env={"PATH":"/usr/bin","LC_ALL":"C.UTF-8"}
    command=["/usr/bin/pkexec","--disable-internal-agent",str(HELPER),value]
    # The independent Native login has no GTK authentication agent. On its host
    # compositor, let pkexec handle its own terminal conversation. Never read a
    # password through Swift, the settings channel, or our process.
    if os.getenv("PACIFIC_NATIVE_SEAT")=="1":
        env.update({k:os.environ[k] for k in ("HOME","XDG_RUNTIME_DIR","WAYLAND_DISPLAY") if k in os.environ})
        command=["/usr/bin/foot","--config=/dev/null","--title=Pacific Administrator Approval",
                 "/usr/bin/pkexec",str(HELPER),value]
    try:
        result=subprocess.run(command,stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,
                              stderr=subprocess.DEVNULL,env=env,cwd="/",timeout=100)
        return result.returncode==0
    except (OSError,subprocess.SubprocessError):
        return False


def write_policy(value):
    if value in LEVELS:
        path=POLICY
    elif value in ICON_ACTIONS:
        path,value=ICON_POLICY,value.removeprefix("icons-")
    else:
        raise ValueError
    with tempfile.NamedTemporaryFile(dir=path.parent,delete=False) as handle:
        try:
            handle.write((value+"\n").encode())
            handle.flush()
            os.fchmod(handle.fileno(),0o644)
            os.fsync(handle.fileno())
            os.replace(handle.name,path)
        finally:
            Path(handle.name).unlink(missing_ok=True)


def main(args):
    if os.geteuid()!=0 or Path(__file__)!=HELPER or not available() or len(args)!=1 or args[0] not in LEVELS+ICON_ACTIONS:
        return 1
    uid=os.getenv("PKEXEC_UID","")
    if not uid.isdecimal() or len(uid)>10 or not admin(int(uid)):
        return 1
    write_policy(args[0])
    return 0


if __name__=="__main__":
    sys.exit(main(sys.argv[1:]))
