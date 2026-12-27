#!/usr/bin/python3 -I
"""Windows apps for Pacific-Native. Wine runs them, each in a sealed Windows folder of its own.

    windows_service.py run ID NUMBER|setup    is what x11_app.py starts for one app, outside the sandbox

A Windows app sees its own Windows folder and one folder for files, ~/Windows Files/NAME, as drive D. It has no home folder, no
session bus, no other app and no connection to this computer's own services. Internet and sound are choices of the person.
"""
from dataclasses import dataclass, field
import fcntl
import hashlib
import os
from pathlib import Path
import plistlib
import re
import secrets
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import time
sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

from host.core.isolation import HERE, display, graphics, stop
from host.core.registry import REGISTRY, executable
from host.apps.windows_audio import sound_server
from host.core.safety import audit, bounded_file, output

HOME = "/home/windows"
PREFIX = HOME+"/prefix"
MOST = 100                 # apps, and files in Downloads
LARGEST = 32*1024**3
UNNAMED = "Windows App"
# Wine's own, and helpers that installers leave behind.
OWN = ("windows", "internet explorer", "windows media player", "windows nt", "common files", "installshield installation information")
HELPERS = re.compile(r"unins|uninstall|remove|setup|install|update|crash|report|helper|redist|register|readme|license", re.I)
QUIET = {"winemenubuilder.exe": "", "mscoree": "", "mshtml": ""}        # no offers to download .NET or a web view


TAGS = re.compile(r"(?<![a-z])(x64|x86|win(32|64|dows)?|setup|install(er)?|portable|64.?bit|32.?bit|v?\d+([._]\d+)+)(?![a-z])", re.I)


def called(path, home):
    """The name of an app before its setup tells more: that of the file, or of its folder if the file is just called setup."""
    for text in (path.stem, "" if path.parent == home/"Downloads" else path.parent.name):
        name = label(re.sub(r"[-_ ]+", " ", TAGS.sub(" ", text)))
        if name:
            return name
    return UNNAMED


def label(text):
    """A name that is safe on screen, in a list and as a folder."""
    text = " ".join("".join(ch if ch.isprintable() and ch not in '/\\:*?"<>|' else " " for ch in text).split()).strip(". ")
    return text[:48].strip(". ")


@dataclass
class App:
    id: str
    name: str
    programs: list = field(default_factory=list)        # (name, path on drive C)
    internet: bool = False
    sound: bool = True
    ready: bool = False
    source: str = ""
    mic: bool = False
    system: bool = False

    def pack(self):
        return plistlib.dumps({"Version": 1, "Name": self.name, "Programs": [list(p) for p in self.programs], "Internet": self.internet,
                               "Sound": self.sound, "Microphone":self.mic, "SystemAudio":self.system, "Ready": self.ready, "Source": self.source}, fmt=plistlib.FMT_BINARY)

    @classmethod
    def unpack(cls, identifier, data):
        doc = plistlib.loads(data, fmt=plistlib.FMT_BINARY)
        programs = [(label(a), b) for a, b in doc["Programs"][:20] if isinstance(b, str) and b.isprintable() and re.fullmatch(r"C:\\.{1,400}", b)]
        if doc["Version"] != 1 or label(doc["Name"]) != doc["Name"] or not doc["Name"] or not isinstance(doc["Source"], str):
            raise ValueError
        return cls(identifier, doc["Name"], [p for p in programs if p[0]], doc["Internet"] is True, doc["Sound"] is True, doc["Ready"] is True, doc["Source"],
                   doc.get("Microphone") is True, doc.get("SystemAudio") is True)


