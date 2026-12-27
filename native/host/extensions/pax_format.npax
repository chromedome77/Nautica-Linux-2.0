"""What a .pax extension is: three property lists, Python code and resources. Reading one never runs anything in it.

A .pax is a folder, or the same folder packed as a ZIP file. Extensions.md describes every key.
Whatever is wrong is said in plain sentences, all of it at once, because the person who reads them may be new to this."""
from dataclasses import dataclass, field
import difflib
import hashlib
import io
import os
from pathlib import Path, PurePosixPath
import plistlib
import re
import stat
import unicodedata
import zipfile

FILES, BYTES, PLIST = 200, 8*1024*1024, 64*1024
INFO, PERMISSIONS, SETTINGS = "Info.plist", "Permissions.plist", "Settings.plist"
IDENTIFIER = r"[a-z][a-z0-9-]{0,30}(\.[a-z0-9][a-z0-9-]{0,30}){1,4}"
HOST = r"(?=.{4,100}$)([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]*[a-z0-9]"
PRIVATE = ("local", "localhost", "internal", "lan", "home", "arpa", "test", "invalid", "onion")
KINDS = ("Switch", "Number", "Choice", "Text")
# How it looks. The desktop has a drawing for each of these and never opens a picture that comes with an extension.
SYMBOLS = ("None", "Thermometer", "Clock", "Calendar", "Cloud", "Sun", "Moon", "Drop", "Leaf", "Bolt", "Battery", "Chart", "Memory",
           "Globe", "Bell", "Music", "Camera", "Folder", "Document", "List", "Check", "Star", "Heart", "Tag", "Gamepad")
COLORS = ("Blue", "Red", "Orange", "Yellow", "Green", "Teal", "Purple", "Pink", "Gray")

# The words of the question that the user is asked. They are Pacific's own, so an extension can't make them sound harmless.
WORDS = {
    "MenuBar": ("Show an item in the menu bar", ""),
    "Notifications": ("Show notifications", ""),
    "Sensors": ("Read the temperatures of this computer", ""),
    "Memory": ("See how much memory is in use", ""),
    "Folders:Read": ("Read the folders that you choose", "It can open everything in them. You choose them after the installation."),
    "Folders:ReadWrite": ("Read and change the folders that you choose",
                          "It can also change and delete everything in them. You choose them after the installation."),
    "Network": ("Load pages from {}", "Whatever it can read, it could also send there."),
}


class Problems(ValueError):
    """Every reason why something isn't a usable extension."""
    def __init__(self, *found):
        super().__init__("\n".join(found))
        self.found = found


def clean(text, limit):
    """One printable line. Control characters and marks that turn the writing direction around are left out."""
    kept = "".join(" " if c in "\t\r\n" else c for c in str(text)[:limit*4]
                   if c in "\t\r\n" or unicodedata.category(c) not in ("Cc", "Cf", "Cs", "Co", "Cn", "Zl", "Zp"))
    return " ".join(kept.split())[:limit]


@dataclass(frozen=True)
class Permission:
    name: str
    reason: str
    hosts: tuple = ()
    write: bool = False

    @property
    def grants(self):
        """What the user agrees to, as words that can be compared with those of another version."""
        if self.name == "Network":
            return frozenset("Network:"+host for host in self.hosts)
        if self.name == "Folders":
            return frozenset(("Folders:Read", "Folders:ReadWrite") if self.write else ("Folders:Read",))
        return frozenset((self.name,))

    @property
    def words(self):
        title, more = WORDS[self.name if self.name != "Folders" else "Folders:ReadWrite" if self.write else "Folders:Read"]
        return title.format(", ".join(self.hosts)), more


@dataclass(frozen=True)
class Setting:
    key: str
    title: str
    kind: str
    default: object
    low: int = 0
    high: int = 0
    unit: str = ""
    choices: tuple = ()

    def accepts(self, value):
        if self.kind == "Switch":
            return isinstance(value, bool)
        if self.kind == "Number":
            return type(value) is int and self.low <= value <= self.high
        if self.kind == "Choice":
            return isinstance(value, str) and value in self.choices
        return isinstance(value, str) and clean(value, 200) == value

    def parse(self, text):
        """From the settings page, where every value is a text."""
        value = {"Switch": {"1": True, "0": False}.get(text),
                 "Number": int(text) if re.fullmatch("-?[0-9]{1,9}", text) else None}.get(self.kind, text)
        if not self.accepts(value):
            raise ValueError("That value doesn't fit this setting.")
        return value


