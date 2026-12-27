"""Short-lived GIO catalogue for Settings and Finder. Run with the same desktop and home as the launched apps."""
from pathlib import Path
import re
import sys
import tempfile

from gi.repository import Gio, GLib
from host.files import file_handlers
from host.apps.shared_apps import SHELL
from host.apps.app_service import PROGRAMS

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
ENDINGS = {"application/pdf":"pdf","text/html":"html|htm","text/plain":"txt","text/markdown":"md","image/jpeg":"jpg|jpeg","image/png":"png"}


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


EXTENSIONS = "Native Extensions"
SUFFIX = re.compile(r"[a-z0-9][a-z0-9_+-]{0,31}")
MAX_ASSOCIATIONS = 1024


def associations(entry=None):
    entry = entry or preferences()
    if not entry.has_group(EXTENSIONS):
        return []
    result = []
    names = {}
    for ext in sorted(set(entry.get_keys(EXTENSIONS)[0])):
        if not SUFFIX.fullmatch(ext):
            continue
        key = entry.get_string(EXTENSIONS,ext)
        if not key.endswith(".desktop") or len(key.encode())>255 or not key.isprintable():
            continue
        if key not in names:
            try:
                info = Gio.DesktopAppInfo.new(key)
                names[key] = " ".join(info.get_display_name().split())[:48]
            except (TypeError,AttributeError):
                names[key] = "App unavailable"
        result.append(["association",ext,key,names[key]])
    return result


def custom(ext, key):
    if not SUFFIX.fullmatch(ext):
        raise ValueError
    entry = preferences()
    if key=="reset":
        entry.remove_key(EXTENSIONS,ext)
        write(entry)
        return []
    kind = Gio.content_type_guess("file."+ext,None)[0]
    if kind in PROGRAMS or ext=="pax":
        if key=="choose":
            return []
        raise ValueError
    # For an unrecognised suffix only offer registered text viewers. Check the actual file again at open.
    options = choices("text/plain" if Gio.content_type_is_unknown(kind) else kind)
    if key=="choose":
        return [["candidate",ext,v["id"],v["name"]] for v in list(options.values())[:128]]
    if key not in list(options)[:128]:
        raise ValueError
    existing = associations(entry)
    if len(existing)>=MAX_ASSOCIATIONS and not any(row[1]==ext for row in existing):
        raise ValueError
    entry.set_string(EXTENSIONS,ext,key)
    write(entry)
    return []


def save(kinds, key, *, reset_all=False):
    entry = preferences()
    for kind in kinds:
        if key=="reset":
            if explicit(entry,kind):
                for group in ("Default Applications","Pacific Choices"):
                    entry.remove_key(group,kind)
        else:
            entry.set_string("Default Applications",kind,key)
            entry.set_string("Pacific Choices",kind,key)
    if reset_all and entry.has_group(EXTENSIONS):
        entry.remove_group(EXTENSIONS)
    write(entry)


def write(entry):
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
    if not kind or kind in PROGRAMS:
        return {"kind":kind,"apps":[]}
    ext = Path(path).suffix[1:].lower()
    override = None
    if SUFFIX.fullmatch(ext):
        try:
            override = preferences().get_string(EXTENSIONS,ext)
        except (GLib.Error,ValueError,OSError):
            pass
    unknown = Gio.content_type_is_unknown(kind)
    found = choices("text/plain" if override and unknown else kind)
    if override in found:
        selected = found.pop(override)
        for app in found.values():
            app["usual"] = False
        selected.update(usual=True,chosen=True)
        found = {override:selected,**found}
    elif found:
        next(iter(found.values()))["chosen"] = next(iter(found))==file_handlers.chosen(kind,CONFIG)
    if prefer:
        if prefer not in found:
            raise ValueError
        if override:
            custom(ext,prefer)
        else:
            save([kind],prefer)
    return {"kind":kind,"apps":list(found.values())[:14]}


def defaults(group=None, prefer=None):
    if group=="all" and prefer=="reset":
        save([kind for kinds in GROUPS.values() for kind in kinds],prefer,reset_all=True)
        return []
    if group and group.startswith("."):
        return custom(group[1:],prefer)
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
    return rows+associations(entry)


def folder(key):
    kind = GROUPS["folders"][0]
    if file_handlers.chosen(kind,CONFIG)!=key:
        raise ValueError
    return choices(kind)[key]["file"]
