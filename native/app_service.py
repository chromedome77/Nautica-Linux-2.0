"""Account applications: a fixed list, and those of Hybrid. They open without a question. Never grant this broker to a guest."""
from dataclasses import dataclass
import json
import os
from pathlib import Path
import pwd
import re
import stat
import subprocess
import tempfile
import threading
import time
from types import MappingProxyType
from urllib.parse import unquote, urlsplit

from isolation import HERE, display, stop
from registry import REGISTRY, executable
import clipboard_service
import own_apps
import shared_apps
import spaces
import variants_service
from safety import bounded_file, audit, output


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


HYBRID = "/usr/lib/pacific-shell/run.py"
APPS = "/usr/lib/pacific-shell/pacificapps/"
BOXED = frozenset(("steam",))
# Opening these would run code, or install it. The window that asks for it is sealed, so it may not choose what runs outside.
PROGRAMS = frozenset(("application/"+t for t in """x-executable x-pie-executable x-sharedlib x-desktop x-shellscript x-perl x-ruby x-php x-csh x-msdownload
    x-ms-dos-executable x-dosexec vnd.microsoft.portable-executable x-msi x-bat x-ms-shortcut x-mswinurl java-archive x-java-archive x-java-jnlp-file
    vnd.appimage x-iso9660-appimage vnd.flatpak vnd.flatpak.ref vnd.flatpak.repo vnd.snap x-rpm vnd.debian.binary-package x-deb""".split())) | {
    "text/x-shellscript", "text/x-csh", "text/x-perl", "text/x-python", "text/x-python3", "text/x-ruby", "text/x-lua", "text/x-tcl"}
RUNNERS = frozenset(("local.pacific.RunScript.desktop","wine.desktop"))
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


def bundle(home, destination):
    """A private copy of all code and resources. Refuses files that somebody else could have changed."""
    root = home/"Applications/Citrix Desk.app"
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
        target = destination/"Citrix Desk.app"/key
        target.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        with target.open("xb") as fp:
            fp.write(data)
        target.chmod(0o700 if key == Path("Contents/Linux/Citrix Desk") else 0o600)


def title(profile):
    return "Pacific Exception · "+profile.name