@dataclass(frozen=True)
class Extension:
    identifier: str
    name: str
    version: str
    entry: str
    login: bool
    description: str = ""
    author: str = ""
    symbol: str = SYMBOLS[0]
    color: str = COLORS[0]
    permissions: tuple = ()
    settings: tuple = ()
    remarks: tuple = ()
    digest: str = ""
    files: dict = field(default_factory=dict, repr=False, compare=False)

    @property
    def grants(self):
        return frozenset().union(*(p.grants for p in self.permissions))

    def permission(self, name):
        return next((p for p in self.permissions if p.name == name), None)

    def values(self, kept):
        """The settings as they count now. A kept value that no longer fits gives way to the default."""
        return {s.key: kept[s.key] if s.key in kept and s.accepts(kept[s.key]) else s.default for s in self.settings}


def number(version):
    parts = [int(part) for part in version.split(".")]
    return tuple(parts+[0]*(3-len(parts)))


# ------------------------------------------------------------------ files

def place(name):
    """Where a file belongs, or why it can't stay. None means that it is left out without a word."""
    parts = PurePosixPath(name).parts
    if any(part.startswith(".") or part in ("__pycache__","__MACOSX") for part in parts):
        return None
    if len(parts) > 1 and parts[0] == "Resources" and len(parts) < 9:
        return ""
    if len(parts) == 1 and (name in (INFO, PERMISSIONS, SETTINGS, "Interface.swift") or name.endswith((".py", ".md", ".txt"))):
        return ""
    return f"“{clean(name,80)}” has no place in an extension. Pictures and other files belong into the folder “Resources”."


def folder_files(root):
    """Links, devices and files of other people are refused. The name “..” can't come up in a listing."""
    owners = {os.getuid(), Path("/usr").stat().st_uid}
    found, budget, count = {}, BYTES, 0
    def visit(directory, prefix):
        nonlocal budget, count
        with os.scandir(directory) as entries:
            for entry in sorted(entries, key=lambda e: e.name):
                name, info = prefix+entry.name, entry.stat(follow_symlinks=False)
                count += 1
                if count > FILES*2:
                    raise Problems(f"An extension can have at most {FILES} files.")
                if entry.name.startswith(".") or entry.name == "__pycache__":
                    continue
                if stat.S_ISLNK(info.st_mode):
                    raise Problems(f"“{clean(name,80)}” is a link to another place. An extension must contain its files itself.")
                if info.st_uid not in owners:
                    raise Problems(f"“{clean(name,80)}” belongs to another user of this computer.")
                if stat.S_ISDIR(info.st_mode):
                    if prefix.count("/") > 7:
                        raise Problems("The folders in this extension are nested too deeply.")
                    visit(entry.path, name+"/")
                elif stat.S_ISREG(info.st_mode):
                    fd = os.open(entry.path, os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK|os.O_CLOEXEC)
                    with open(fd, "rb") as file:
                        data = file.read(budget+1)
                    budget -= len(data)
                    if budget < 0:
                        raise Problems("An extension can be at most 8 MB in size.")
                    found[name] = data
                else:
                    raise Problems(f"“{clean(name,80)}” isn't an ordinary file.")
    visit(root, "")
    return found