class Shelf:
    """All Windows apps of this account."""
    def __init__(self, home):
        self.home = home
        self.path = home/".local/share/pacific-windows"
        self.etc = self.path/"etc"
        self.files = home/"Windows Files"

    def folder(self, identifier):
        if not re.fullmatch("[0-9a-f]{16}", identifier):
            raise PermissionError
        return self.path/identifier

    def check(self, path):
        info = path.lstat()
        if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid():
            raise PermissionError
        return path

    def open(self):
        self.path.mkdir(mode=0o700, parents=True, exist_ok=True)
        self.check(self.path).chmod(0o700)
        self.etc.mkdir(mode=0o700, exist_ok=True)
        for name, text in names().items():
            (self.check(self.etc)/name).write_text(text)

    def load(self, identifier):
        return App.unpack(identifier, bounded_file(self.check(self.folder(identifier))/"App.plist", 65536))

    def save(self, app):
        folder = self.check(self.folder(app.id))
        with tempfile.NamedTemporaryFile(dir=folder, delete=False) as handle:
            handle.write(app.pack())
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(handle.name, folder/"App.plist")

    def all(self):
        found = []
        try:
            names = sorted(os.listdir(self.check(self.path)))[:4*MOST]
        except OSError:
            return found
        for name in names:
            try:
                found.append(self.load(name))
            except (OSError, ValueError, KeyError, TypeError, plistlib.InvalidFileException):
                continue
        return sorted(found, key=lambda app: app.name.casefold())[:MOST]

    def exchange(self, app):
        """The folder that the app and the person share."""
        self.files.mkdir(mode=0o700, exist_ok=True)
        folder = self.check(self.files)/app.name
        folder.mkdir(mode=0o700, exist_ok=True)
        return self.check(folder)

    def free(self, name):
        """The name, with a number if another app has it."""
        taken = {app.name.casefold() for app in self.all()}
        base, n = name[:44], 2
        while name.casefold() in taken:
            name, n = f"{base} {n}", n+1
        return name

    def create(self, source, internet):
        """A new folder with the chosen file inside. A program that lies in a folder of its own takes that folder along."""
        self.open()
        app = App(secrets.token_hex(8), self.free(called(source, self.home)), internet=internet, source=source.name)
        folder = self.folder(app.id)
        folder.mkdir(mode=0o700)
        (folder/"prefix").mkdir(mode=0o700)
        (folder/"setup").mkdir(mode=0o700)
        if source.parent != self.home/"Downloads":
            shutil.copytree(source.parent, folder/"setup", symlinks=True, dirs_exist_ok=True,
                            ignore=lambda place, names: [n for n in names if not regular(Path(place)/n)])
        else:
            shutil.copyfile(source, folder/"setup"/source.name, follow_symlinks=False)
        self.save(app)
        return app


def weight(path, home):
    """How much a setup copies."""
    if path.parent == home/"Downloads":
        return path.lstat().st_size
    return sum(os.lstat(os.path.join(place, name)).st_size for place, _, names in os.walk(path.parent) for name in names)


def regular(path):
    mode = path.lstat().st_mode
    return stat.S_ISREG(mode) or stat.S_ISDIR(mode)


def offers(home):
    """Windows programs in Downloads, also one folder deeper. The person chose that place; nothing else is searched."""
    found = {}
    downloads = home/"Downloads"
    try:
        places = [downloads, *(p for p in sorted(downloads.iterdir()) if p.is_dir() and not p.is_symlink() and not p.name.startswith("."))]
    except OSError:
        return found
    for place in places[:200]:
        try:
            for path in sorted(place.iterdir()):
                info = path.lstat()
                if (path.suffix.lower() in (".exe", ".msi") and stat.S_ISREG(info.st_mode) and info.st_uid == os.getuid() and path.name.isprintable()
                        and 0 < info.st_size <= LARGEST and not (place != downloads and re.search("unins|crash|redist", path.name, re.I))):
                    key = hashlib.sha256(f"{path}\0{info.st_size}\0{info.st_mtime_ns}\0{info.st_ino}".encode()).hexdigest()[:16]
                    found[key] = (path, info)
        except OSError:
            continue
    return dict(sorted(found.items(), key=lambda item: -item[1][1].st_mtime)[:MOST])


