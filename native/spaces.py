#!/usr/bin/python3 -I
"""A space of its own for each outside app: what it may reach, and the walls around that.

    spaces.py open APP [WORD…]      starts an app in its space. One that is open already gets the words there: a link, or a file
    spaces.py list                  is a short helper of its own: one line of JSON for each launcher on this computer

Without walls every program has all rights of the account: it can read each password, key, letter and photo. In its space an app has

* a home folder of its own, in ~/.local/share/pacific-spaces. The folders that belong to the app itself, such as a browser's profile,
  are the real ones at their usual place, so nobody has to sign in again and nothing moves when the walls go up or down.
* the person's files, depending on its level: “closed” is Downloads only, “files” adds the personal folders and drives. Any other file
  arrives when the person chooses it in the Open panel, in Finder or by drag and drop, through the system's document service.
* the desktop without the powers of a desktop: it can't take pictures of the screen, type into other apps or read the clipboard history.
* the session bus for messages, file panels and links, and of the saved passwords only its own (space_keys.py).
* the internet, sound and the graphics card, as before.

“full” means no walls. That is where tools for the computer, for programming and Pacific's own apps are, until they can ask for what they need.
app_service.py writes down which apps there are. Nothing in a space can change that list, the levels or this program."""
from contextlib import contextmanager
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import secrets
import select
import shlex
import shutil
import signal
import socket
import stat
import subprocess
import sys
import time
from urllib.parse import quote, unquote, urlsplit

HERE = Path(__file__).resolve().parent
LEVELS = ("closed", "files", "full")
PERSONAL = ("Desktop", "Documents", "Downloads", "Music", "Pictures", "Videos")
HOST = "pacific-space"
AGENT = "/run/space/inside.py"
BROWSER = "org.pacific.WebBrowser"      # Pacific's own. It asks Finder's panel for files without the system's service in between
NATIVE = ".local/share/pacific-native"  # Native's Finder keeps the person's files here
WORDS = 65536               # bytes that one request may bring to an app that is open

# What a launcher says about its app decides, until the person does.
TOOLS = frozenset("System Settings DesktopSettings PackageManager TerminalEmulator FileManager FileTools Monitor Security Development IDE Debugger".split())
APART = frozenset("Network WebBrowser Email InstantMessaging Chat IRCClient Telephony VideoConference News P2P Game".split())
CALLS = frozenset("WebBrowser InstantMessaging Chat Telephony VideoConference".split())        # these use the camera and security keys
OTHERS = frozenset("steam lutris heroic bottles wine playonlinux protonuprqt gamescope".split())     # start other people's programs, from many places
AGENTS = frozenset("claude claudedesktop codex chatgpt opencode gemini".split())                    # work in the person's projects
OWN_WALLS = frozenset(("flatpak", "snap"))

BASES = (".config", ".local/share", ".local/state", ".cache", "")
# Folders whose names don't say to which app they belong. All others are found by the name.
KNOWN = {"firefox": (".mozilla", ".config/mozilla", ".cache/mozilla"), "brave": (".config/BraveSoftware", ".cache/BraveSoftware"),
         "obs": (".config/obs-studio",), "webbrowser": (".local/share/pacific-browser", ".config/pacific-browser", ".cache/pacific-browser")}
SCHEMAS = {"firefox": ("mozilla.firefox",)}
KEYS = {"googlechrome": ("chrome",), "microsoftedge": ("msedge", "edge"), "brave": ("brave",)}
# Never an app's own, whatever it calls itself.
NEVER = re.compile("(pacific|nautica|claude|codex|kube|docker|podman|gcloud|bash|zsh|gtk[0-9]|mimeapps).*|ssh|gnupg|pki|keyrings?|passwordstore|kwalletd?|aws|azure|gh|"
                   "git|systemd|autostart|dconf|mozilla|local|config|cache|share|state|applications|profile|trash|flatpak|var|menus|npm|cargo")
VAGUE = frozenset("app apps desktop client browser main linux gui bin studio editor player viewer launcher the".split())
LOOKS = (".config/gtk-3.0", ".config/gtk-4.0", ".config/fontconfig", ".config/qt5ct", ".config/qt6ct", ".config/Kvantum", ".config/user-dirs.dirs",
         ".config/user-dirs.locale", ".local/share/fonts", ".local/share/icons", ".local/share/themes", ".fonts", ".icons", ".themes")
SHARED = (".local", ".local/bin", ".local/share", ".local/lib", ".local/opt", ".config", ".cache", "Applications", "Projects", "opt", "apps", *PERSONAL)
VARIABLES = re.compile("LANG|LC_[A-Z]+|PATH|XDG_CURRENT_DESKTOP|XDG_SESSION_TYPE|XDG_DATA_DIRS|XCURSOR_(THEME|SIZE)|MOZ_ENABLE_WAYLAND|"
                       "ELECTRON_OZONE_PLATFORM_HINT|QT_[A-Z_]+|GTK_(USE_PORTAL|CSD)|DISPLAY")