def packed_files(path):
    fd = os.open(path, os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK|os.O_CLOEXEC)
    with open(fd, "rb") as file:
        data = file.read(BYTES+1)
    if len(data) > BYTES:
        raise Problems("An extension can be at most 8 MB in size.")
    found, budget = {}, BYTES
    try:
        with zipfile.ZipFile(io.BytesIO(data)) as archive:
            items = [item for item in archive.infolist() if not item.is_dir()]
            if len(items) > FILES*2:
                raise Problems(f"An extension can have at most {FILES} files.")
            for item in items:
                name, kind = item.filename, item.external_attr >> 16
                if stat.S_ISLNK(kind):
                    raise Problems(f"“{clean(name,80)}” is a link to another place. An extension must contain its files itself.")
                if name.startswith("/") or "\\" in name or ".." in name.split("/") or name in found or item.flag_bits & 1:
                    raise Problems(f"“{clean(name,80)}” can't be unpacked safely.")
                with archive.open(item) as file:
                    found[name] = file.read(budget+1)
                budget -= len(found[name])
                if budget < 0:
                    raise Problems("Unpacked, an extension can be at most 8 MB in size.")
    except (zipfile.BadZipFile, NotImplementedError, RuntimeError, EOFError, OSError) as wrong:
        raise Problems("This file is damaged, or it isn't an extension.") from wrong
    # Packing the folder itself puts its name in front of everything.
    tops = {name.partition("/")[0] for name in found if not name.startswith("__MACOSX/")}
    if len(tops) == 1 and INFO not in found:
        top = tops.pop()+"/"
        found = {name[len(top):]: value for name, value in found.items() if name.startswith(top)}
    return found


def collect(path):
    """All files of a .pax as they are now. What is checked, shown and installed later is this copy."""
    try:
        info = os.lstat(path)
        if stat.S_ISDIR(info.st_mode):
            files = folder_files(path)
        elif stat.S_ISREG(info.st_mode):
            files = packed_files(path)
        else:
            raise Problems("This is a link, not an extension.")
    except OSError as wrong:
        raise Problems("This extension can't be read: "+(wrong.strerror or "unknown reason")+".") from wrong
    places = {name: place(name) for name in files}
    wrong = [text for text in places.values() if text]
    if wrong:
        raise Problems(*wrong[:6])
    files = {name: files[name] for name, text in places.items() if text == ""}
    if len(files) > FILES:
        raise Problems(f"An extension can have at most {FILES} files.")
    return files


def fingerprint(files):
    digest = hashlib.sha256()
    for name in sorted(files):
        key = os.fsencode(name)
        digest.update(len(key).to_bytes(4, "big")+key+len(files[name]).to_bytes(8, "big")+files[name])
    return digest.hexdigest()


# ------------------------------------------------------------------ the three lists

class Reader:
    """One list. It notes what is missing, what has the wrong form and what isn't known."""
    def __init__(self, where, found, values):
        self.where, self.found, self.values, self.known = where, found, values, []

    def say(self, text):
        self.found.append(f"{self.where}: {text}")

    def get(self, key, kind, fits=lambda value: True, form="", default=...):
        self.known.append(key)
        if key not in self.values:
            if default is ...:
                self.say(f"“{key}” is missing."+(f" It is {form}." if form else ""))
                return None
            return default
        value = self.values[key]
        if type(value) is not kind or not fits(value):
            self.say(f"“{key}” must be {form}.")
            return None if default is ... else default
        return value

    def end(self):
        for key in self.values:
            if key in self.known:
                continue
            near = difflib.get_close_matches(str(key), self.known, 1)
            text = f"“{clean(key,60)}” isn't known here."+(f" Did you mean “{near[0]}”?" if near else "")
            if re.search("sandbox|unsafe|trust|privileg|root|admin", str(key), re.I):
                text += " Every extension runs in the sandbox. Nothing in these files can switch that off."
            self.say(text)


def load(files, name, kind, found):
    if name not in files:
        return None
    if len(files[name]) > PLIST:
        found.append(f"{name}: This list is too long.")
        return None
    try:
        value = plistlib.loads(files[name])
    except Exception as wrong:       # the parser has many ways to fail, and the file comes from a stranger
        line = getattr(wrong, "lineno", None)
        found.append(f"{name}: This isn't a readable property list"+(f". Look at line {line}" if line else "")+".")
        return None
    if not isinstance(value, kind):
        found.append(f"{name}: The outermost element must be <{'dict' if kind is dict else 'array'}>.")
        return None
    return value


def line(low, high):
    return lambda text: low <= len(text) and clean(text, high) == text


