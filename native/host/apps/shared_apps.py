#!/usr/bin/python3 -I
"""The applications that Pacific-Hybrid shows, for Native's Applications. Nothing is copied: the launchers stay where they are.

    shared_apps.py list [FOLDER]    is a short helper of its own: one line of JSON for each app, and its icon into FOLDER
    shared_apps.py stay DIR ARGV    runs one app and waits for all that it started, as many launchers return at once

app_service.py enforces the launch policy. Only display metadata crosses into Native. Paths and command arguments stay here.
"""
import ctypes
from dataclasses import dataclass
import hashlib
import json
import mmap
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import sys

if __name__=='__main__':sys.path.insert(0,str(Path(__file__).resolve().parents[2]))
SHELL = "/usr/lib/pacific-shell"
DESKTOP = "Pacific:wlroots"         # as in Hybrid: launchers are hidden, and browsers find their saved passwords, by this name
MOST = 400
# Native has these as views, or app_service.py knows them by name.
KNOWN = frozenset("local.pacific."+n for n in ("About","Activity","Assistant","Calculator","Console","Disks","FilePanel","Finder",
    "IconPreview","ImageCapture","Keychain","Pictures","Player","Preview","QuickLookFiles","Settings","Stickies","Swift",
    "SystemInformation","Terminal","TextEdit")) | {"local.app.GitHubManager","steam","blender","mpv","org.pacific.WebBrowser","local.swift.CitrixDesk"}
# Apps that app_service.py knows by name, and their launchers. Native shows their own pictures as well.
NAMED = {"steam":"steam","blender":"blender","mpv":"mpv","browser":"org.pacific.WebBrowser","citrix":"local.swift.CitrixDesk"}
# The launchers of the old desktop only name a white sign of its theme. These say the same in WhiteSur.
SAME = {"wslg-"+a:b for a,b in {"terminal":"utilities-terminal","documents":"libreoffice-writer","sheets":"libreoffice-calc","music":"multimedia-audio-player",
        "photon":"applications-graphics","pictures":"image-viewer","settings":"preferences-system","taskman":"utilities-system-monitor",
        "themes":"preferences-desktop-theme","updates":"system-software-update","browser":"web-browser"}.items()}
# These act on the desktop around them, which here would be the app's own small one.
SESSION = frozenset(("labwc","gtklock","swaylock","footclient","gammastep","gammastep-indicator","wdisplays","wslg-screenshot","wslg-launcher"))


def search(home):
    return ":".join(("/usr/local/bin","/usr/bin",f"{home}/.local/bin",f"{home}/.nix-profile/bin","/nix/var/nix/profiles/default/bin"))


def words(line):
    """The command of a launcher, without the places for files. Raises ValueError for one that can't be read."""
    found = []
    for word in shlex.split(line):
        if re.fullmatch("%[a-zA-Z]",word):
            continue
        found.append(re.sub("%(.)",lambda m:"%" if m[1] == "%" else "",word))
    if not found or not found[0] or any("\0" in w or "\n" in w for w in found):
        raise ValueError
    return found


def offered(name, argv, terminal=False):
    """Whether Native lists it. Commands for a terminal, session tools and whatever starts Native again are left out."""
    if terminal or name in KNOWN or name.startswith("local.pacific.Native") or name == "local.app.OpenNative":
        return False
    program = Path(argv[0]).name
    if program in SESSION or (program == "foot" and "--server" in argv):
        return False
    return not any(Path(w).name == "pacific-native" or w.endswith("/native/start.py") for w in argv)


def title(text):
    return " ".join("".join(c if c.isprintable() else " " for c in text).split())[:64]


def keywords(found):
    """What else Spotlight finds an app by. It has to fit into a line of 2048 bytes in Native, together with the name."""
    text = " ".join("".join(c if c.isprintable() else " " for c in " ".join(found)).split()).casefold()
    return text.encode()[:600].decode(errors="ignore").strip()


@dataclass(frozen=True)
class Shared:
    launcher: str
    name: str
    argv: tuple
    folder: str
    tool: bool = False              # belongs into the Utilities folder, by the same rule as in Hybrid's Finder
    native: bool = False            # written in Swift
    words: str = ""
    generic: bool = False

    @property
    def icon_name(self):
        from host.system.process_apps import is_host, script
        process = Path(self.argv[0]).name
        if is_host(process):
            process = (script(self.argv) or (self.name,))[0]
        return title(process) or self.name
    swift = False
    part = ()
    x11 = True

    @property
    def key(self):
        return "shared-"+hashlib.sha256(self.launcher.encode()).hexdigest()[:16]

    @property
    def full(self):
        return any(w.startswith("steam://rungameid/") for w in self.argv)