def listening():
    """Ports of this computer that answer on it. An app with internet doesn't get to them."""
    found = {11434}
    for name in ("/proc/net/tcp", "/proc/net/tcp6"):
        try:
            with open(name, encoding="ascii") as lines:
                next(lines)
                found |= {int(row.split()[1].rpartition(":")[2], 16) for row in lines if row.split()[3] == "0A"}
        except (OSError, ValueError, StopIteration):
            continue
    return found


def names():
    """A Windows app doesn't learn what this account or computer is called."""
    uid, gid = os.getuid(), os.getgid()
    return {"passwd": f"windows:x:{uid}:{gid}:Windows:{HOME}:/usr/bin/nologin\n", "group": f"windows:x:{gid}:\n",
            "hosts": "127.0.0.1 localhost\n::1 localhost\n127.0.1.1 windows\n"}


def sandbox(etc, folder, exchange, *, internet=False, sound=False, x11=None, render=None):
    """Explicit mounts only, as for the guests of Native."""
    args = [executable(REGISTRY["bwrap"]), "--unshare-all", *(["--share-net"] if internet else []), "--unshare-user", "--disable-userns", "--die-with-parent",
            "--new-session", "--cap-drop", "ALL", "--clearenv", "--ro-bind", "/usr", "/usr", "--symlink", "usr/lib", "/lib", "--symlink", "usr/lib", "/lib64",
            "--symlink", "usr/bin", "/bin", "--symlink", "usr/bin", "/sbin", "--proc", "/proc", "--dev", "/dev",
            "--size", str(2*1024**3), "--tmpfs", "/tmp", "--perms", "0700", "--dir", "/run/windows", "--perms", "0700", "--dir", HOME,
            "--ro-bind", str(HERE/"host/apps/windows_inside.py"), "/run/inside.py", "--hostname", "windows", "--chdir", HOME]
    for name in names():
        args += ["--ro-bind", str(etc/name), "/etc/"+name]
    for name in ("fonts", "ld.so.cache", "localtime", "alsa", *(("resolv.conf", "ssl", "ca-certificates", "nsswitch.conf", "gai.conf", "services") if internet else ())):
        path = Path("/etc")/name
        if path.exists():
            args += ["--ro-bind", str(path.resolve()), str(path)]
    if folder:
        args += ["--bind", str(folder/"prefix"), PREFIX, "--bind", str(folder/"setup"), PREFIX+"/drive_c/Setup"]
    if exchange:
        args += ["--bind", str(exchange), "/files"]
    env = {"PATH": "/usr/bin", "LANG": os.getenv("LANG", "C.UTF-8"), "HOME": HOME, "USER": "windows", "XDG_RUNTIME_DIR": "/run/windows",
           "WINEPREFIX": PREFIX, "WINEDEBUG": "-all", "WINEDLLOVERRIDES": ";".join(f"{a}={b}" for a, b in QUIET.items())}
    if x11:
        args += ["--ro-bind", "/tmp/.X11-unix/X"+x11, "/tmp/.X11-unix/X"+x11]
        # The socket by its path: the abstract one of the same name is behind the wall, and the library would stop there.
        env["DISPLAY"] = "unix:/tmp/.X11-unix/X"+x11
    if isinstance(sound,Path) and sound.is_socket():
        args += ["--ro-bind", str(sound), "/run/sound"]
        env["PULSE_SERVER"] = "unix:/run/sound"
    if render:
        args += graphics(render)
    else:
        env["LIBGL_ALWAYS_SOFTWARE"] = "1"
    for key, value in env.items():
        args += ["--setenv", key, value]
    return args


def inside(args, *rest):
    """Runs the inner side and waits. When the window is gone, the programs get a few seconds to save their settings."""
    screen = os.getppid()
    child = subprocess.Popen([*args, "--", "/usr/bin/python3", "-I", "/run/inside.py", *rest], stdin=subprocess.DEVNULL)
    left = 8/0.2
    while left > 0:
        try:
            return child.wait(0.2)
        except subprocess.TimeoutExpired:
            left -= os.getppid() != screen
    child.kill()
    return child.wait()