REFUSED = """acct add_key bpf clock_adjtime clock_settime delete_module fanotify_init finit_module init_module ioperm iopl kcmp kexec_file_load
 kexec_load keyctl lookup_dcookie move_pages name_to_handle_at open_by_handle_at perf_event_open pidfd_getfd quotactl quotactl_fd
 reboot request_key setdomainname sethostname settimeofday swapoff swapon syslog uselib userfaultfd vhangup""".split()


class Closed(Exception):
    """Why an app can't start in its space, in words for the person."""


def plain(text):
    return re.sub(r"[^a-z0-9]", "", text.casefold())


def slug(launcher):
    return re.sub(r"[^A-Za-z0-9]", "_", launcher)[:80]+"_"+hashlib.sha256(launcher.encode()).hexdigest()[:8]


def program(app):
    """What really starts: some launchers set a variable first."""
    argv = app["argv"]
    if Path(argv[0]).name == "env":
        argv = [w for w in argv[1:] if "=" not in w and not w.startswith("-")] or argv
    return Path(argv[0])


def names(app):
    """What the app's own folders may be called, without signs and capitals."""
    called = re.sub(r"\.(appimage|sh|py|bin)$", "", program(app).name, flags=re.I)
    found = {app["launcher"], app["launcher"].rpartition(".")[2], called, app["name"]}
    found |= {re.sub(r"[-_ ](stable|beta|bin|desktop|browser|wayland|x11|gtk|qt)$", "", f, flags=re.I) for f in found}
    return {plain(f) for f in found if len(plain(f)) > 1 and plain(f) not in VAGUE}


def usual(app, home):
    """The level before the person decides, and the reason for “full”."""
    first, kinds, called = Path(os.path.realpath(program(app))), set(app["kinds"]), names(app)
    if fixed(app):
        return "full", "Has walls of its own"
    if app["launcher"] != BROWSER and (app["launcher"].startswith(("local.pacific.", "org.pacific.", "local.app.", "local.swift.")) or
                                                        any(w.startswith(("/usr/lib/pacific-", "/usr/bin/pacific")) for w in app["argv"])):
        return "full", "Made for this desktop"
    if called & AGENTS:
        return "full", "Works in your projects"
    if called & OTHERS or program(app).name.startswith("wine"):
        return "full", "Starts other programs"
    if any(inside(Path(w), home) for w in (str(first), *app["argv"][1:]) if w.startswith("/")) and first.suffix.lower() != ".appimage":
        return "full", "Your own app"
    if kinds & TOOLS:
        return "full", "A tool for the computer"
    return ("closed" if (kinds & APART or not kinds) and app["launcher"] != BROWSER else "files"), ""


def fixed(app):
    """Whether walls make no sense for it."""
    return program(app).name in OWN_WALLS


def inside(path, folder):
    return path != folder and path.is_relative_to(folder)


# ------------------------------------------------------------------ what the person chose

def choices(home):
    from safety import bounded_file
    try:
        found = json.loads(bounded_file(home/".config/pacific-spaces.json", 262144))
        return {k: v for k, v in found.items() if isinstance(k, str) and v in LEVELS}
    except (OSError, ValueError, AttributeError):
        return {}


def choose(home, launcher, level):
    """Keeps a level. None goes back to the usual one."""
    found = choices(home)
    if level is None:
        found.pop(launcher, None)
    elif level in LEVELS:
        found[launcher] = level
    else:
        raise ValueError
    save(home/".config/pacific-spaces.json", json.dumps(found, indent=1, sort_keys=True))


def level(app, home, chosen=None):
    return "full" if fixed(app) else (choices(home) if chosen is None else chosen).get(app["launcher"]) or usual(app, home)[0]


def save(path, text):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    part = path.with_name("."+path.name+secrets.token_hex(4))
    with open(part, "x", opener=lambda p, f: os.open(p, f, 0o600)) as out:
        out.write(text)
    part.replace(path)


# ------------------------------------------------------------------ the list, and launchers for other programs

def rooms():
    return Path(f"/run/user/{os.getuid()}/pacific-spaces")


def private(folder):
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    info = folder.lstat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid():
        raise PermissionError(folder)
    if info.st_mode & 0o077:
        folder.chmod(0o700)
    return folder


def place(line):
    """The command of a launcher, where it takes files or links, and whether it wants them as links."""
    from shared_apps import words as plain_words
    parts = shlex.split(line)
    spot = next((i for i, w in enumerate(parts) if re.fullmatch("%[fFuU]", w)), None)
    argv = plain_words(line)
    if spot is None:
        return argv, len(argv), False
    return argv, sum(not re.fullmatch("%[a-zA-Z]", w) for w in parts[:spot]), parts[spot] in ("%u", "%U")