def read(data):
    """The helper's answer. What doesn't fit is left out."""
    found = {}
    for line in data.decode("utf-8").splitlines()[:MOST]:
        row = json.loads(line)
        app = Shared(row["launcher"],row["name"],tuple(row["argv"]),row["folder"],row.get("tool") is True,row.get("swift") is True,row.get("words",""),row.get("generic") is True)
        if (all(isinstance(v,str) for v in (app.launcher,app.name,app.folder,app.words,*app.argv)) and app.words == keywords([app.words]) and app.argv and app.name == title(app.name) != ""
                and len(app.launcher) <= 200 and os.path.isabs(app.argv[0]) and os.path.isabs(app.folder)):
            found.setdefault(app.key,app)
    return found


def scan(home, icons=None):
    """All of them by number. Without Pacific Shell there are none."""
    from host.apps.app_service import interpreter, trusted
    from host.core.safety import output
    try:
        trusted(SHELL+"/pacificshell/apps.py",False)
        args = [interpreter(),"-I","-B",str(Path(__file__).resolve()),"list"]+([str(icons)] if icons else [])
        env = {k:os.environ[k] for k in ("LANG","XDG_RUNTIME_DIR","WAYLAND_DISPLAY","XDG_DATA_DIRS") if k in os.environ}
        return read(output(args,timeout=5,env={**env,"HOME":str(home),"PATH":search(home),"XDG_CURRENT_DESKTOP":DESKTOP}))
    except (OSError,ValueError,KeyError,TypeError,subprocess.SubprocessError):
        return {}


def surroundings(home):
    """What Hybrid's own session gives its apps."""
    env = {"PATH":search(home),"XDG_CURRENT_DESKTOP":DESKTOP,"MOZ_ENABLE_WAYLAND":"1","ELECTRON_OZONE_PLATFORM_HINT":"auto",
           "QT_QPA_PLATFORM":"wayland;xcb","QT_QPA_PLATFORMTHEME":"gtk3","XCURSOR_THEME":"Pacific","XCURSOR_SIZE":"24"}
    if os.getenv("PACIFIC_NATIVE_SEAT")=="1":
        env.update(GTK_USE_PORTAL="1",GTK_CSD="0",PACIFIC_FRAMED="1",PACIFIC_NATIVE_PANEL="1",QT_QPA_PLATFORMTHEME="xdgdesktopportal")
    env.update({k:os.environ[k] for k in ("LANG","XDG_DATA_DIRS") if k in os.environ})
    return env


def is_swift(argv):
    """Whether the program that opens in the end is compiled Swift. Only looks into the person's own apps and Pacific's."""
    found = [Path(argv[0])]
    for word in argv[1:]:
        if word.endswith(".app"):
            found = [p for part in ("Linux","MacOS") for p in sorted((Path(word)/"Contents"/part).glob("*"))]
            break
    for path in found:
        try:
            if not path.is_relative_to(Path.home()) and not str(path).startswith("/usr/lib/pacific-"):
                continue
            with path.open("rb") as fp:
                if fp.read(4) != b"\x7fELF":
                    continue
                with mmap.mmap(fp.fileno(),0,access=mmap.ACCESS_READ) as data:
                    if data.find(b"swift5_") >= 0 or data.find(b"swift_retain") >= 0:
                        return True
        except (OSError,ValueError):
            continue
    return False


def originals(Gtk, Gio, GLib):
    """Finds an app's own artwork: what it installed itself, whatever icon theme the account has. WhiteSur, Native's own
    set, only stands in for launchers that bring none, and the account's theme for names that nobody else knows."""
    def themed(name):
        theme = Gtk.IconTheme.new()
        theme.set_custom_theme(name)
        return theme
    # GTK also looks into Adwaita on its own. So the place of the file decides whether it counts.
    order = ((themed("hicolor"),("/hicolor/","/pixmaps/")),(themed("WhiteSur"),("/WhiteSur/",)),
             (Gtk.IconTheme.get_default() or Gtk.IconTheme.new(),("/",)))

    def find(icon):
        if isinstance(icon,Gio.ThemedIcon) and icon.get_names()[0] in SAME:
            icon = Gio.ThemedIcon.new(SAME[icon.get_names()[0]])
        for theme, places in order if icon else ():
            found = theme.lookup_by_gicon_for_scale(icon,96,1,Gtk.IconLookupFlags.FORCE_SIZE)
            file = found and found.get_filename()
            if not file or not (isinstance(icon,Gio.FileIcon) or any(p in file for p in places)) or file.endswith("-symbolic.svg"):
                continue
            try:
                path=Path(file).resolve(strict=True)
                if path.is_relative_to("/usr/share") and path.stat().st_uid==0:
                    picture=found.load_icon()
                else:
                    from gi.repository import GdkPixbuf
                    from host.files import svg_guard
                    loader=GdkPixbuf.PixbufLoader.new_with_type("png")
                    loader.set_size(96,96)
                    loader.write(svg_guard.icon(path))
                    loader.close()
                    picture=loader.get_pixbuf()
                    if not picture:continue
            except (GLib.Error,OSError,ValueError,subprocess.SubprocessError):
                continue
            if max(picture.get_width(),picture.get_height()) <= 256:
                return picture
        return None
    return find