def shortcut(data):
    """Where a Windows shortcut leads, or nothing. The format is [MS-SHLLINK]."""
    if len(data) < 76 or data[:4] != b"L\0\0\0":
        return ""
    flags = int.from_bytes(data[20:24], "little")
    at = 76
    if flags & 1:
        at += 2+int.from_bytes(data[at:at+2], "little")
    if not flags & 2:
        return ""
    info = data[at:at+int.from_bytes(data[at:at+4], "little")]
    if len(info) < 28 or not info[8] & 1:
        return ""
    wide = int.from_bytes(info[4:8], "little") >= 36
    start = int.from_bytes(info[28:32] if wide else info[16:20], "little")
    if wide:
        text = info[start:].decode("utf-16-le", "ignore").partition("\0")[0]
    else:
        text = info[start:].partition(b"\0")[0].decode("cp1252", "ignore")
    return text


def inner(prefix, path):
    """The file on this computer behind a path on drive C. Windows doesn't tell capital letters from small ones. No links, no way out."""
    if not re.match(r"[Cc]:\\", path) or ".." in path.split("\\"):
        return None
    here = prefix/"drive_c"
    for part in path[3:].split("\\"):
        if not part:
            continue
        try:
            here = next((p for p in here.iterdir() if p.name.casefold() == part.casefold()), None)
        except OSError:
            return None
        if here is None or here.is_symlink():
            return None
    return here


def within(prefix, path):
    """Folders of an app could be links to somewhere else on this computer."""
    try:
        return path.is_dir() and path.resolve().is_relative_to(prefix.resolve())
    except OSError:
        return False


def programs(prefix):
    """All .exe files that are not Wine's own, as paths on drive C."""
    root, found = prefix/"drive_c", set()
    for top in ("Program Files", "Program Files (x86)", "users", "Games"):
        if not within(prefix, root/top):
            continue
        for place, folders, names in os.walk(root/top):
            folders[:] = [f for f in folders if f.casefold() not in OWN and f != "Temp"]
            found.update("C:\\"+str((Path(place)/n).relative_to(root)).replace("/", "\\") for n in names if n.lower().endswith(".exe"))
            if len(found) > 5000:
                return found
    return found


def discover(prefix):
    """What a setup brought along: its shortcuts, or else its programs."""
    root, found = prefix/"drive_c", {}
    starts = [root/"ProgramData/Microsoft/Windows/Start Menu", *(root/"users").glob("*/AppData/Roaming/Microsoft/Windows/Start Menu"), *(root/"users").glob("*/Desktop")]
    for start in filter(lambda place: within(prefix, place), starts):
        for place, _, names in os.walk(start):
            for name in sorted(names):
                if not name.lower().endswith(".lnk"):
                    continue
                try:
                    target = shortcut(bounded_file(Path(place)/name, 65536))
                except (OSError, ValueError):
                    continue
                file = inner(prefix, target)
                if file and file.is_file() and target.lower().endswith(".exe") and not HELPERS.search(name[:-4]) and not HELPERS.search(file.stem):
                    found.setdefault(target.casefold(), (label(name[:-4]), "C"+target[1:]))
    if not found:
        fresh = [(path, inner(prefix, path)) for path in programs(prefix) if not HELPERS.search(path.rpartition("\\")[2])]
        fresh = sorted((path.count("\\"), -file.stat().st_size, path) for path, file in fresh if file)
        found = {path.casefold(): (label(path.rpartition("\\")[2][:-4]), path) for _, _, path in fresh[:3]}
    return [item for item in found.values() if item[0]][:20]


