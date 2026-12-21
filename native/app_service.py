"""Opt-in account applications. Never grant this broker to a guest."""
from dataclasses import dataclass
import fcntl
import hashlib
import os
from pathlib import Path
import plistlib
import pwd
import re
import secrets
import shlex
import stat
import subprocess
import tempfile
import time
from types import MappingProxyType

from isolation import HERE, display, stop
from registry import REGISTRY, executable
from safety import bounded_file, audit


@dataclass(frozen=True)
class Profile:
    name: str
    program: str
    x11: bool = False
    swift: bool = False


# Independent of desktop files, MIME associations, autostart and portal commands.
PROFILES = MappingProxyType({
    "steam": Profile("Steam", "/usr/bin/steam", True),
    "blender": Profile("Blender", "/usr/bin/blender"),
    "mpv": Profile("mpv", "/usr/bin/mpv"),
    "browser": Profile("Pacific Browser", "/usr/lib/pacific-browser/PacificBrowser", swift=True),
    "citrix": Profile("Citrix Desk", "Citrix Desk.app/Contents/Linux/Citrix Desk", True, True),
})


def trusted(path):
    path = Path(path)
    if not path.is_relative_to("/usr") or ".." in path.parts:
        raise PermissionError
    owner = Path("/usr").stat().st_uid
    if owner not in (0, 65534) or owner == os.geteuid():
        raise PermissionError
    for parent in (path, *path.parents):
        if parent == Path("/"):
            break
        info = parent.lstat()
        if info.st_uid != owner or info.st_mode & 0o022 or stat.S_ISLNK(info.st_mode):
            raise PermissionError
    if not stat.S_ISREG(path.stat().st_mode) or not os.access(path, os.X_OK):
        raise PermissionError
    return str(path)