def read_info(files, found, pacific):
    values = load(files, INFO, dict, found)
    if values is None:
        if INFO not in files:
            found.append(f"{INFO} is missing. It holds the name and the version of the extension.")
        return {}
    r = Reader(INFO, found, values)
    made = dict(
        name=r.get("Name", str, line(1, 40), "a text of up to 40 characters"),
        identifier=r.get("Identifier", str, lambda t: re.fullmatch(IDENTIFIER, t),
                         "a unique name in small letters, with dots, such as org.example.temperature"),
        version=r.get("Version", str, lambda t: re.fullmatch(r"\d{1,4}(\.\d{1,4}){0,2}", t), "a text such as 1.0"),
        entry=r.get("EntryPoint", str, lambda t: re.fullmatch(r"[A-Za-z][A-Za-z0-9_]{0,40}\.py", t),
                    "the Python file that runs, such as Main.py"),
        login=r.get("RunsAtLogin", bool, form="<true/> or <false/>"),
        description=r.get("Description", str, line(0, 160), "one line of up to 160 characters", ""),
        author=r.get("Author", str, line(0, 60), "one line of up to 60 characters", ""),
        symbol=r.get("Symbol", str, lambda t: t in SYMBOLS, "one of these: "+", ".join(SYMBOLS), SYMBOLS[0]),
        color=r.get("Color", str, lambda t: t in COLORS, "one of these: "+", ".join(COLORS), COLORS[0]))
    needs = r.get("NeedsPacific", str, lambda t: re.fullmatch(r"\d{1,4}(\.\d{1,4}){0,2}", t),
                  "the oldest version of Pacific-Native that this works with, such as 0.4")
    r.end()
    if needs and number(needs) > number(pacific):
        found.append(f"This extension needs Pacific-Native {needs}. This computer has {pacific}.")
    if made["entry"] and made["entry"] not in files:
        found.append(f"{INFO}: “EntryPoint” names {made['entry']}, but there is no such file.")
    return made


def read_permissions(files, found):
    values = load(files, PERMISSIONS, dict, found)
    if values is None:
        if PERMISSIONS not in files:
            found.append(f"{PERMISSIONS} is missing. It says what the extension may do, and why. It may be empty: <dict/>.")
        return ()
    made, simple = [], ("MenuBar", "Notifications", "Sensors", "Memory")
    r = Reader(PERMISSIONS, found, values)
    form = "one sentence that tells the user why, with up to 160 characters"
    for name in simple:
        reason = r.get(name, str, line(8, 160), form, "")
        if reason:
            made.append(Permission(name, reason))
    for name in ("Folders", "Network"):
        inner = r.get(name, dict, form="a <dict>", default=None)
        if inner is None:
            continue
        i = Reader(f"{PERMISSIONS}, {name}", found, inner)
        reason = i.get("Reason", str, line(8, 160), form)
        if name == "Folders":
            access = i.get("Access", str, lambda t: t in ("Read", "ReadWrite"), "Read or ReadWrite")
            made.append(Permission(name, reason or "", write=access == "ReadWrite"))
        else:
            hosts = i.get("Hosts", list, lambda hosts: 1 <= len(hosts) <= 5 and len(set(map(str, hosts))) == len(hosts) and all(
                isinstance(h, str) and re.fullmatch(HOST, h) and h.rpartition(".")[2] not in PRIVATE for h in hosts),
                "a list of one to five internet addresses without https://, such as api.example.org")
            made.append(Permission(name, reason or "", hosts=tuple(hosts or ())))
        i.end()
    r.end()
    return tuple(made)