def run(identifier, what):
    """Beside the app's own X server, outside its sandbox."""
    signal.signal(signal.SIGTERM, signal.SIG_IGN)       # the X server may end first. See inside()
    signal.signal(signal.SIGHUP, signal.SIG_IGN)
    shelf, server = Shelf(Path.home()), os.getppid()
    app = shelf.load(identifier)
    folder, exchange = shelf.folder(identifier), shelf.exchange(app)
    with (folder/"lock").open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        render = next((p for p in sorted(Path("/dev/dri").glob("renderD*")) if os.access(p, os.R_OK | os.W_OK)), None)
        blocked = ",".join(map(str, sorted(listening()))) if app.internet else ""
        # Its X server is its own. The desktop's display would show it all other windows, so it never gets that one.
        x11 = os.getenv("DISPLAY", "").lstrip(":").partition(".")[0]
        if not x11.isdigit():
            return 1
        def launch(program):
            with sound_server(app,lambda:shelf.load(identifier)) as sock:
                args=sandbox(shelf.etc,folder,exchange,internet=app.internet,sound=sock,x11=x11,render=render)
                return inside(args,"run",blocked,program)
        if what != "setup":
            return launch(app.programs[int(what)][1])
        prefix = folder/"prefix"
        if inside(sandbox(shelf.etc, folder, None), "prepare", "") or not (prefix/"system.reg").is_file():
            return 1
        (prefix/"dosdevices/d:").symlink_to("/files")
        (folder/"begun").touch()
        code = launch("C:\\Setup\\"+app.source)
        if os.getppid() == server:                      # otherwise the person closed the window, which says nothing about the setup
            (folder/"code").write_text(str(code))
        return code


def finish(shelf, identifier):
    """After a setup: which programs are there now? Returns what the person should hear."""
    app, folder = shelf.load(identifier), shelf.folder(identifier)
    if not (folder/"begun").exists():
        return "failed"
    try:
        failed = bounded_file(folder/"code", 16) != b"0"
    except OSError:
        failed = False                                  # the window was closed, that ends a program as well
    app.programs = discover(folder/"prefix")
    if not app.programs and not failed and not app.source.lower().endswith(".msi") and not re.search("setup|install", app.source, re.I):
        app.programs = [(app.name, "C:\\Setup\\"+app.source)]             # it needs no setup: the file itself is the app
    if not app.programs:
        return "nothing"
    if not any(path.startswith("C:\\Setup\\") for _, path in app.programs):
        for path in shelf.check(folder/"setup").iterdir():                # the installer has done its work
            shutil.rmtree(path) if path.is_dir() and not path.is_symlink() else path.unlink()
    if app.name.startswith(UNNAMED) and app.programs[0][0] != app.name:
        old, name = shelf.files/app.name, shelf.free(app.programs[0][0])
        if old.is_dir() and not (shelf.files/name).exists():
            old.rename(shelf.files/name)
        app.name = name
    app.ready = True
    shelf.save(app)
    return "added"