def listing():
    """Every launcher, also those that no menu shows: a link or a file may still open them."""
    from gi.repository import Gio
    for info in Gio.AppInfo.get_all():
        launcher, home = (info.get_id() or "").removesuffix(".desktop"), os.environ["HOME"]
        try:
            argv, spot, uri = place(info.get_commandline() or "")
            argv[0] = shutil.which(argv[0])
        except ValueError:
            continue
        if argv[0] and launcher:
            folder = info.get_string("Path") or home
            print(json.dumps(dict(launcher=launcher, name=info.get_name() or launcher, argv=argv, spot=spot, uri=uri, file=info.get_filename() or "",
                                  folder=folder if os.path.isdir(folder) else home, kinds=[k for k in (info.get_categories() or "").split(";") if k])))


def scan(home):
    """All of them by launcher, or nothing if the helper fails. Then links and files open the way they did before."""
    from app_service import interpreter
    from safety import output
    import shared_apps
    env = {k: os.environ[k] for k in ("LANG", "XDG_DATA_DIRS") if k in os.environ}
    found = {}
    for line in output([interpreter(), "-I", "-B", str(HERE/"spaces.py"), "list"], timeout=5,
                       env={**env, "HOME": str(home), "PATH": shared_apps.search(home), "XDG_CURRENT_DESKTOP": shared_apps.DESKTOP}).decode().splitlines()[:2000]:
        app = json.loads(line)
        if os.path.isabs(app["argv"][0]) and os.path.isabs(app["folder"]) and re.fullmatch(r"[^/\0\s]{1,200}", app["launcher"]):
            found[app["launcher"]] = app
    return found


def publish(apps, env, home):
    """Writes down the apps for “open”. The file service and tools without walls get launchers that come through here, so a link that
    another program opens doesn't start a second browser outside its space."""
    folder = private(rooms())
    save(folder/"apps.json", json.dumps({"env": env, "apps": {a["launcher"]: a for a in apps}}))
    place, chosen, wanted = private(folder/"launchers")/"applications", choices(home), set()
    place.mkdir(mode=0o700, exist_ok=True)
    for app in apps:
        if level(app, home, chosen) == "full" or not app.get("file") or not re.fullmatch(r"[\w.-]{1,200}", app["launcher"], re.A):
            continue
        try:
            text = redirect(Path(app["file"]).read_text("utf-8"), app["launcher"])
        except (OSError, ValueError):
            continue
        wanted.add(app["launcher"]+".desktop")
        target = place/(app["launcher"]+".desktop")
        if not target.is_file() or target.read_text("utf-8") != text:
            save(target, text)
    for old in place.iterdir():
        if old.name not in wanted:
            old.unlink()


def redirect(text, launcher):
    """The launcher with another command. Its extra actions go, as they have commands of their own."""
    lines, entry = [], False
    for line in text.splitlines():
        if line.startswith("["):
            entry = line.strip() == "[Desktop Entry]"
        if entry and not re.match(r"(Exec|TryExec|Path|DBusActivatable|Actions)\s*=", line):
            lines.append(line)
    if "[Desktop Entry]" not in lines:
        raise ValueError
    at = lines.index("[Desktop Entry]")+1
    return "\n".join([*lines[:at], f"Exec=/usr/bin/python3 -I -B {HERE}/spaces.py open {launcher} %U", *lines[at:]])+"\n"


def listed(launcher):
    from safety import bounded_file
    found = json.loads(bounded_file(rooms()/"apps.json", 4*1024*1024))
    return found["apps"][launcher], found["env"]


def words(app, extra):
    """The command, with a link or a file at the place that the launcher has for it."""
    argv, spot = list(app["argv"]), app.get("spot", -1)
    spot = len(argv) if not 0 < spot <= len(argv) else spot
    return argv[:spot]+list(extra)+argv[spot:]


# ------------------------------------------------------------------ folders

def owned(path):
    try:
        info = path.lstat()
    except OSError:
        return False
    return stat.S_ISDIR(info.st_mode) and info.st_uid == os.getuid()


def within(room, relative):
    """The entries of a folder in the private home, reached through folders only. The app may have put links there."""
    at = room
    for part in Path(relative).parts:
        at = at/part
        if not owned(at):
            return []
    return list(at.iterdir())


def belongs(name, called):
    return plain(name) in called and not NEVER.fullmatch(plain(name))


def own(app, home):
    """The app's own folders, relative to the home folder. A link to another place counts, because only the person can have made it there."""
    called, found = names(app), []
    for key in called & KNOWN.keys():
        found += [f for f in KNOWN[key] if (home/f).is_dir()]
    for base in BASES:
        try:
            entries = sorted(os.scandir(home/base), key=lambda e: e.name)
        except OSError:
            continue
        found += [os.path.join(base, e.name) for e in entries if (base or e.name.startswith(".")) and belongs(e.name, called) and e.is_dir()]
    return list(dict.fromkeys(found))