def available(home, identifier):
    profile = PROFILES[identifier]
    if profile.x11:
        trusted("/usr/bin/Xwayland")
    if identifier == "citrix":
        path = home/"Applications"/profile.program
        for part in (path, *path.parents):
            if part == home:
                break
            info = part.lstat()
            if stat.S_ISLNK(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o022:
                raise PermissionError
        if not stat.S_ISREG(path.stat().st_mode) or not os.access(path, os.X_OK):
            raise PermissionError
        return path
    if identifier == "steam":
        trusted("/usr/lib/steam/bin_steam.sh")
    return Path(trusted(profile.program))


def bundle(home, destination=None):
    """Pin all code and resources at consent. Launch only a matching private copy."""
    root = home/"Applications/Citrix Desk.app"
    digest = hashlib.sha256()
    budget = 192*1024*1024
    count = 0

    def visit(directory):
        nonlocal count, budget
        with os.scandir(directory) as entries:
            for entry in entries:
                count += 1
                if count > 512:
                    raise ValueError
                path = Path(entry.path)
                key = path.relative_to(root)
                info = entry.stat(follow_symlinks=False)
                if len(key.parts)>12 or info.st_uid != os.getuid() or info.st_mode & 0o022:
                    raise PermissionError
                if stat.S_ISDIR(info.st_mode):
                    yield from visit(path)
                elif stat.S_ISREG(info.st_mode):
                    yield key
                else:
                    raise PermissionError

    for key in sorted(visit(root)):
        data = bounded_file(root/key, min(budget, 64*1024*1024))
        budget -= len(data)
        digest.update(os.fsencode(key)+b"\0"+len(data).to_bytes(8,"big")+data)
        if destination:
            target = destination/"Citrix Desk.app"/key
            target.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
            with target.open("xb") as fp:
                fp.write(data)
            target.chmod(0o700 if key == Path("Contents/Linux/Citrix Desk") else 0o600)
    return digest.hexdigest()


class Policy:
    def __init__(self, home):
        self.directory = home/".config/pacific-native"
        self.path = self.directory/"AppExceptions.plist"

    def check(self):
        info = self.directory.lstat()
        if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
            raise PermissionError

    def read(self):
        try:
            self.check()
            info = self.path.lstat()
            if info.st_uid != os.getuid() or info.st_mode & 0o077 or info.st_nlink != 1:
                raise PermissionError
            doc = plistlib.loads(bounded_file(self.path,8192),fmt=plistlib.FMT_BINARY)
        except FileNotFoundError:
            return {}
        if not isinstance(doc,dict) or doc.get("Version") != 1 or not isinstance(doc.get("Allowed"),dict):
            raise ValueError
        for key,value in doc["Allowed"].items():
            if key not in PROFILES or not isinstance(value,str):
                raise ValueError
            if key=="citrix":
                if not re.fullmatch("[0-9a-f]{64}",value):
                    raise ValueError
            elif value != PROFILES[key].program:
                raise ValueError
        return doc["Allowed"]

    def set(self, identifier, grant):
        self.directory.mkdir(mode=0o700,parents=True,exist_ok=True)
        self.check()
        fd = os.open(self.directory,os.O_DIRECTORY|os.O_NOFOLLOW|os.O_CLOEXEC)
        try:
            fcntl.flock(fd,fcntl.LOCK_EX|fcntl.LOCK_NB)
            allowed = self.read()
            if grant is None:
                allowed.pop(identifier,None)
            else:
                allowed[identifier] = grant
            data = plistlib.dumps({"Version":1,"Allowed":allowed},fmt=plistlib.FMT_BINARY)
            with tempfile.NamedTemporaryFile(dir=self.directory,delete=False) as tmp:
                tmp.write(data)
                tmp.flush()
                os.fsync(tmp.fileno())
            os.replace(tmp.name,self.path)
            os.fsync(fd)
        finally:
            os.close(fd)


def command(identifier, program, runtime, home):
    profile = PROFILES[identifier]
    user = pwd.getpwuid(os.getuid()).pw_name
    # labwc -S starts a single session client in its own Wayland display. The
    # compositor gets no host bus. Its client gets a bus without activation.
    args = [executable(REGISTRY["dbus"]), "--config-file="+str(HERE/"guest.conf"), "--", str(program)]
    if identifier=="mpv":
        args.append("--player-operation-mode=pseudo-gui")
    parent = [executable(REGISTRY["labwc"]),"-C",str(HERE/"labwc"),
              "-t","Pacific Exception · "+profile.name,"-S",shlex.join(args)]
    user_runtime = "/run/user/"+str(os.getuid())
    env = dict(PATH="/usr/bin",HOME=str(home),USER=user,LOGNAME=user,LANG="C.UTF-8",
               XDG_RUNTIME_DIR=str(runtime), XDG_SESSION_TYPE="wayland",
               XDG_CURRENT_DESKTOP="PacificException", WLR_BACKENDS="wayland",
               WLR_WL_OUTPUTS="1", WAYLAND_DISPLAY=display(),
               WLR_XWAYLAND="/usr/bin/Xwayland" if profile.x11 else "/usr/bin/false",
               PIPEWIRE_RUNTIME_DIR=user_runtime,PULSE_SERVER="unix:"+user_runtime+"/pulse/native")
    return parent, env


class Controller:
    def __init__(self):
        self.home = Path.home()
        self.policy = Policy(self.home)
        self.children = {}
        self.ticket = None
        self.next_launch = 0

    def timeout(self):
        return 2 if self.children else None

    def reap(self):
        for key,(child,folder) in list(self.children.items()):
            if child.poll() is not None:
                del self.children[key]
                folder.cleanup()

    def close(self):
        # Only the private compositors we started. Never signal services by name.
        self.ticket = None
        for child,folder in self.children.values():
            if child.poll() is None:
                stop(child)
            folder.cleanup()
        self.children.clear()

    def launch(self, key, stopped):
        if os.getenv("PACIFIC_TEST")=="1" or os.geteuid()==0 or time.monotonic()<self.next_launch:
            raise PermissionError
        if key in self.children:
            return "running"
        self.next_launch = time.monotonic()+3
        allowed = self.policy.read()
        if key not in allowed:
            raise PermissionError
        program = available(self.home,key)
        folder = tempfile.TemporaryDirectory(prefix="pacific-app-",dir=os.environ["XDG_RUNTIME_DIR"])
        try:
            runtime = Path(folder.name)
            if key=="citrix":
                if allowed[key] != bundle(self.home, runtime):
                    return "changed"
                program = runtime/PROFILES[key].program
            args,env = command(key,program,runtime,self.home)
            if stopped() or self.policy.read().get(key) != allowed[key]:
                raise PermissionError
            child = subprocess.Popen(args,cwd=runtime,env=env,stdin=subprocess.DEVNULL,
                                     stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,start_new_session=True)
            self.children[key] = child,folder
            audit("exception_started")
            return "started"
        finally:
            if key not in self.children:
                folder.cleanup()

    def status(self, result, nonce=""):
        allowed = self.policy.read()
        rows = [result+"\t"+nonce]
        for key,profile in PROFILES.items():
            try:
                available(self.home,key)
                state = "yes" if key in allowed else "no"
            except OSError:
                state = "missing-allowed" if key in allowed else "missing"
            rows.append("\t".join((key,profile.name,state,"Swift" if profile.swift else "Linux")))
        return "\n".join(rows)+"\n"

    def handle(self, packet, stopped):
        self.reap()
        if packet==b"timeout":
            return None
        ticket,self.ticket = self.ticket,None
        try:
            if packet==b"list":
                return self.status("refresh")
            fields = packet.decode("ascii").split(" ")
            if len(fields) not in (2,3) or fields[1] not in PROFILES or stopped():
                raise PermissionError
            verb,key = fields[:2]
            if verb=="revoke" and len(fields)==2:
                self.policy.set(key,None)
                audit("exception_disabled")
                return self.status("revoked")
            if verb in ("allow","open") and len(fields)==2:
                available(self.home,key)
                if (key in self.policy.read()) != (verb=="open"):
                    raise PermissionError
                nonce = secrets.token_hex(16)
                self.ticket = (key,verb,nonce,time.monotonic()+45)
                return self.status(verb,nonce)
            if (verb!="confirm" or len(fields)!=3 or not ticket or key!=ticket[0]
                    or time.monotonic()>ticket[3] or fields[2]!=ticket[2]):
                raise PermissionError
            if ticket[1]=="allow":
                program = available(self.home,key)
                grant = bundle(self.home) if key=="citrix" else str(program)
                if stopped():
                    raise PermissionError
                self.policy.set(key,grant)
                audit("exception_enabled")
                return self.status("allowed")
            return self.status(self.launch(key,stopped))
        except (OSError, ValueError, plistlib.InvalidFileException):
            audit("launch_denied")
            try:
                return self.status("denied")
            except (OSError, ValueError, plistlib.InvalidFileException):
                return "error\n"