def listing(folder):
    sys.path.insert(0,SHELL)
    import gi
    gi.require_version("Gtk","3.0")
    import pacifickit                               # noqa: F401  (picks the versions of the libraries)
    from pacificshell import apps
    from gi.repository import Gio, GLib, Gtk
    original = originals(Gtk,Gio,GLib)
    here = apps.Apps()

    def save(picture, key):
        try:
            picture.savev(f"{folder}/{key}.part","png",[],[])
            os.replace(f"{folder}/{key}.part",f"{folder}/{key}.png")
        except (GLib.Error,AttributeError):
            pass

    for key, name in NAMED.items() if folder else ():
        try:
            save(original(Gio.DesktopAppInfo.new(name+".desktop").get_icon()),key)
        except TypeError:                           # not installed
            continue
    for shown, name, info in here.shown():
        try:
            argv = words(info.get_commandline() or "")
            if not offered(name,argv,info.get_boolean("Terminal")):
                continue
            argv[0] = shutil.which(argv[0])
            home = os.environ["HOME"]
            place = info.get_string("Path") or home
            app = Shared(name,title(shown),tuple(argv),place if os.path.isdir(place) else home)
            if not argv[0]:
                continue
        except ValueError:
            continue
        picture = None
        if folder:
            icon = info.get_icon()
            if isinstance(icon,Gio.ThemedIcon) and icon.get_names()[0]=="application-x-executable":
                icon = None
            picture = original(icon) or original(Gio.ThemedIcon.new(name))
            if not picture:
                assigned = here.icon(name)
                if isinstance(assigned,Gio.FileIcon):
                    picture = original(assigned)
            save(picture or original(Gio.ThemedIcon.new("application-x-executable")),app.key)
        print(json.dumps({"generic":not picture,"launcher":app.launcher,"name":app.name,"argv":app.argv,"folder":app.folder,
                          "tool":apps.utility(name,info),"swift":is_swift(argv),
                          "words":keywords(getattr(info,"get_keywords",lambda:())() or ())}))


def stay(folder, argv):
    ctypes.CDLL(None).prctl(36,1,0,0,0)             # what the app leaves behind becomes ours
    try:
        first,result = subprocess.Popen(argv,cwd=folder).pid,0
        while True:
            pid,status = os.wait()
            if pid == first:
                result = os.waitstatus_to_exitcode(status)
    except ChildProcessError:
        return min(abs(result),125)


if __name__ == "__main__":
    if sys.argv[1:2] == ["stay"]:
        sys.exit(stay(sys.argv[2],sys.argv[3:]))
    if sys.argv[1]=="resolve":
        from gi.repository import Gio
        target=sys.argv[2]
        app=Gio.DesktopAppInfo.new_from_filename(target) if target.startswith("/") else Gio.AppInfo.get_default_for_type(target,False)
        if not app or not app.get_id() or app.get_boolean("Terminal"):sys.exit(1)
        key=app.get_id().removesuffix(".desktop")
        argv=words(app.get_commandline() or "")
        if app.get_id() in ("wine.desktop","local.pacific.RunScript.desktop") or any(Path(w).name=="pacific-native" for w in argv):sys.exit(1)
        argv[0]=shutil.which(argv[0])
        if not argv[0]:sys.exit(1)
        folder=app.get_string("Path") or os.environ["HOME"]
        print(json.dumps(dict(id=key,name=title(app.get_name()),argv=argv,folder=folder if os.path.isdir(folder) else os.environ["HOME"])))
        sys.exit()
    if sys.argv[1] in ("openers","defaults","folder","associations"):
        sys.path.insert(0,str(Path(__file__).resolve().parents[2]))
        from host.apps import default_apps
        query = {"openers":default_apps.openers,"defaults":default_apps.defaults,"folder":default_apps.folder,"associations":default_apps.associations}
        print(json.dumps(query[sys.argv[1]](*sys.argv[2:])))
        sys.exit()
    listing(sys.argv[2] if len(sys.argv) > 2 else None)