def adopt(app, home, room):
    """What a new app made in its private home moves to the usual place, so it is still there without walls. Only folders with its name."""
    called = names(app)
    for base in BASES:
        for entry in within(room, base):
            relative = os.path.join(base, entry.name)
            wanted = belongs(entry.name, called) or any(relative in KNOWN[k] for k in called & KNOWN.keys())
            if (base or entry.name.startswith(".")) and wanted and owned(entry) and not os.path.lexists(home/relative) and any(entry.iterdir()):
                try:
                    (home/relative).parent.mkdir(mode=0o700, parents=True, exist_ok=True)
                    entry.rename(home/relative)
                except OSError:
                    continue


def copy_settings(app, home, room):
    """Some apps keep their settings in one file and replace it as a whole, which a shown file can't take. They get a copy, once."""
    called = names(app)
    for entry in (home/".config").iterdir() if (home/".config").is_dir() else ():
        stem = re.sub(r"(rc|\.conf|\.ini|\.json|\.toml|\.ya?ml)$", "", entry.name)
        if stem != entry.name and belongs(stem, called) and entry.is_file() and not entry.is_symlink() and entry.stat().st_size < 1 << 20:
            spot(room, ".config")
            if not os.path.lexists(target := room/".config"/entry.name):
                shutil.copy2(entry, target)


def spot(room, relative, file=False):
    """A place in the private home for something to be shown at. The app could have put a link there while it ran; none is followed."""
    at = room
    parts = Path(relative).parts
    for i, part in enumerate(parts):
        at = at/part
        last = file and i == len(parts)-1
        try:
            mode = at.lstat().st_mode
            if stat.S_ISREG(mode) if last else stat.S_ISDIR(mode):
                continue
            if stat.S_ISDIR(mode):
                raise Closed(f"“{relative}” in the app’s own home is in the way.")
            at.unlink()
        except FileNotFoundError:
            pass
        at.touch(0o600) if last else at.mkdir(0o700)


def program_places(app, home):
    """An app that lives in the home folder brings its program along: the file, or the folder that is only its own."""
    found = []
    for word in (app["argv"][0], *app["argv"][1:]):
        path = Path(word)
        if not word.startswith("/") or ".." in path.parts or not inside(path, home) or not path.exists():
            continue
        top = path.relative_to(home).parts[0]
        if top not in SHARED and NEVER.fullmatch(plain(top)):
            continue
        while path.parent != home and str(path.parent.relative_to(home)) not in SHARED:
            path = path.parent
        found.append(path)
    return list(dict.fromkeys(found))


def shares(app, level, home):
    """The person's files that this level opens."""
    wanted = [*PERSONAL, *(f"{NATIVE}/{f}" for f in (*PERSONAL, "Screenshots"))] if level == "files" else ["Downloads"]
    return [home/f for f in wanted if (home/f).is_dir()]


def stale(folder, open_outside=True):
    """Chromium's lock names the computer and the process. One that a crash left would keep the app closed in its space."""
    lock = folder/"SingletonLock"
    try:
        computer, _, number = os.readlink(lock).rpartition("-")
    except OSError:
        return
    if computer not in (os.uname().nodename, HOST) or not number.isdigit():
        return
    if computer != HOST and Path("/proc", number).exists():
        raise Closed("It is open outside its space. Quit it first.")
    for name in ("SingletonLock", "SingletonSocket", "SingletonCookie"):
        (folder/name).unlink(missing_ok=True)


# ------------------------------------------------------------------ the walls

def calls(nested):
    """The system calls that no app needs. Browsers build a sandbox inside this one, so they may still make namespaces."""
    from pax_box import EPERM, ENOSYS, build
    refused = dict.fromkeys(REFUSED, EPERM) | dict.fromkeys(("io_uring_setup", "io_uring_enter", "io_uring_register"), ENOSYS)
    return build(refused, both=True, namespaces=nested)


def graphics():
    args = ["--dev-bind-try", "/dev/dri", "/dev/dri", "--dev-bind-try", "/dev/kfd", "/dev/kfd"]
    for node in sorted(Path("/dev").glob("nvidia*")):
        args += ["--dev-bind-try", str(node), str(node)]
    for module in sorted(Path("/sys/module").glob("nvidia*")):
        args += ["--ro-bind-try", str(module), str(module)]
    return args


def devices(app):
    """Cameras and security keys for browsers and calls, controllers for games. Never keyboards and mice."""
    kinds, found = set(app["kinds"]), []
    if kinds & CALLS:
        found += [*Path("/dev").glob("video*"), *Path("/dev").glob("media*"), *Path("/dev").glob("hidraw*")]
    if "Game" in kinds:
        for node in Path("/dev/input").glob("*"):
            try:
                number = node.stat().st_rdev
                known = Path(f"/run/udev/data/c{os.major(number)}:{os.minor(number)}").read_text()
            except OSError:
                continue
            if "E:ID_INPUT_JOYSTICK=1" in known and "E:ID_INPUT_KEYBOARD=1" not in known:
                found.append(node)
    return [w for node in found if os.access(node, os.R_OK) for w in ("--dev-bind-try", str(node), str(node))]