def fill_screen(profile, env):
    """Best effort, on another desktop. A login of Native fills the screen already, and has no key to leave full screen."""
    if not profile.full or os.getenv("PACIFIC_NATIVE_SEAT")=="1":
        return False
    try:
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
        args = [interpreter(),"-I",str(HERE/"fullscreen.py"),"raise",*names]
        env = dict(PATH="/usr/bin",HOME=str(Path.home()),LANG="C.UTF-8",XDG_RUNTIME_DIR=os.environ["XDG_RUNTIME_DIR"],WAYLAND_DISPLAY=display())
        subprocess.Popen(args,env=env,cwd="/",stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
    except OSError:
        pass


def needs_box(identifier, shared):
    """Apps for X11 get an X server of their own, because Native's window server has none. All others open directly."""
    return Path(shared.argv[0]).name in BOXED if shared else PROFILES[identifier].x11


def command(identifier, program, runtime, home, shared=None, boxed=None, space=None):
    profile = shared or PROFILES[identifier]
    boxed = needs_box(identifier,shared) if boxed is None else boxed
    user = pwd.getpwuid(os.getuid()).pw_name
    # x11_app.py runs the app beside an X server of its own. It gets no host bus. The app gets a bus without activation.
    user_runtime = "/run/user/"+str(os.getuid())
    start = [interpreter(),"-I",str(program),*profile.part] if profile.part else [str(program)]
    if shared:
        # The account's own bus, as in Hybrid: a browser that can't reach the saved keys would lose its sign-ins.
        start = [interpreter(),"-I","-B",str(HERE/"shared_apps.py"),"stay",shared.folder,*shared.argv]
    if space:
        # In its own space, with the walls that spaces.py builds. That also filters the bus.
        args = [trusted("/usr/bin/env"),"PACIFIC_SPACE_X11="+str(int(boxed)),interpreter(),"-I","-B",str(HERE/"spaces.py"),"open",space]
    elif os.getenv("PACIFIC_NATIVE_SEAT")=="1":
        socket = user_runtime+"/bus" if shared or profile.bus else os.environ["XDG_RUNTIME_DIR"]+"/panel-bus"
        args = [trusted("/usr/bin/env"), "DBUS_SESSION_BUS_ADDRESS=unix:path="+socket,
                "GTK_USE_PORTAL=1","GTK_CSD=0","PACIFIC_NATIVE_PANEL=1","QT_QPA_PLATFORMTHEME=xdgdesktopportal",*start]
    elif shared or profile.bus:
        # Only the app gets this address, not what runs beside it.
        args = [trusted("/usr/bin/env"), "DBUS_SESSION_BUS_ADDRESS=unix:path="+user_runtime+"/bus", *start]
    else:
        args = [executable(REGISTRY["dbus"]), "--config-file="+str(HERE/"guest.conf"), "--", *start]
    if identifier=="mpv" and not space:
        args.append("--player-operation-mode=pseudo-gui")
    if not boxed:
        # The app's own window and nothing around it. It has the account's rights either way.
        env = dict(PATH="/usr/bin",HOME=str(home),USER=user,LOGNAME=user,LANG="C.UTF-8",
                   XDG_RUNTIME_DIR=str(runtime),XDG_SESSION_TYPE="wayland",XDG_CURRENT_DESKTOP="PacificException",
                   XCURSOR_THEME="Pacific",XCURSOR_SIZE="24",WAYLAND_DISPLAY=display(),
                   PIPEWIRE_RUNTIME_DIR=user_runtime,PULSE_SERVER="unix:"+user_runtime+"/pulse/native")
        if shared:
            env.update(shared_apps.surroundings(home))
        return args, env
    parent = [interpreter(),"-I",str(HERE/"x11_app.py"),str(HERE/"labwc"),title(profile),*args]
    env = dict(PATH="/usr/bin",HOME=str(home),USER=user,LOGNAME=user,LANG="C.UTF-8",
               XDG_RUNTIME_DIR=str(runtime), XDG_SESSION_TYPE="wayland",
               XDG_CURRENT_DESKTOP="PacificException", WLR_BACKENDS="wayland",
               WLR_WL_OUTPUTS="1", WAYLAND_DISPLAY=display(),
               WLR_XWAYLAND="/usr/bin/Xwayland" if profile.x11 else "/usr/bin/false",
               XCURSOR_THEME="Pacific",XCURSOR_SIZE="24",
               PIPEWIRE_RUNTIME_DIR=user_runtime,PULSE_SERVER="unix:"+user_runtime+"/pulse/native")
    if shared:
        env.update(shared_apps.surroundings(home))
    return parent, env


class Controller:
    def __init__(self, other=None):
        self.home = Path.home()
        self.other = other      # the service for Hybrid's folders. It knows whether they are shared.
        self.seen = []          # the launcher folders at the last look
        self.shared = {}        # what opens: the copy, where there is one
        self.originals = {}     # Hybrid's own, by the same number
        self.copied = set()
        self.icons = None
        self.generic = set()
        self.children = {}
        self.started = {}       # when, and what starts it with X11 if it fails at once
        self.next_launch = 0
        self.mailing = None
        self.spaces = {}        # every launcher on this computer, for spaces.py
        self.listed = None      # the launcher folders when that list was made
        self.failed = None      # an app that couldn't start in its space

    def open(self, folder):
        """The channel's folder, which Native reads."""
        self.icons = folder/"icons"
        self.icons.mkdir(mode=0o700)

    def launchers(self):
        """Changes when an app is installed or removed: programs put a launcher in place by renaming it into the folder."""
        found = []
        for root in (str(self.home/".local/share"),*os.environ.get("XDG_DATA_DIRS","/usr/local/share:/usr/share").split(":")):
            try:
                found.append(os.stat(root+"/applications").st_mtime_ns)
            except OSError:
                found.append(0)
        return found

    def look(self, icons=False):
        self.seen = self.launchers()
        self.originals = shared_apps.scan(self.home,self.icons if icons else None)
        copies = {app.key:app for app in own_apps.copies(self.home).values()}
        self.shared, self.copied = self.originals | copies, set(copies)
        if icons:
            self.generic = {key for key,app in self.originals.items() if app.generic}
        for app in copies.values() if icons and self.icons else ():
            picture = own_apps.store(self.home)/app.launcher/"icon.png"
            if app.key not in self.originals and picture.is_file() and not picture.is_symlink():
                (self.icons/(app.key+".png")).write_bytes(bounded_file(picture,1024*1024))
            elif app.key not in self.originals:
                self.generic.add(app.key)
        self.list_spaces()

    def list_spaces(self):
        """Tells spaces.py which apps there are. Pacific's own launchers for some apps say less than app_service.py knows about them."""
        found = self.launchers()
        if found != self.listed:
            try:
                self.spaces, self.listed = spaces.scan(self.home), found
            except (OSError,ValueError,KeyError,TypeError,subprocess.SubprocessError):
                audit("service_failed")
                return
        for key,name in shared_apps.NAMED.items():
            try:
                program = str(available(self.home,key))
            except OSError:
                continue
            profile, known = PROFILES[key], self.spaces.get(name,{})
            kinds = {"blender":["Graphics"],"mpv":["AudioVideo"],"browser":["WebBrowser"],"steam":["Game"]}.get(key,[])
            argv = [program,*(("--player-operation-mode=pseudo-gui","--") if key=="mpv" else ())]
            self.spaces[name] = {"file":"","uri":True,**known,"launcher":name,"name":profile.name,"argv":argv,"spot":len(argv),"folder":str(self.home),"kinds":kinds}
        self.publish()

    def publish(self):
        user, runtime = pwd.getpwuid(os.getuid()).pw_name, "/run/user/"+str(os.getuid())
        try:
            env = dict(HOME=str(self.home),USER=user,LOGNAME=user,LANG="C.UTF-8",XDG_RUNTIME_DIR=os.environ["XDG_RUNTIME_DIR"],XDG_SESSION_TYPE="wayland",
                       WAYLAND_DISPLAY=display(),PULSE_SERVER="unix:"+runtime+"/pulse/native",
                       DBUS_SESSION_BUS_ADDRESS="unix:path="+runtime+"/bus") | shared_apps.surroundings(self.home)
            spaces.publish(self.spaces.values(),env,self.home)
        except (OSError,KeyError,ValueError):
            audit("service_failed")

    def launcher(self, key):
        """The launcher of an app that Native shows. A copied app and those that only exist in Pacific have none in the list."""
        name = self.shared[key].launcher if key in self.shared else shared_apps.NAMED.get(key)
        return None if key in self.copied else name

    def walled(self, launcher):
        """Whether an app opens in a space of its own."""
        app = self.spaces.get(launcher)
        return bool(app) and spaces.level(app,self.home)!="full"

    def space(self, key, level):
        """The person's choice of what an app reaches. It counts from the app's next start."""
        app = self.spaces[self.launcher(key)]
        if spaces.fixed(app):
            raise PermissionError
        spaces.choose(self.home,app["launcher"],None if level in ("usual",spaces.usual(app,self.home)[0]) else level)
        self.publish()
        audit("space_changed")
        return "spaceChanged" if key in self.children else "refresh"

    def start(self, launcher, file, path, env):
        """Opens a file, folder or link with one app: in its space, or as before."""
        if self.walled(launcher):
            return self.spawn([interpreter(),"-I","-B",str(HERE/"spaces.py"),"open",launcher,str(path)],env,"/")
        return self.spawn([trusted("/usr/bin/gio"),"launch",file,str(path)] if file else [trusted("/usr/bin/gio"),"open",str(path)],env,"/")

    def own(self, key):
        """What Native may do with it: “original” can be copied, “both” is copied, “copy” is only here. Empty for all others."""
        original = self.originals.get(key)
        original = original if original and own_apps.source(self.home,original) else None
        return ("both" if original else "copy") if key in self.copied else "original" if original else ""

    def carry(self, verb, key):
        """Copies one of the person's own apps here, or puts the copy into the Trash."""
        self.look()
        if key in self.children or not self.own(key):
            raise PermissionError
        if verb=="copy":
            own_apps.copy(self.home,self.originals[key],self.icons/(key+".png") if self.icons and key not in self.generic else None)
        elif key in self.copied:
            own_apps.remove(self.home,self.shared[key].launcher)
        else:
            raise PermissionError
        self.look(icons=True)
        audit("app_copied" if verb=="copy" else "app_copy_removed")
        return "copied" if verb=="copy" else "removed"

    def timeout(self):
        return 2 if self.children or self.mailing else 5 if self.seen else None       # 5: new launchers

    def reap(self):
        """Whether the list of open apps has changed."""
        changed = False
        for key,(child,folder) in list(self.children.items()):
            if child.poll() is None:
                continue
            when,again = self.started.pop(key,(0,None))
            early = child.returncode and time.monotonic()-when < QUICK
            if early and not again and self.walled(self.launcher(key)):
                self.failed = (self.shared.get(key) or PROFILES[key]).name
            if early and again:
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
            names = [shared_apps.NAMED.get(key,profile.name),profile.name,Path(profile.program).name,*("local.pacific."+p for p in profile.part)]
        raise_window([*names,title(shared or PROFILES[key])])
        return "shown"

    def find(self, name):
        """A file as Finder calls it: in Native's own folders, or in those that Hybrid shares."""
        place,_,inner = name.partition("/")
        if place=="Pacific-Hybrid":
            if not self.other:
                raise PermissionError
            self.other.shared()
            root = self.other.other.root
            os.close(self.other.other.file(inner)[0])       # through no link, and nothing hidden
            path = root/inner
            info = path.lstat()
        else:
            root = self.home/".local/share/pacific-native"
            path = root/name
            info = path.lstat()
            if path.resolve()!=root.resolve()/name:
                raise PermissionError
        if not stat.S_ISREG(info.st_mode) or info.st_uid!=os.getuid() or info.st_nlink!=1:
            raise PermissionError
        return path

    def openers(self, name, prefer=None):
        """The apps for this kind of file, the usual one first. prefer makes one of them the usual one, in Hybrid too."""
        return self.handlers(self.find(name), prefer)

    def catalogue(self,*query):
        args = [interpreter(),"-I","-B",str(HERE/"shared_apps.py"),*query]
        env = {k:os.environ[k] for k in ("LANG","XDG_RUNTIME_DIR","XDG_DATA_DIRS") if k in os.environ}
        if Path(shared_apps.SHELL).exists():
            trusted(shared_apps.SHELL+"/pacificshell/apps.py",False)
        return json.loads(output(args,timeout=5,env={**env,"HOME":str(self.home),"PATH":shared_apps.search(self.home),
                                                     "XDG_CURRENT_DESKTOP":shared_apps.DESKTOP,"WAYLAND_DISPLAY":display()}))

    def handlers(self,path,prefer=None):
        answer = self.catalogue("openers",str(path),*([prefer] if prefer else []))
        # Scripts have openers too, and one of them could be what runs them.
        return [] if answer["kind"] in PROGRAMS else [app for app in answer["apps"] if app["id"] not in RUNNERS]

    def link(self, target):
        """Resolve a clicked terminal link. No command strings, hidden account files or remote file hosts."""
        if not target.isprintable() or len(target.encode())>2048:
            raise ValueError
        uri = urlsplit(target)
        if uri.scheme=="mailto":
            # A selected recipient and optional draft text only. Never pass attachment headers.
            if (uri.netloc or uri.fragment or not re.fullmatch(r"[A-Za-z0-9._+-]+@[A-Za-z0-9.-]+",uri.path)
                    or any(c.isspace() for c in target) or (uri.query and not unquote(uri.query,errors="strict").isprintable())
                    or any(field.partition("=")[0].lower() not in ("subject","body") for field in uri.query.split("&") if field)):
                raise ValueError
            return self.open_outside(target, web=True)
        if uri.scheme in ("https","http"):
            if not uri.hostname or uri.username is not None or any(c.isspace() for c in target):
                raise ValueError
            return self.open_outside(target, web=True)
        if uri.scheme:
            if not ((uri.scheme=="file" and uri.netloc in ("","localhost")) or
                    (uri.scheme in ("vscode","vscode-insiders") and uri.netloc=="file")):
                raise ValueError
            target = unquote(uri.path,errors="strict")
        if not target.isprintable() or ".." in Path(target).parts:
            raise ValueError
        target = re.sub(r"(?:#[Ll]\d+(?:[Cc]\d+)?|:\d+(?::\d+)?)$", "", target)
        path = self.home/target[2:] if target.startswith("~/") else Path(target)
        data = self.home/".local/share/pacific-native"
        for base in (data, Path("/run/native-data")):
            if not path.is_relative_to(base):
                continue
            name = str(path.relative_to(base))
            if name.split("/")[0] not in variants_service.OWN:
                raise ValueError
            item = clipboard_service.find(name,data,None)
            if item.is_dir():
                return "linked\tgroup:"+name
            if self.find(name).stat().st_mode & 0o111 or item.suffix.lower() not in variants_service.TEXTS+variants_service.PICTURES+(".pdf",):
                raise ValueError
            return "linked\tlocal:"+name
        # Project files stay outside Native's private volume. Open them in their registered viewer.
        relative = str(path.relative_to(self.home))
        folders = variants_service.NAMES+("Projects",)
        place = variants_service.Place(self.home,folders,(0o600,0o700))
        fd, info = place.file(relative)
        os.close(fd)
        if info.st_uid!=os.getuid() or info.st_mode & 0o111 or path.suffix.lower() not in (
                ".png",".jpg",".jpeg",".webp",".gif",".pdf",".md",".txt",".json",".csv"):
            raise ValueError
        return self.open_outside(path, document=True)

    def file(self, name, app=None, always=False):
        return self.open_outside(self.find(name), name, app, always)

    def folder(self,key,name):
        own = variants_service.Place(self.home/".local/share/pacific-native",variants_service.OWN,(0o600,0o700))
        place, inner, info = clipboard_service.locate(name,own,self.other)
        if not stat.S_ISDIR(info.st_mode) or info.st_uid!=os.getuid():
            raise PermissionError
        return self.open_outside(place.root/inner,folder=key)

    def open_outside(self, path, name=None, app=None, always=False, *, web=False, document=False, folder=None):
        """Keep the same desktop environment and file associations as Finder."""
        if os.getenv("PACIFIC_TEST")=="1" or time.monotonic()<self.next_launch:
            raise PermissionError
        self.next_launch = time.monotonic()+.5
        runtime = os.environ["XDG_RUNTIME_DIR"]
        env = dict(HOME=str(self.home),LANG="C.UTF-8",XDG_RUNTIME_DIR=runtime,WAYLAND_DISPLAY=display(),XDG_SESSION_TYPE="wayland",
                   DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/"+str(os.getuid())+"/bus") | shared_apps.surroundings(self.home)
        gio = trusted("/usr/bin/gio")
        if folder is not None:
            launcher = self.catalogue("folder",folder)
            self.start(folder.removesuffix(".desktop"),launcher,path,env)
            return "refresh"
        if app:
            chosen = next(a for a in self.openers(name) if a["id"]==app)
            if always:
                self.openers(name,app)
            self.start(chosen["id"].removesuffix(".desktop"),chosen["file"],path,env)
            return "refresh"
        def ask(*words):
            return subprocess.run([gio,*words],env={**env,"LC_ALL":"C.UTF-8"},cwd="/",stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,
                                  timeout=5,check=True,text=True).stdout
        def usual(kind):
            """The launcher that gio itself would take, or nothing."""
            first = ask("mime",kind).partition("\n")[0]
            return first.rpartition(": ")[2].strip() if first.startswith("Default application for ") else ""
        if web:
            self.start(usual("x-scheme-handler/"+urlsplit(path).scheme).removesuffix(".desktop"),None,path,env)
            return "refresh"
        kind = ask("info","-a","standard::content-type",str(path)).rpartition("standard::content-type: ")[2].strip()
        if not kind or kind in PROGRAMS:
            return "program" if kind else "unopened"
        if document and kind not in ("image/png","image/jpeg","image/gif","image/webp","application/pdf",
                                     "text/plain","text/markdown","text/csv","application/json"):
            return "badlink"
        try:
            choices = self.handlers(path)
        except (OSError,ValueError,KeyError,subprocess.SubprocessError):
            choices = []   # Hybrid is optional on a standalone Native installation.
        if choices:
            self.start(choices[0]["id"].removesuffix(".desktop"),choices[0]["file"],path,env)
            return "refresh" if any(a.get("swift") or a.get("chosen") for a in choices) else "fallback\t"+kind
        first = usual(kind)
        if not first:
            return "unknown\t"+kind
        if first in RUNNERS:
            return "program"
        self.start(first.removesuffix(".desktop"),None,path,env)
        return "fallback\t"+kind

    def mailer(self):
        """The person's own command mailme, which was emailme at first. It zips, and knows the address and the password; Native only names files."""
        for place in (".local/bin/mailme","Tools/mailme",".local/bin/emailme","Tools/emailme"):
            try:
                path = (self.home/place).resolve(strict=True)
                info = path.stat()
                if stat.S_ISREG(info.st_mode) and info.st_uid==os.getuid() and not info.st_mode & 0o022 and info.st_mode & 0o100:
                    return str(path)
            except OSError:
                pass
        return None

    def mail(self, names):
        """Without --to it only ever sends to the person's own address."""
        if os.getenv("PACIFIC_TEST")=="1" or self.mailing or not (tool := self.mailer()):
            raise PermissionError
        paths = [str(clipboard_service.find(name,self.home/".local/share/pacific-native",self.other)) for name in names]
        env = dict(HOME=str(self.home),LANG="C.UTF-8",PATH="/usr/bin",XDG_RUNTIME_DIR=os.environ["XDG_RUNTIME_DIR"],
                   DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/"+str(os.getuid())+"/bus")
        self.mailing = subprocess.Popen([tool,"--",*paths],cwd="/",env=env,stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=(said := tempfile.TemporaryFile()))
        self.mail_said = said
        return "mailing"

    def mailed(self):
        done,self.mailing = self.mailing.returncode==0,None
        with self.mail_said as said:
            said.seek(0)
            last = said.read(65536).decode("utf-8","replace").strip().rpartition("\n")[2].removeprefix("mailme: ").removeprefix("emailme: ")
        return "mailed" if done else "unmailed\t"+("".join(c for c in last if c.isprintable())[:300] or "The mail tool failed.")

    def close(self):
        # Only the private compositors we started. Never signal services by name.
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
        self.next_launch = time.monotonic()+.5
        shared = self.shared.get(key)
        program = available(self.home,key,shared)
        folder = tempfile.TemporaryDirectory(prefix="pacific-app-",dir=os.environ["XDG_RUNTIME_DIR"])
        try:
            runtime = Path(folder.name)
            if key=="citrix":
                bundle(self.home,runtime)
                program = runtime/PROFILES[key].program
            space = self.launcher(key) if self.walled(self.launcher(key)) else None
            args,env = command(key,program,runtime,self.home,shared,space=space)
            if stopped():
                raise PermissionError
            self.children[key] = self.spawn(args,env,runtime),folder
            again = None if needs_box(key,shared) else (*command(key,program,runtime,self.home,shared,True,space),runtime)
            self.started[key] = time.monotonic(),again
            fill_screen(shared or PROFILES[key],env)
            audit("exception_started")
            return "started"
        finally:
            if key not in self.children:
                folder.cleanup()

    def status(self, result):
        rows = [result]
        if self.mailer():
            rows.append("mailer\tyes")
        for key,profile in PROFILES.items():
            try:
                available(self.home,key)
                state = "yes"
            except OSError:
                state = "missing"
            rows.append("\t".join((key,profile.name,state,"Swift" if profile.swift else "Pacific" if profile.part else "Linux",
                                   str(int(key in self.children)),str(int(profile.tool)),"","")))
        for key,app in self.shared.items():
            source = self.originals.get(key,app)
            row = (key,app.name,"yes","Hybrid Swift" if app.native else "Hybrid",
                   str(int(key in self.children)),str(int(app.tool)),self.own(key),source.words)
            rows.append("\t".join((*row,source.icon_name) if key in self.generic else row))
        chosen = spaces.choices(self.home)
        for key in (*PROFILES,*self.shared):
            app = self.spaces.get(self.launcher(key))
            if app:
                usual,why = spaces.usual(app,self.home)
                rows.append("\t".join(("space",key,spaces.level(app,self.home,chosen),usual,why,str(int(spaces.fixed(app))))))
        return "\n".join(rows)+"\n"

    def handle(self, packet, stopped):
        changed = self.reap()
        if packet==b"timeout":
            if self.mailing and self.mailing.poll() is not None:
                return self.status(self.mailed())
            # New launchers count once their folder has been quiet for two seconds, so an update of many packages is one look.
            if self.seen and (now := self.launchers())!=self.seen and time.time_ns()-max(now)>2*10**9:
                self.look(icons=True)
                changed = True
            if self.failed:
                name,self.failed = self.failed,None
                return self.status("walled\t"+name)
            return self.status("refresh") if changed else None
        try:
            if packet==b"list":
                self.look(icons=True)
                result = self.status("refresh")
                if (self.home/".config/pacific-mimeapps.list").is_file():
                    try:
                        result += "".join("\t".join(row)+"\n" for row in self.catalogue("associations"))
                    except (OSError,ValueError,KeyError,subprocess.SubprocessError):
                        pass
                return result
            if packet==b"defaults" or packet.startswith(b"default "):
                try:
                    if stopped():
                        raise PermissionError
                    change = [] if packet==b"defaults" else packet[8:].decode().split("\t")
                    if change and (len(change)!=2 or not all(change)):
                        raise ValueError
                    rows = self.catalogue("defaults",*change)
                    if change and change[1]=="choose" and change[0].startswith("."):
                        return self.status("candidates\t"+change[0])+"".join("\t".join(row)+"\n" for row in rows)
                    if change and (change[1]=="reset" or change[0].startswith(".")):
                        rows = self.catalogue("defaults")   # GIO caches the previous default in the writer.
                    return self.status("\t".join(["defaults",*change]))+"".join("\t".join(row)+"\n" for row in rows)
                except (OSError,ValueError,KeyError,TypeError,subprocess.SubprocessError):
                    return self.status("defaultError")
            verb,key = packet.decode().split(" ",1)
            if verb=="folder" and not stopped():
                try:
                    app,name = key.split("\t")
                    return self.status(self.folder(app,name))
                except (OSError,ValueError,KeyError,subprocess.SubprocessError,variants_service.Problem):
                    return self.status("folderError")
            if verb=="link" and not stopped():
                try:
                    return self.status(self.link(key))
                except (OSError, ValueError, KeyError, subprocess.SubprocessError, variants_service.Problem):
                    return self.status("badlink")
            if verb=="apps":
                try:
                    found = self.openers(key)
                except (OSError,ValueError,KeyError,TypeError,subprocess.SubprocessError,variants_service.Problem):
                    found = []          # only a menu asks, and it says so itself
                return self.status("openers")+"".join("\t".join(("opener",a["id"],a["name"],str(int(a["usual"]))))+"\n" for a in found)
            if verb in ("file","with","always"):
                try:
                    app,_,name = key.partition("\t") if verb!="file" else (None,"",key)
                    result = self.file(name,app,verb=="always")
                    return self.status(result)+("associated\t"+name+"\n" if verb=="always" and result=="refresh" else "")
                except (OSError,ValueError,KeyError,TypeError,StopIteration,subprocess.SubprocessError,variants_service.Problem):
                    audit("file_denied")
                    return self.status("unopened")
            if verb=="space":
                key,_,level = key.partition("\t")
                if stopped():
                    raise PermissionError
                return self.status(self.space(key,level))
            if verb=="mail":
                try:
                    return self.status(self.mail(key.split("\t")))
                except (OSError,ValueError,KeyError,variants_service.Problem):
                    audit("mail_denied")
                    return self.status("unmailed\tOne of these items can’t be sent.")
            if verb in ("copy","drop"):
                try:
                    return self.status(self.carry(verb,key))
                except (OSError,ValueError,KeyError):
                    audit("app_copy_failed")
                    return self.status("uncopied")
            if verb not in ("open","show") or (key not in PROFILES and key not in self.shared) or stopped():
                raise PermissionError
            if verb=="show":
                return self.status(self.show(key))
            if key in self.shared:
                self.look()                     # what the launcher says now, not when the list was made
            return self.status(self.launch(key,stopped))
        except (OSError,ValueError,KeyError):
            audit("launch_denied")
            return self.status("denied")
