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
import threading
import time
from types import MappingProxyType

from isolation import HERE, display, stop
from registry import REGISTRY, executable
import shared_apps
from safety import bounded_file, audit


@dataclass(frozen=True)
class Profile:
    name: str
    program: str
    x11: bool = False
    swift: bool = False
    part: tuple = ()       # fixed arguments of Pacific's own Python apps
    needs: str = ""        # a module that this version of Pacific Shell must have
    bus: bool = False      # the account's session bus: passwords or cameras
    full: bool = False     # opens full screen, so that games see the display's own size
    tool: bool = False     # belongs into the Utilities folder

    @property
    def grant(self):
        return " ".join((self.program,*self.part))


HYBRID = "/usr/lib/pacific-shell/run.py"
# Exceptions that a native app has replaced. A saved approval for one means nothing any more.
RETIRED = frozenset(("hybrid-photoedit",))
APPS = "/usr/lib/pacific-shell/pacificapps/"
BOXED = frozenset(("steam",))
QUICK = 5       # seconds: an app that fails this soon is tried once more with X11


def hybrid(name, *part, module="", bus=False, tool=False):
    """A GTK app of Pacific Shell. It stays here until Native has a view of its own for it."""
    return Profile(name, HYBRID, part=part, needs=APPS+(module or part[0])+".py", bus=bus, tool=tool)


# Independent of desktop files, MIME associations, autostart and other requests.
PROFILES = MappingProxyType({
    "steam": Profile("Steam", "/usr/bin/steam", True, full=True),
    "blender": Profile("Blender", "/usr/bin/blender"),
    "mpv": Profile("mpv", "/usr/bin/mpv"),
    "browser": Profile("Pacific Browser", "/usr/lib/pacific-browser/PacificBrowser", swift=True),
    "citrix": Profile("Citrix Desk", "Citrix Desk.app/Contents/Linux/Citrix Desk", True, True),
    "hybrid-photos": hybrid("Photos", "pictures"),
    "hybrid-imagecapture": hybrid("Image Capture (GTK)", "imagecapture", bus=True),
    "hybrid-player": hybrid("Video Player", "player"),
    "hybrid-calculator": hybrid("Full Calculator", "calculator"),
    "hybrid-disks": hybrid("Disk Utility", "disks", tool=True),
    "hybrid-keychain": hybrid("Keychain Access", "keychain", bus=True, tool=True),
    "hybrid-console": hybrid("Console", "console", tool=True),
})


def trusted(path, program=True):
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
    if not stat.S_ISREG(path.stat().st_mode) or not os.access(path, os.X_OK if program else os.R_OK):
        raise PermissionError
    return str(path)


def interpreter():
    return trusted(os.path.realpath("/usr/bin/python3"))


def available(home, identifier, shared=None):
    if shared:
        if not os.access(shared.argv[0],os.X_OK):
            raise PermissionError
        return Path(shared.argv[0])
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
    if profile.part:
        interpreter()
        trusted(profile.needs, False)
        return Path(trusted(profile.program, False))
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
    file, limit = "AppExceptions.plist", 8192

    def __init__(self, home):
        self.directory = home/".config/pacific-native"
        self.path = self.directory/self.file

    def valid(self, key, value):
        if key not in PROFILES or not isinstance(value,str):
            return False
        return bool(re.fullmatch("[0-9a-f]{64}",value)) if key=="citrix" else value == PROFILES[key].grant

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
            doc = plistlib.loads(bounded_file(self.path,self.limit),fmt=plistlib.FMT_BINARY)
        except FileNotFoundError:
            return {}
        if not isinstance(doc,dict) or doc.get("Version") != 1 or not isinstance(doc.get("Allowed"),dict):
            raise ValueError
        allowed = {key:value for key,value in doc["Allowed"].items() if key not in RETIRED}
        for key,value in allowed.items():
            if not self.valid(key,value):
                raise ValueError
        return allowed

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


class SharedPolicy(Policy):
    """Hybrid's apps, by launcher name. In a file of its own, so that an older Native can still read the other one."""
    file, limit = "SharedApps.plist", 128*1024

    def valid(self, key, value):
        return len(key)<=200 and isinstance(value,str) and bool(re.fullmatch("[0-9a-f]{64}",value))


def title(profile):
    return "Pacific Exception · "+profile.name