def system():
    """The programs, their settings and what they need to know about the computer. All of it can only be read."""
    args = ["--ro-bind", "/usr", "/usr", "--ro-bind", "/etc", "/etc", "--ro-bind-try", "/opt", "/opt", "--ro-bind-try", "/nix", "/nix"]
    for name in ("/bin", "/sbin", "/lib", "/lib64", "/lib32"):
        if os.path.islink(name):
            args += ["--symlink", os.readlink(name), name]
        elif os.path.isdir(name):
            args += ["--ro-bind", name, name]
    return args


def walls(app, level, home, room, place, env, filt, info, agent, argv):
    from app_service import interpreter
    from registry import REGISTRY, executable
    runtime = f"/run/user/{os.getuid()}"
    args = [executable(REGISTRY["bwrap"]), "--unshare-user", "--unshare-pid", "--unshare-ipc", "--unshare-uts", "--unshare-cgroup-try", "--hostname", HOST,
            "--die-with-parent", "--new-session", "--cap-drop", "ALL", "--clearenv", *system(),
            "--proc", "/proc", "--dev", "/dev", "--perms", "1777", "--tmpfs", "/tmp", "--dir", "/var", "--symlink", "../tmp", "/var/tmp",
            "--ro-bind-try", "/var/cache/fontconfig", "/var/cache/fontconfig", "--tmpfs", "/run", "--perms", "0700", "--dir", runtime]
    for folder in ("block", "bus", "class", "dev", "devices"):
        args += ["--ro-bind-try", "/sys/"+folder, "/sys/"+folder]
    # Names of other computers, printers and what is plugged in.
    for folder in ("/run/systemd/resolve", "/run/NetworkManager", "/run/cups", "/run/udev"):
        args += ["--ro-bind-try", folder, folder]
    args += [*graphics(), *devices(app), "--bind", str(room), str(home)]

    def show(source, relative, write=True, file=False):
        spot(room, relative, file)
        args.extend(("--bind" if write else "--ro-bind", os.path.realpath(source), str(home/relative)))
    for relative in LOOKS:
        if (home/relative).exists():
            show(home/relative, relative, False, (home/relative).is_file())
    for flags in sorted((home/".config").glob("*-flags.conf")):
        show(flags, ".config/"+flags.name, False, True)
    for path in program_places(app, home):
        show(path, path.relative_to(home), False, path.is_file())
    for path in shares(app, level, home):
        show(path, path.relative_to(home))
    for relative in own(app, home):
        show(home/relative, relative)
    if level == "files":
        args += ["--bind-try", f"/run/media/{home.name}", f"/run/media/{home.name}"]
    for source, name in (("bus", "bus"), ("wayland", "wayland-0")):
        if (place/source).exists():
            args += ["--ro-bind", str(place/source), f"{runtime}/{name}"]
    sound = env.get("PULSE_SERVER", "").removeprefix("unix:") or runtime+"/pulse/native"
    if Path(sound).exists():
        args += ["--ro-bind", sound, runtime+"/pulse/native"]
    if Path(runtime, "doc/by-app").is_dir():
        args += ["--bind", f"{runtime}/doc/by-app/{identity(app)}", runtime+"/doc"]
    inner = {k: v for k, v in env.items() if VARIABLES.fullmatch(k)}
    inner.update(HOME=str(home), USER=home.name, LOGNAME=home.name, XDG_RUNTIME_DIR=runtime, WAYLAND_DISPLAY="wayland-0", NO_AT_BRIDGE="1",
                 DBUS_SESSION_BUS_ADDRESS=f"unix:path={runtime}/bus", PULSE_SERVER=f"unix:{runtime}/pulse/native", GSETTINGS_BACKEND="keyfile", GIO_USE_VFS="local")
    if screen := re.fullmatch(r":(\d{1,3})", inner.get("DISPLAY", "")):
        x11 = "/tmp/.X11-unix/X"+screen[1]
        args += ["--ro-bind", x11, x11]
        inner.update(DISPLAY="unix:"+x11, QT_X11_NO_MITSHM="1")
    else:
        inner.pop("DISPLAY", None)
    if app["launcher"] == BROWSER:
        inner["PACIFIC_NATIVE_PANEL"] = "1"
    if argv[0].lower().endswith(".appimage"):
        inner["APPIMAGE_EXTRACT_AND_RUN"] = "1"         # it can't mount itself here
    for key, value in inner.items():
        args += ["--setenv", key, value]
    folder = app["folder"] if app["folder"].startswith(("/usr/", "/opt/")) else str(home)
    return args+["--ro-bind", str(HERE/"spaces_inside.py"), AGENT, "--seccomp", str(filt), "--info-fd", str(info), "--chdir", str(home),
                 "--", interpreter(), "-I", "-S", "-B", AGENT, str(agent), folder, *argv]


