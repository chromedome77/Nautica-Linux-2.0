"""Copies of the person's own Hybrid apps, which belong to Native.

Only standalone apps count: bundles that the person made and put into ~/Applications, and their own Swift programs in ~/.local/lib.
Hybrid's own apps, and whatever is a part of the system, are never offered.

    ~/.local/share/pacific-native-apps/LAUNCHER/app.json    what it is called and how it starts
                                               /icon.png    its own picture
                                               /files/      the app itself

The folder isn't inside Native's own, so nothing in Native's sandbox can change a program that the account starts.
The original is only read. A copy keeps working when it is removed. An app written in Python still needs PacificKit."""
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import stat
import subprocess

from host.core.safety import output

# Bundles in ~/Applications that are parts of the system, or that Native has another way to open.
SYSTEM = frozenset(("local.app.OpenNative","local.pacific.Adaptive","org.pacific.Browser","local.swift.CitrixDesk"))
FILES, BYTES, LEVELS = 5000, 2*1024**3, 16
NAME = re.compile(r"[A-Za-z0-9][\w.-]{0,199}",re.A)


def store(home):
    return home/".local/share/pacific-native-apps"


def source(home, app):
    """The bundle or the folder of a program, and what starts in it. None for an app that isn't one of the person's own."""
    if app.launcher in SYSTEM or not NAME.fullmatch(app.launcher):
        return None
    argv = app.argv
    if len(argv) == 3 and argv[0] == "/usr/bin/pacific" and argv[1] == "open" and argv[2].endswith(".app"):
        bundle = Path(argv[2])
        if ".." in bundle.parts or not bundle.is_relative_to(home/"Applications"):
            return None
        start = [p for p in sorted((bundle/"Contents/MacOS").glob("*")) if os.access(p,os.X_OK)]
        return (bundle,str(start[0].relative_to(bundle))) if len(start) == 1 else None
    if len(argv) == 1 and app.native and not app.launcher.startswith("local.pacific."):
        program = Path(argv[0])
        if program.parent.parent == home/".local/lib":
            return program.parent,program.name
    return None


def files(root):
    """Everything in it, folders first. Refuses links, special files, and what somebody else could have changed."""
    found, size = [], 0
    def visit(folder, level):
        nonlocal size
        with os.scandir(folder) as entries:
            for entry in sorted(entries,key=lambda e:e.name):
                if entry.name == "__pycache__":         # Python makes it again
                    continue
                info = entry.stat(follow_symlinks=False)
                if info.st_uid != os.getuid() or info.st_mode & 0o022 or level > LEVELS:
                    raise PermissionError(entry.path)
                path = Path(entry.path)
                if stat.S_ISDIR(info.st_mode):
                    found.append((path.relative_to(root),None))
                    visit(path,level+1)
                elif stat.S_ISREG(info.st_mode):
                    found.append((path.relative_to(root),info.st_mode))
                    size += info.st_size
                else:
                    raise PermissionError(entry.path)
                if len(found) > FILES or size > BYTES:
                    raise ValueError("too large")
    info = root.lstat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o022:
        raise PermissionError(str(root))
    visit(root,0)
    return found, size


def copy(home, app, icon=None):
    """Makes the copy, or replaces an older one. It gets its place only when it is complete."""
    root, start = source(home,app) or (None,None)
    if root is None:
        raise PermissionError
    listed, size = files(root)
    place = store(home)
    place.mkdir(mode=0o700,parents=True,exist_ok=True)
    if place.is_symlink() or place.stat().st_uid != os.getuid():
        raise PermissionError
    if size >= shutil.disk_usage(place).free:
        raise OSError("no space")
    fresh = place/(".copy-"+secrets.token_hex(8))
    try:
        inside = fresh/"files"/root.name
        for folder in (fresh,fresh/"files",inside):
            folder.mkdir(mode=0o700)
        for path, mode in listed:
            if mode is None:
                (inside/path).mkdir(mode=0o700)
                continue
            shutil.copy2(root/path,inside/path,follow_symlinks=False)
            (inside/path).chmod(0o700 if mode & 0o100 else 0o600)
        if icon and icon.is_file():
            shutil.copyfile(icon,fresh/"icon.png")
        (fresh/"app.json").write_text(json.dumps({"name":app.name,"start":root.name+"/"+start,"tool":app.tool,"swift":app.native},ensure_ascii=False))
        final, old = place/app.launcher, place/(".old-"+secrets.token_hex(8))
        if final.exists():
            final.rename(old)
        try:
            fresh.rename(final)
        except OSError:
            if old.exists():
                old.rename(final)
            raise
        shutil.rmtree(old,ignore_errors=True)
    finally:
        shutil.rmtree(fresh,ignore_errors=True)


def copies(home):
    """The apps that Native has a copy of, by the name of their launcher."""
    from host.apps.shared_apps import Shared, title
    found = {}
    try:
        places = sorted(store(home).iterdir())
    except OSError:
        return found
    for place in places:
        try:
            if not NAME.fullmatch(place.name) or place.is_symlink():
                continue
            row = json.loads((place/"app.json").read_text())
            start = place/"files"/row["start"]
            if ".." in start.parts or not start.resolve(strict=True).is_relative_to(place.resolve()) or not os.access(start,os.X_OK):
                continue
            if row["name"] == title(row["name"]) != "":
                found[place.name] = Shared(place.name,row["name"],(str(start),),str(home),row["tool"] is True,row["swift"] is True)
        except (OSError,ValueError,KeyError,TypeError,AttributeError):
            continue
    return found


def remove(home, launcher):
    """Into the Trash of the account, where it can be brought back from. The original in Hybrid isn't touched."""
    place = store(home)/launcher
    if not NAME.fullmatch(launcher) or place.is_symlink() or not (place/"app.json").is_file():
        raise PermissionError
    try:
        output(["/usr/bin/gio","trash",str(place)],timeout=20,env={"HOME":str(home),"PATH":"/usr/bin"})
    except subprocess.SubprocessError:
        raise OSError("trash") from None