def fill_screen(profile, env):
    """Best effort, on another desktop. A login of Native fills the screen already, and has no key to leave full screen."""
    if not profile.full or os.getenv("PACIFIC_NATIVE_SEAT")=="1":
        return False
    try:
        trusted("/usr/lib/pacific-shell/pacificshell/windows.py",False)
        args = [interpreter(),"-I",str(HERE/"fullscreen.py"),title(profile)]
    except OSError:
        return False
    env = {key:env[key] for key in ("PATH","HOME","LANG","XDG_RUNTIME_DIR","WAYLAND_DISPLAY")}
    def ask():
        try:
            subprocess.run(args,env=env,cwd="/",stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,
                           stderr=subprocess.DEVNULL,timeout=25)
        except (OSError,subprocess.SubprocessError):
            pass
    threading.Thread(target=ask,daemon=True).start()
    return True


def raise_window(names):
    """Best effort: the window of an app that is open comes in front of Native."""
    try:
        trusted("/usr/lib/pacific-shell/pacificshell/windows.py",False)
        args = [interpreter(),"-I",str(HERE/"fullscreen.py"),"raise",*names]
        env = dict(PATH="/usr/bin",HOME=str(Path.home()),LANG="C.UTF-8",XDG_RUNTIME_DIR=os.environ["XDG_RUNTIME_DIR"],WAYLAND_DISPLAY=display())
        subprocess.Popen(args,env=env,cwd="/",stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
    except OSError:
        pass


def needs_box(identifier, shared):
    """Apps for X11 get a window server of their own around them, because Native's has no X11. All others open directly."""
    return Path(shared.argv[0]).name in BOXED if shared else PROFILES[identifier].x11


def command(identifier, program, runtime, home, shared=None, boxed=None):
    profile = shared or PROFILES[identifier]
    boxed = needs_box(identifier,shared) if boxed is None else boxed
    user = pwd.getpwuid(os.getuid()).pw_name
    # labwc -S starts a single session client in its own Wayland display. The
    # compositor gets no host bus. Its client gets a bus without activation.
    user_runtime = "/run/user/"+str(os.getuid())
    start = [interpreter(),"-I",str(program),*profile.part] if profile.part else [str(program)]
    if shared:
        # The account's own bus, as in Hybrid: a browser that can't reach the saved keys would lose its sign-ins.
        start = [interpreter(),"-I","-B",str(HERE/"shared_apps.py"),"stay",shared.folder,*shared.argv]
    if shared or profile.bus:
        # Only the app gets this address, not the compositor around it.
        args = [trusted("/usr/bin/env"), "DBUS_SESSION_BUS_ADDRESS=unix:path="+user_runtime+"/bus", *start]
    else:
        args = [executable(REGISTRY["dbus"]), "--config-file="+str(HERE/"guest.conf"), "--", *start]
    if identifier=="mpv":
        args.append("--player-operation-mode=pseudo-gui")
    if not boxed:
        # The app's own window and nothing around it. It has the account's rights either way, as the question says.
        env = dict(PATH="/usr/bin",HOME=str(home),USER=user,LOGNAME=user,LANG="C.UTF-8",
                   XDG_RUNTIME_DIR=str(runtime),XDG_SESSION_TYPE="wayland",XDG_CURRENT_DESKTOP="PacificException",
                   XCURSOR_THEME="Pacific",XCURSOR_SIZE="24",WAYLAND_DISPLAY=display(),
                   PIPEWIRE_RUNTIME_DIR=user_runtime,PULSE_SERVER="unix:"+user_runtime+"/pulse/native")
        if shared:
            env.update(shared_apps.surroundings(home))
        return args, env
    parent = [executable(REGISTRY["labwc"]),"-C",str(HERE/"labwc"),
              "-t",title(profile),"-S",shlex.join(args)]
    env = dict(PATH="/usr/bin",HOME=str(home),USER=user,LOGNAME=user,LANG="C.UTF-8",
               XDG_RUNTIME_DIR=str(runtime), XDG_SESSION_TYPE="wayland",
               XDG_CURRENT_DESKTOP="PacificException", WLR_BACKENDS="wayland",
               WLR_WL_OUTPUTS="1", WAYLAND_DISPLAY=display(),
               WLR_XWAYLAND="/usr/bin/Xwayland" if profile.x11 else "/usr/bin/false",
               PIPEWIRE_RUNTIME_DIR=user_runtime,PULSE_SERVER="unix:"+user_runtime+"/pulse/native")
    if shared:
        env.update(shared_apps.surroundings(home))
    return parent, env


class Controller:
    def __init__(self):
        self.home = Path.home()
        self.policy = Policy(self.home)
        self.shared_policy = SharedPolicy(self.home)
        self.shared = {}
        self.icons = None
        self.children = {}
        self.started = {}       # when, and what starts it with X11 if it fails at once
        self.ticket = None
        self.next_launch = 0

    def open(self, folder):
        """The channel's folder, which Native reads."""
        self.icons = folder/"icons"
        self.icons.mkdir(mode=0o700)

    def look(self, icons=False):
        self.shared = shared_apps.scan(self.home,self.icons if icons else None)

    def allowed(self, key):
        """The approval that counts for this app as it is now, or None."""
        app = self.shared.get(key)
        if app:
            grant = self.shared_policy.read().get(app.launcher)
            return grant if grant == app.grant else None
        return self.policy.read().get(key)

    def timeout(self):
        return 2 if self.children else None

    def reap(self):
        """Whether the list of open apps has changed."""
        changed = False
        for key,(child,folder) in list(self.children.items()):
            if child.poll() is None:
                continue
            when,again = self.started.pop(key,(0,None))
            if child.returncode and again and time.monotonic()-when < QUICK:
                try:
                    self.children[key] = self.spawn(*again),folder
                    continue
                except OSError:
                    pass
            del self.children[key]
            folder.cleanup()
            changed = True
        return changed

    def spawn(self, args, env, cwd):
        return subprocess.Popen(args,cwd=cwd,env=env,stdin=subprocess.DEVNULL,
                                stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,start_new_session=True)

    def show(self, key):
        shared = self.shared.get(key)
        if key not in self.children:
            return "refresh"
        if shared:
            names = [shared.launcher,shared.name,Path(shared.argv[0]).name]
        else:
            profile = PROFILES[key]
            names = [profile.name,Path(profile.program).name,*("local.pacific."+p for p in profile.part)]
        raise_window([*names,title(shared or PROFILES[key])])
        return "shown"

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
            self.show(key)
            return "running"
        self.next_launch = time.monotonic()+3
        shared = self.shared.get(key)
        grant = self.allowed(key)
        if grant is None:
            raise PermissionError
        program = available(self.home,key,shared)
        folder = tempfile.TemporaryDirectory(prefix="pacific-app-",dir=os.environ["XDG_RUNTIME_DIR"])
        try:
            runtime = Path(folder.name)
            if key=="citrix":
                if grant != bundle(self.home, runtime):
                    return "changed"
                program = runtime/PROFILES[key].program
            args,env = command(key,program,runtime,self.home,shared)
            if stopped() or self.allowed(key) != grant:
                raise PermissionError
            self.children[key] = self.spawn(args,env,runtime),folder
            again = None if needs_box(key,shared) else (*command(key,program,runtime,self.home,shared,True),runtime)
            self.started[key] = time.monotonic(),again
            fill_screen(shared or PROFILES[key],env)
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
            rows.append("\t".join((key,profile.name,state,"Swift" if profile.swift else "Pacific" if profile.part else "Linux",
                                   str(int(key in self.children)),str(int(profile.tool)))))
        allowed = self.shared_policy.read()
        for key,app in self.shared.items():
            rows.append("\t".join((key,app.name,"yes" if allowed.get(app.launcher) == app.grant else "no","Hybrid Swift" if app.native else "Hybrid",
                                   str(int(key in self.children)),str(int(app.tool)))))
        return "\n".join(rows)+"\n"

    def handle(self, packet, stopped):
        changed = self.reap()
        if packet==b"timeout":
            return self.status("refresh") if changed else None
        ticket,self.ticket = self.ticket,None
        try:
            if packet==b"list":
                self.look(icons=True)
                return self.status("refresh")
            fields = packet.decode("ascii").split(" ")
            if len(fields) not in (2,3) or (fields[1] not in PROFILES and fields[1] not in self.shared) or stopped():
                raise PermissionError
            verb,key = fields[:2]
            if verb=="show" and len(fields)==2:
                return self.status(self.show(key))
            shared = self.shared.get(key)
            if shared and verb != "revoke":
                self.look()                     # what the launcher says now, not when the list was made
                if self.shared.get(key) != shared:
                    return self.status("reviewed")
            if verb=="revoke" and len(fields)==2:
                if shared:
                    self.shared_policy.set(shared.launcher,None)
                else:
                    self.policy.set(key,None)
                audit("exception_disabled")
                return self.status("revoked")
            if verb in ("allow","open") and len(fields)==2:
                available(self.home,key,shared)
                if (self.allowed(key) is not None) != (verb=="open"):
                    raise PermissionError
                nonce = secrets.token_hex(16)
                self.ticket = (key,verb,nonce,time.monotonic()+45)
                return self.status(verb,nonce)
            if (verb!="confirm" or len(fields)!=3 or not ticket or key!=ticket[0]
                    or time.monotonic()>ticket[3] or fields[2]!=ticket[2]):
                raise PermissionError
            if ticket[1]=="allow":
                available(self.home,key,shared)
                grant = bundle(self.home) if key=="citrix" else (shared or PROFILES[key]).grant
                if stopped():
                    raise PermissionError
                if shared:
                    self.shared_policy.set(shared.launcher,grant)
                else:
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