# ------------------------------------------------------------------ the desktop around it

def identity(app):
    return "local.pacific.space."+slug(app["launcher"])


def rules(app):
    """The names on the session bus. The portals ask the person themselves, and know the app by identity()."""
    allowed = ["--call=org.freedesktop.portal.Desktop=*", "--broadcast=org.freedesktop.portal.Desktop=@/org/freedesktop/portal/*",
               "--call=org.freedesktop.portal.Documents=*", "--broadcast=org.freedesktop.portal.Documents=@/org/freedesktop/portal/*",
               "--talk=org.freedesktop.portal.IBus", "--talk=org.freedesktop.portal.Fcitx", "--talk=org.freedesktop.Notifications",
               "--talk=org.freedesktop.ScreenSaver", "--talk=org.freedesktop.FileManager1", "--talk=org.kde.StatusNotifierWatcher",
               "--own=org.kde.StatusNotifierItem.*",
               "--call=org.freedesktop.secrets=*@/org/freedesktop/secrets/*", "--call=org.freedesktop.secrets=*@/org/freedesktop/secrets",
               "--broadcast=org.freedesktop.secrets=@/org/freedesktop/secrets/*"]
    called = names(app)
    for word in {app["launcher"], program(app).name, *called}:
        if re.fullmatch(r"[A-Za-z_][\w-]*", word):
            allowed += [f"--own=org.mpris.MediaPlayer2.{word}", f"--own=org.mpris.MediaPlayer2.{word}.*"]
    if re.fullmatch(r"[A-Za-z_][\w-]*(\.[A-Za-z_][\w-]*){2,}", app["launcher"]) and not app["launcher"].startswith(("org.freedesktop.", "org.gtk.")):
        allowed += [f"--own={app['launcher']}", f"--own={app['launcher']}.*", "--own=org.mpris.MediaPlayer2."+app["launcher"]]
    if "firefox" in called:
        allowed.append("--own=org.mozilla.*")
    if app["launcher"] == BROWSER:
        from filepanel_service import BUS, FACE, PATH
        allowed += [f"--call={BUS}={FACE}.*@{PATH}", f"--call={BUS}=org.freedesktop.impl.portal.Request.Close@{PATH}/request/*"]
    return allowed


def flatpak_info(app, number):
    """The portals know apps in walls by this file. It is only around the bus connection: the app itself shouldn't take this for Flatpak."""
    return f"[Application]\nname={identity(app)}\nruntime=runtime/local.pacific.Space/x86_64/1\n\n[Instance]\ninstance-id={number}\n\n[Context]\nshared=network;\n"


def data(text):
    fd = os.memfd_create("pacific-space", 0)
    os.write(fd, text.encode())
    os.lseek(fd, 0, 0)
    return fd


def bus(app, place, address, number):
    """The filtered bus: xdg-dbus-proxy in a small sandbox, which carries the app's identity, and the password filter in front of it."""
    from app_service import trusted
    from registry import REGISTRY, executable
    import space_keys
    kept, ready, told = data(flatpak_info(app, number)), *os.pipe()
    os.set_inheritable(told, True)
    path = address.removeprefix("unix:path=").partition(",")[0]
    try:
        child = subprocess.Popen(
            [executable(REGISTRY["bwrap"]), "--unshare-all", "--die-with-parent", "--new-session", "--cap-drop", "ALL", *system(), "--proc", "/proc", "--dev", "/dev",
             "--bind", str(place), str(place), "--ro-bind", path, "/run/account-bus", "--ro-bind-data", str(kept), "/.flatpak-info",
             "--", trusted("/usr/bin/xdg-dbus-proxy"), f"--fd={told}", "unix:path=/run/account-bus", str(place/"proxy"), "--filter", *rules(app)],
            pass_fds=(kept, told), env={"PATH": "/usr/bin"}, cwd="/", stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, process_group=0)
    finally:
        os.close(kept)
        os.close(told)
    if not select.select([ready], [], [], 5)[0] or os.read(ready, 1) != b"x":
        os.close(ready)
        child.kill()
        raise Closed("Its connection to the desktop didn’t start.")
    called = names(app)
    keys = space_keys.Keys(app["launcher"], called | {w for k in called & KEYS.keys() for w in KEYS[k]}, [s for k in called & SCHEMAS.keys() for s in SCHEMAS[k]])
    return child, ready, space_keys.serve(place/"bus", place/"proxy", keys)