def read_settings(files, found):
    values = load(files, SETTINGS, list, found)
    if not values:
        return ()
    if len(values) > 12:
        found.append(f"{SETTINGS}: An extension can have at most 12 settings.")
        return ()
    made = []
    for n, value in enumerate(values, 1):
        if not isinstance(value, dict):
            found.append(f"{SETTINGS}: Setting {n} must be a <dict>.")
            continue
        before = len(found)
        r = Reader(f"{SETTINGS}, setting {n}", found, value)
        key = r.get("Key", str, lambda t: re.fullmatch("[A-Za-z][A-Za-z0-9]{0,31}", t), "a short name of letters and digits, such as Limit")
        title = r.get("Title", str, line(1, 60), "the text beside the control, with up to 60 characters")
        kind = r.get("Type", str, lambda t: t in KINDS, "Switch, Number, Choice or Text")
        low = high = 0
        unit, choices = "", ()
        if kind == "Number":
            whole = lambda v: abs(v) <= 10**6
            low = r.get("Minimum", int, whole, "a whole number")
            high = r.get("Maximum", int, whole, "a whole number")
            unit = r.get("Unit", str, line(0, 12), "a short text such as °C", "")
            if None not in (low, high) and low >= high:
                r.say("“Minimum” must be smaller than “Maximum”.")
        elif kind == "Choice":
            choices = tuple(r.get("Choices", list, lambda c: 2 <= len(c) <= 8 and all(isinstance(t, str) and line(1, 40)(t) for t in c)
                                  and len(set(c)) == len(c), "a list of two to eight different texts") or ())
        default = r.get("Default", {"Switch": bool, "Number": int}.get(kind, str), form={
            "Switch": "<true/> or <false/>", "Number": "a whole number"}.get(kind, "a text")) if kind else None
        if not kind:
            r.known += ["Default", "Minimum", "Maximum", "Unit", "Choices"]
        r.end()
        if len(found) > before:
            continue
        setting = Setting(key, title, kind, default, low, high, unit, choices)
        if not setting.accepts(default):
            r.say("“Default” isn't a value that this setting allows.")
        elif any(key == other.key for other in made):
            r.say(f"There is another setting with the key “{key}”.")
        else:
            made.append(setting)
    return tuple(made)


def syntax(files, entry):
    """For the person who writes it. The desktop never hands a stranger's code to Python outside the sandbox."""
    try:
        compile(files[entry], entry, "exec", dont_inherit=True)
    except SyntaxError as wrong:
        return f"{entry}: Python doesn't understand line {wrong.lineno}: {clean(wrong.msg,100)}."
    except (ValueError, RecursionError, MemoryError):
        return f"{entry}: This isn't a readable Python file."


def understand(files, pacific, code=False):
    """The extension that these files make up. Raises Problems with everything that is wrong."""
    found, remarks = [], []
    info = read_info(files, found, pacific)
    permissions = read_permissions(files, found)
    settings = read_settings(files, found)
    if code and info.get("entry") in files:
        found += filter(None, (syntax(files, name) for name in sorted(files) if name.endswith(".py") and "/" not in name))
    if "Interface.swift" in files:
        remarks.append("Interface.swift is left out for now: windows of their own aren't possible yet.")
    if not permissions and not found:
        remarks.append("It asks for no permission, so nobody will see what it does.")
    if found:
        raise Problems(*found)
    return Extension(**info, permissions=permissions, settings=settings, remarks=tuple(remarks),
                     digest=fingerprint(files), files=files)


def read(path, pacific, code=False):
    return understand(collect(path), pacific, code)


def face(path):
    """The symbol and the colour, for Finder. Nothing else in it is looked at. What is wrong with it is said when it is opened."""
    try:
        info = os.lstat(path)
        folder = stat.S_ISDIR(info.st_mode)
        fd = os.open(os.path.join(path, INFO) if folder else path, os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK|os.O_CLOEXEC)
        with open(fd, "rb") as file:
            real = os.fstat(fd)
            if not stat.S_ISREG(real.st_mode) or real.st_size > BYTES:
                raise ValueError
            if folder:
                data = file.read(PLIST+1)
            else:
                with zipfile.ZipFile(file) as archive:
                    name = min((n for n in archive.namelist() if n.rpartition("/")[2] == INFO and n.count("/") < 2), key=len)
                    with archive.open(name) as inner:
                        data = inner.read(PLIST+1)
        values = plistlib.loads(data) if len(data) <= PLIST else {}
        symbol, color = values.get("Symbol"), values.get("Color")
    except Exception:                    # it comes from a stranger
        symbol = color = None
    return symbol if symbol in SYMBOLS else SYMBOLS[0], color if color in COLORS else COLORS[0]


def pacific_version(folder=Path(__file__).resolve().parents[2]):
    return plistlib.loads((folder/"Info.plist").read_bytes())["CFBundleShortVersionString"]


def pack(files, target, name):
    """The same files always give the same .pax file."""
    with zipfile.ZipFile(target, "x", zipfile.ZIP_DEFLATED) as archive:
        for key in sorted(files):
            item = zipfile.ZipInfo(f"{name}.pax/{key}", (2026, 1, 1, 0, 0, 0))
            item.external_attr = 0o100644 << 16
            item.compress_type = zipfile.ZIP_DEFLATED
            archive.writestr(item, files[key])
