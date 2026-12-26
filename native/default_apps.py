"""Short-lived GIO catalogue for Settings and Finder. Run with the same desktop and home as the launched apps."""
from pathlib import Path
import sys
import tempfile

from gi.repository import Gio, GLib
import file_handlers
from shared_apps import SHELL

if Path(SHELL,"pacificshell/apps.py").is_file():
    sys.path.insert(0,SHELL)
    import pacifickit
    from pacificshell import apps, store
else:
    apps = None

CONFIG = Path.home()/".config/pacific-mimeapps.list"
GROUPS = {
    "browser": ("x-scheme-handler/https","x-scheme-handler/http","text/html"),
    "mail": ("x-scheme-handler/mailto",),
    "folders": ("inode/directory",),
    "text": ("text/plain","text/markdown"),
    "images": tuple("image/"+k for k in ("png","jpeg","gif","webp","bmp","tiff","svg+xml")),
    "pdf": ("application/pdf",),
    "music": tuple("audio/"+k for k in ("mpeg","flac","ogg","x-wav","mp4","aac","x-opus+ogg")),
    "video": tuple("video/"+k for k in ("mp4","x-matroska","webm","quicktime","x-msvideo","mpeg","ogg")),
    "archives": tuple("application/"+k for k in ("zip","x-tar","gzip","x-compressed-tar","x-7z-compressed","vnd.rar","x-xz","x-bzip")),
}
ENDINGS = {"text/html":"html|htm","text/plain":"txt","text/markdown":"md","image/jpeg":"jpg|jpeg","image/png":"png"}


def choices(kind):
    def eligible(info):
        key = info.get_id()
        if not info.get_filename() or len(key.encode())>255 or not key.isprintable() or not key.endswith(".desktop"):
            return False
        name = key.removesuffix(".desktop")
        if kind=="inode/directory":
            if name=="local.pacific.Finder":
                return True
            if apps:
                return apps.file_manager(name,info) and not name.startswith(apps.FOREIGN) and not store.native_only()
            return name=="nemo" or "FileManager" in (info.get_categories() or "").split(";")
        return not apps or apps.offered(name,info)

    first = Gio.AppInfo.get_default_for_type(kind,False)
    options = file_handlers.ordered(kind,first,Gio.AppInfo.get_all_for_type(kind),CONFIG,eligible)
    # Links are opened by GIO itself. Its current handler wins over Swift preference.
    if kind.startswith("x-scheme-handler/") and first:
        options.sort(key=lambda app:app.get_id()!=first.get_id())
    found = {}
    for info in options:
        name = " ".join(info.get_display_name().split())[:48]
        if name and name.isprintable() and name!="-":
            key = info.get_id()
            found[key] = dict(id=key,name=name,file=info.get_filename(),usual=not found,swift=file_handlers.swift(info))
    return found


def preferences():
    entry = GLib.KeyFile()
    if CONFIG.is_symlink():
        raise ValueError
    if CONFIG.exists():
        entry.load_from_file(str(CONFIG),GLib.KeyFileFlags.KEEP_COMMENTS)
    return entry


def explicit(entry, kind):
    try:
        return entry.get_string("Pacific Choices",kind)==entry.get_string("Default Applications",kind)
    except GLib.Error:
        return False


def save(kinds, key):
    entry = preferences()
    for kind in kinds:
        if key=="reset":
            if explicit(entry,kind):
                for group in ("Default Applications","Pacific Choices"):
                    entry.remove_key(group,kind)
        else:
            entry.set_string("Default Applications",kind,key)
            entry.set_string("Pacific Choices",kind,key)
    data = entry.to_data()[0]
    if apps:
        store.save(CONFIG,data,0o644)
    else:
        CONFIG.parent.mkdir(mode=0o700,parents=True,exist_ok=True)
        with tempfile.NamedTemporaryFile(dir=CONFIG.parent,delete=False) as out:
            out.write(data.encode())
        Path(out.name).replace(CONFIG)


def openers(path, prefer=None):
    if apps:
        kind = apps.kind(path)
    else:
        kind = Gio.File.new_for_path(path).query_info("standard::content-type",0,None).get_content_type()
        if kind=="application/x-zerosize":
            kind = Gio.content_type_guess(Path(path).name,None)[0]
            if Gio.content_type_is_unknown(kind):
                kind = "text/plain"
    found = choices(kind) if kind else {}
    if found:
        next(iter(found.values()))["chosen"] = next(iter(found))==file_handlers.chosen(kind,CONFIG)
    if prefer:
        if prefer not in found:
            raise ValueError
        save([kind],prefer)
    return {"kind":kind,"apps":list(found.values())[:14]}


def defaults(group=None, prefer=None):
    if group is not None and (group not in GROUPS or not prefer):
        raise ValueError
    if prefer=="reset":
        save(GROUPS[group],prefer)
        return []
    entry = preferences()
    rows = []
    for name,kinds in GROUPS.items():
        options = {kind:choices(kind) for kind in kinds}
        primary = options[kinds[0]]
        if name=="browser":
            primary = {key:item for key,item in primary.items() if key in options[kinds[1]]}
        if group==name:
            if prefer not in list(primary)[:64]:
                raise ValueError
            supported = [k for k in kinds if prefer in options[k]]
        current = prefer if group==name else next(iter(primary),"")
        mixed = any(
            (key := file_handlers.chosen(k,CONFIG)) and key!=current and key in options[k]
            for k in kinds[1:] if current in options[k] and group!=name
        )
        changed = group==name or any(explicit(entry,k) for k in kinds)
        rows.append(["category",name,current,"mixed" if mixed else "single","1" if changed else "0"])
        for key,item in list(primary.items())[:64]:
            endings = "|".join(ENDINGS[k] for k in kinds if k in ENDINGS and key in options[k])
            label = item["name"]+(" (Hybrid)" if key in ("local.pacific.Finder.desktop","local.pacific.TextEdit.desktop","local.pacific.QuickLookFiles.desktop") else "")
            if any(other["name"]==item["name"] for other in primary.values() if other is not item):
                label += " · "+key.removesuffix(".desktop").split(".")[-1].capitalize()
            rows.append(["choice",name,key,label,endings])
    if group is not None:
        save(supported,prefer)
    return rows


def folder(key):
    kind = GROUPS["folders"][0]
    if file_handlers.chosen(kind,CONFIG)!=key:
        raise ValueError
    return choices(kind)[key]["file"]