def screen(app, place, display, number):
    """A socket whose clients the window server knows as sandboxed. It shows them nothing but windows of their own: no pictures of the
    screen, no keys for other apps, no clipboard manager. Without that part in the server it is the ordinary socket."""
    from pywayland.client import Display
    from pywayland.protocol.security_context_v1 import WpSecurityContextManagerV1
    here = Display(display)
    here.connect()
    try:
        found = []
        registry = here.get_registry()
        registry.dispatcher["global"] = lambda r, name, kind, version: found.append(name) if kind == WpSecurityContextManagerV1.name else None
        here.roundtrip()
        if not found:
            return None
        listener = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM | socket.SOCK_CLOEXEC)
        listener.bind(str(place/"wayland"))
        listener.listen(32)
        theirs, keep = os.pipe()
        context = registry.bind(found[0], WpSecurityContextManagerV1, 1).create_listener(listener.fileno(), theirs)
        context.set_sandbox_engine("local.pacific.Native")
        context.set_app_id(identity(app))
        context.set_instance_id(number)
        context.commit()
        here.roundtrip()
        listener.close()
        os.close(theirs)
        return keep             # the server listens until this ends
    finally:
        here.disconnect()


@contextmanager
def instance(number):
    """Where the portals look up a sandbox by its number, in the form that Flatpak has."""
    folder = private(Path(f"/run/user/{os.getuid()}/.flatpak"))/number
    folder.mkdir(mode=0o700)
    lock = os.open(folder/".ref", os.O_RDWR | os.O_CREAT | os.O_CLOEXEC, 0o600)
    fcntl.lockf(lock, fcntl.LOCK_SH)
    try:
        yield folder
    finally:
        os.close(lock)
        shutil.rmtree(folder, ignore_errors=True)


def documents(address):
    """The document service, started if it has to be. None without it: then files only reach the app through its folders."""
    from gi.repository import Gio, GLib
    flags = Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION
    try:
        connection = Gio.DBusConnection.new_for_address_sync(address, flags, None, None)

        def ask(method, args=None, files=None):
            return connection.call_with_unix_fd_list_sync("org.freedesktop.portal.Documents", "/org/freedesktop/portal/documents", "org.freedesktop.portal.Documents",
                                                          method, args, None, Gio.DBusCallFlags.NONE, 5000, files, None)[0]
        ask("GetMountPoint")
        return ask
    except GLib.Error:
        return None


def shown(app, level, home, word, ask):
    """A link stays as it is. A file is called by the name that it has inside, and the document service hands it over if the app doesn't see it yet."""
    from gi.repository import Gio, GLib
    link = urlsplit(word)
    if link.scheme and link.scheme != "file" or not (link.scheme == "file" or word.startswith("/")):
        return word
    path = Path(unquote(link.path, errors="strict") if link.scheme else word)
    real = Path(os.path.realpath(path))
    if not real.exists():
        return word
    seen = [*shares(app, level, home), *(home/r for r in own(app, home)), *program_places(app, home), Path("/usr"), Path("/opt")]
    if not any(real == Path(os.path.realpath(s)) or inside(real, Path(os.path.realpath(s))) for s in seen):
        if not ask:
            raise Closed("The service that hands over files isn’t running.")
        files = Gio.UnixFDList.new()
        fd = os.open(real, os.O_PATH | os.O_CLOEXEC)
        try:
            files.append(fd)
            rights = ["read", *(["write"] if os.access(real, os.W_OK) else [])]
            made = ask("AddFull", GLib.Variant("(ahusas)", ([0], 1 | (8 if real.is_dir() else 0), identity(app), rights)), files).unpack()[0][0]
        finally:
            os.close(fd)
        path = Path(f"/run/user/{os.getuid()}/doc", made, real.name)
    return "file://"+quote(str(path)) if app.get("uri", True) else str(path)


# ------------------------------------------------------------------ one app from start to end

def hand_over(place, argv):
    """Gives the words to the app that is open. False when there is none."""
    with socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET) as line:
        line.settimeout(3)
        try:
            line.connect(str(place/"control"))
            line.send(json.dumps(argv).encode())
            return line.recv(16) == b"ok"
        except OSError:
            return False


def start(app, env, home, extra=()):
    """Opens the app in its space and stays until it has ended. Gives its exit code."""
    here = level(app, home)
    address = env.get("DBUS_SESSION_BUS_ADDRESS") or f"unix:path=/run/user/{os.getuid()}/bus"
    if here == "full":
        command = words(app, extra)
        os.chdir(app["folder"])
        os.execvpe(command[0], command, {**env, "HOME": str(home), "USER": home.name, "LOGNAME": home.name, "DBUS_SESSION_BUS_ADDRESS": address})
    ask = documents(address)
    argv = words(app, [shown(app, here, home, w, ask) for w in extra])
    if len(json.dumps(argv).encode()) > WORDS:
        raise Closed("There are too many files at once.")
    place = private(private(rooms())/slug(app["launcher"]))
    if hand_over(place, argv):
        return 0
    with open(place/"lock", "a") as lock:
        limit = time.monotonic()+8
        while True:                             # the last one may be just ending, or somebody else may be starting it
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except BlockingIOError:
                if hand_over(place, argv):
                    return 0
                if time.monotonic() > limit:
                    raise Closed("It is still closing. Try again in a moment.") from None
                time.sleep(.05)
        return run(app, here, env, home, place, address, argv)