class Controller:
    def __init__(self, home=None):
        self.shelf = Shelf(home or Path.home())
        self.children, self.sizes = {}, {}
        self.icons = self.ticket = None
        self.next_launch, self.wine = 0, ""

    def open(self, folder):
        self.icons = folder/"icons"
        self.icons.mkdir(mode=0o700)

    def timeout(self):
        return 1 if self.children else None

    def close(self):
        self.ticket = None
        for child, folder, _ in self.children.values():
            if child.poll() is None:
                stop(child)
            folder.cleanup()
        self.children.clear()

    def busy(self, identifier):
        """Whether the app still saves its settings after its window has gone."""
        try:
            with (self.shelf.folder(identifier)/"lock").open("w") as lock:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            return False
        except BlockingIOError:
            return True
        except OSError:
            return False

    def reap(self):
        """Returns the results of apps that have ended."""
        ended = []
        for identifier, (child, folder, setup) in list(self.children.items()):
            if child.poll() is None or self.busy(identifier):
                continue
            del self.children[identifier]
            folder.cleanup()
            self.sizes.pop(identifier, None)
            result = "closed"
            if setup:
                try:
                    result = finish(self.shelf, identifier)
                except (OSError, ValueError, KeyError):
                    result = "failed"
                if result != "added":
                    self.discard(identifier)
            ended.append(result)
        return ended

    def discard(self, identifier):
        """A folder of an app that never came to be. It was made moments ago and holds only a copy of the setup."""
        folder = self.shelf.check(self.shelf.folder(identifier))
        shutil.rmtree(folder, ignore_errors=True)

    def version(self):
        """Of Wine, or nothing without it."""
        if not self.wine:
            try:
                path = Path("/usr/bin/wine").resolve()
                if path.stat().st_uid != os.geteuid() and Path("/usr/bin/Xwayland").exists():
                    self.wine = re.sub("[^0-9.]", "", output([str(path), "--version"], timeout=3, env={"PATH": "/usr/bin"}).decode().split()[0])
            except (OSError, ValueError, IndexError, subprocess.SubprocessError):
                pass
        return self.wine

    def size(self, app):
        if app.id not in self.sizes:
            total = 0
            for place, _, names in os.walk(self.shelf.folder(app.id)):
                for name in names:
                    try:
                        total += os.lstat(os.path.join(place, name)).st_blocks*512
                    except OSError:
                        continue
            self.sizes[app.id] = total//1_000_000
        return self.sizes[app.id]

    def icon(self, key, app, path):
        """Read in a sandbox of its own that has only this one file."""
        target = self.icons/(key+".png") if self.icons else None
        file = inner(self.shelf.folder(app.id)/"prefix", path)
        if path.startswith("C:\\Setup\\"):
            file = self.shelf.folder(app.id)/"setup"/path[9:]
        if not target or target.exists() or not file or not file.is_file():
            return
        data = b""
        try:
            args = sandbox(self.shelf.etc, None, None)
            data = subprocess.run([*args, "--ro-bind", str(file), "/run/program", "--", "/usr/bin/python3", "-I", "/run/inside.py", "icon", "/run/program"],
                                  stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=8).stdout
        except (OSError, subprocess.SubprocessError):
            pass
        if data[:8] == b"\x89PNG\r\n\x1a\n" and len(data) <= 200_000:
            (self.icons/"next").write_bytes(data)
            os.replace(self.icons/"next", target)

    def status(self, result, nonce=""):
        rows = [result+"\t"+nonce, "wine\t"+self.version()]
        for app in self.shelf.all():
            state = "setup" if not app.ready else "open" if app.id in self.children else "ready"
            rows.append("\t".join(("app", app.id, app.name, state, str(int(app.internet)), str(int(app.sound)), str(self.size(app)) if app.ready else "0",str(int(app.mic)),str(int(app.system)))))
            for n, (name, path) in enumerate(app.programs if app.ready else ()):
                key = f"win-{app.id}-{n}"
                self.icon(key, app, path)
                process = path.rsplit("\\",1)[-1].rsplit("/",1)[-1].rsplit(".",1)[0]
                rows.append("\t".join(("program", key, name, "".join(c for c in process if c.isprintable())[:64])))
        for key, (path, info) in offers(self.shelf.home).items():
            place = "" if path.parent == self.shelf.home/"Downloads" else path.parent.name[:60]+" › "
            rows.append("\t".join(("file", key, place+path.name[:120], str(max(1, info.st_size//1_000_000)))))
        return "\n".join(rows)+"\n"

    def start(self, app, what):
        if os.getenv("PACIFIC_TEST") == "1" or os.geteuid() == 0 or app.id in self.children or time.monotonic() < self.next_launch:
            raise PermissionError
        self.next_launch = time.monotonic()+1
        folder = tempfile.TemporaryDirectory(prefix="pacific-windows-", dir=os.environ["XDG_RUNTIME_DIR"])
        env = {"PATH": "/usr/bin", "HOME": str(self.shelf.home), "LANG": os.getenv("LANG", "C.UTF-8"), "XDG_RUNTIME_DIR": folder.name, "XDG_SESSION_TYPE": "wayland",
               "WLR_BACKENDS": "wayland", "WLR_WL_OUTPUTS": "1", "WAYLAND_DISPLAY": display(), "WLR_XWAYLAND": "/usr/bin/Xwayland",
               "XCURSOR_THEME": "Pacific", "XCURSOR_SIZE": "24"}
        try:
            child = subprocess.Popen(["/usr/bin/python3", "-I", str(HERE/"host/apps/x11_app.py"), str(HERE/"labwc-windows"), "Windows · "+app.name,
                                      "/usr/bin/python3", "-I", str(HERE/"host/apps/windows_service.py"), "run", app.id, what], cwd="/", env=env,
                                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        except BaseException:
            folder.cleanup()
            raise
        self.children[app.id] = child, folder, what == "setup"
        audit("exception_started")

    def remove(self, app):
        if app.id in self.children:
            raise PermissionError
        folder = self.shelf.check(self.shelf.folder(app.id))
        # Into the Trash, so that it can come back. The files that it shared with the person stay where they are.
        output(["/usr/bin/gio", "trash", str(folder)], timeout=20, env={k: os.environ[k] for k in ("HOME", "XDG_RUNTIME_DIR", "XDG_DATA_HOME") if k in os.environ})
        self.sizes.pop(app.id, None)

    def handle(self, packet, stopped):
        ended = self.reap()
        if packet == b"timeout":
            return self.status(ended[-1]) if ended else None
        ticket, self.ticket = self.ticket, None
        try:
            verb, *rest = packet.decode("ascii").split(" ")
            if stopped():
                raise PermissionError
            if verb == "list" and not rest:
                return self.status("refresh")
            if verb == "review" and len(rest) == 1:
                if rest[0] not in offers(self.shelf.home) or not self.version():
                    raise PermissionError
                self.ticket = rest[0], secrets.token_hex(16), time.monotonic()+120
                return self.status("review", self.ticket[1])
            if verb == "setup" and len(rest) == 3:
                key, nonce, choice = rest
                if not ticket or ticket[0] != key or ticket[1] != nonce or time.monotonic() > ticket[2] or choice not in ("internet", "offline"):
                    raise PermissionError
                path, _ = offers(self.shelf.home)[key]
                needed = weight(path, self.shelf.home)*3+1_500_000_000
                if shutil.disk_usage(self.shelf.home).free < needed:
                    return self.status("full")
                app = self.shelf.create(path, choice == "internet")
                try:
                    self.start(app, "setup")
                except BaseException:
                    self.discard(app.id)
                    raise
                return self.status("setup")
            if verb == "open" and len(rest) == 1:
                found = re.fullmatch("win-([0-9a-f]{16})-([0-9]{1,2})", rest[0])
                app = self.shelf.load(found[1]) if found else None
                if not app or not app.ready or int(found[2]) >= len(app.programs):
                    raise PermissionError
                if app.id in self.children:
                    return self.status("running")
                self.start(app, found[2])
                return self.status("started")
            if verb == "set" and len(rest) == 3 and rest[1] in ("internet", "sound", "mic", "system") and rest[2] in ("on", "off"):
                app = self.shelf.load(rest[0])
                setattr(app, rest[1], rest[2] == "on")
                self.shelf.save(app)
                return self.status("changed" if app.id in self.children else "refresh")
            if verb == "remove" and len(rest) == 1:
                self.remove(self.shelf.load(rest[0]))
                return self.status("removed")
            raise PermissionError
        except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError, plistlib.InvalidFileException):
            audit("launch_denied")
            return self.status("denied")


if __name__ == "__main__":
    if len(sys.argv) != 4 or sys.argv[1] != "run":
        sys.exit(2)
    sys.exit(run(*sys.argv[2:]))