def clear(place):
    for old in place.iterdir():
        if old.name != "lock":
            old.unlink(missing_ok=True)


def run(app, here, env, home, place, address, argv):
    clear(place)
    room = private(private(home/".local/share/pacific-spaces")/slug(app["launcher"]))
    adopt(app, home, room)
    copy_settings(app, home, room)
    for relative in own(app, home):
        stale(home/relative)
    number, children, files = str(secrets.randbelow(2**31)), [], []
    ours, theirs = socket.socketpair(socket.AF_UNIX, socket.SOCK_SEQPACKET | socket.SOCK_CLOEXEC)
    told, info = os.pipe()
    display = str(Path(env.get("XDG_RUNTIME_DIR", ""), env["WAYLAND_DISPLAY"]))
    with instance(number) as record:
        try:
            child, ready, keyring = bus(app, place, address, number)
            children.append(child)
            files += [os.fdopen(ready), keyring]
            if (keep := screen(app, place, display, number)) is not None:
                files.append(os.fdopen(keep, "wb"))
            else:
                (place/"wayland").symlink_to(display)
            filt = calls(nested=not names(app) & {"mpv", "blender"})
            try:
                command = walls(app, here, home, room, place, env, filt, info, theirs.fileno(), argv)
                box = subprocess.Popen(command, pass_fds=(filt, info, theirs.fileno()), env={"PATH": "/usr/bin"}, cwd="/", stdin=subprocess.DEVNULL,
                                       process_group=0)         # a signal for our group is for us: the app ends in order
            finally:
                os.close(filt)
                os.close(info)
                theirs.close()
            children.append(box)
            with os.fdopen(told) as answer:
                text = answer.read(4096)
            if text:
                (record/"bwrapinfo.json").write_text(text)
            return watch(box, ours, place)
        finally:
            for child in reversed(children):
                if child.poll() is None:
                    child.kill()
                    child.wait()
            for file in files:
                file.close()
            ours.close()
            clear(place)
            for relative in own(app, home):     # the next start may be without walls
                stale(home/relative)


def watch(box, line, place):
    """Passes on requests until the app has ended. When we are asked to end, the app gets a moment to do so."""
    control = socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET | socket.SOCK_CLOEXEC)
    control.bind(str(place/"control"))
    control.listen(8)
    over, over_us = os.pipe()
    ending = []         # when to ask everything in the space to end, and when to stop waiting

    def end(*_):
        if not ending:
            now = time.monotonic()
            ending.extend((now+1, now+1.6))
            os.write(over_us, b"x")

    def tell(word):
        try:
            line.send(word)
        except OSError:
            box.kill()
    signal.signal(signal.SIGTERM, end)
    signal.signal(signal.SIGHUP, end)
    alive = os.pidfd_open(box.pid)
    try:
        while True:
            wait = max(0, ending[0]-time.monotonic()) if ending and ending[0] < float("inf") else None
            found = select.select([alive, control, over], [], [], wait)[0]
            if alive in found:
                code = box.wait()
                return min(abs(code), 125)
            if over in found:
                os.read(over, 16)
                tell(b"end")
            while ending and time.monotonic() >= ending[0]:
                ending.pop(0)
                if ending:
                    tell(b"all")
                else:
                    box.kill()
                    ending.append(float("inf"))
            if control in found:
                asking, _ = control.accept()
                with asking:
                    asking.settimeout(1)
                    try:
                        line.send(asking.recv(WORDS+1))
                        asking.send(b"ok")
                    except OSError:
                        pass
    finally:
        os.close(alive)
        os.close(over)
        os.close(over_us)
        control.close()


def main(verb, launcher="", *extra):
    sys.path.insert(0, str(HERE))
    if verb == "list":
        return listing()
    if verb != "open":
        return 2
    try:
        app, env = listed(launcher)
    except (OSError, KeyError, ValueError):
        print("This app isn’t in the list that Pacific made.", file=sys.stderr)
        return 126
    # x11_app.py starts an X server for one app, and tells us its number.
    if re.fullmatch(r":\d{1,3}", os.environ.get("DISPLAY", "")) and os.environ.get("PACIFIC_SPACE_X11") == "1":
        env = {**env, "DISPLAY": os.environ["DISPLAY"]}
    try:
        return start(app, env, Path.home(), [w for w in extra if w])
    except Closed as error:
        print(error, file=sys.stderr)
        return 126


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    sys.exit(main(*sys.argv[1:]))
