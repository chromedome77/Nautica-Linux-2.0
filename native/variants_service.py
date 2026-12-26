"""The personal folders of the other Pacific variant, for Finder's Locations.

Pacific-Hybrid works in the ordinary home folder. Native can't see that from its sandbox, so this service reads it on request:
only Desktop, Documents, Downloads, Music, Pictures and Videos, and nothing hidden. A path is opened one folder after the other
and never through a link, so it can't lead anywhere else. Files are copied, and a copy gets a new name when its own is in use.
Only TextEdit changes a file there, by “save”: a text that is still the way it was opened. Nothing is ever deleted.

Requests, with tabs between the words:
    mode off|read|write                             what is allowed. Off until Native says otherwise.
    list FOLDER                                     “Documents/Letters”, or nothing for the six folders
    look FILE                                       a text or a picture for Quick Look and TextEdit
    take more|last TARGET SOURCE NAME…              copies from Hybrid's folder SOURCE to Native's folder TARGET
    give more|last TARGET SOURCE NAME…              the other way. The copy begins with “last”.
    save FILE                                       a text, from HANDOVER in Native's own folder: the length of the old text in
                                                    bytes, a new line, the old text and the new one. Requests are too short for it.
    stop

    /run/variants/status    to Native: how things are, one row for each subject. “changed” names the folders it has listed
                            in which another program has added, removed or renamed something since.
    /run/variants/list      the folder that was asked for last
    /run/variants/look/     the file that was asked for last"""
import ctypes
import errno
import os
from pathlib import Path
import secrets
import stat
import threading
import unicodedata

NAMES = ("Desktop", "Documents", "Downloads", "Music", "Pictures", "Videos")
OWN = NAMES+("Screenshots",)
FOLDER = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC
FILE = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC
NEW = os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW | os.O_CLOEXEC
ROWS = 2000             # items of a folder in one list
SCANNED = 20000         # entries that are looked at for it
ITEMS = 50000           # files and folders in one copy
CHOSEN = 5000           # names in one request to copy
LEVELS = 12             # folders inside each other, as in Native's own Finder
TEXTS = (".txt", ".html", ".htm", ".swift", ".js", ".py", ".json", ".css", ".md")
PICTURES = (".png", ".jpg", ".jpeg")
TEXT, PICTURE = 256*1024, 48*1024*1024
PIECE = 1 << 20
HANDOVER = ".save"
WATCHED, EVERY = 12, 2  # folders whose time is looked at, and the seconds between two looks

MISSING = "The item is no longer there."
REFUSED = "This place isn’t shared."
DEEP = "There are too many folders inside each other there."
MANY = "There are too many files in it for one copy."
SPACE = "There isn’t enough free space."
FAILED = "The file system reported a problem."
CHANGED = "Another program has changed the file."
LOCKED = "The file is locked."


class Problem(Exception):
    pass


def reason(error):
    if isinstance(error, Problem):
        return str(error)
    if error.errno in (errno.ENOSPC, errno.EDQUOT):
        return SPACE
    return MISSING if error.errno in (errno.ENOENT, errno.ELOOP, errno.ENOTDIR) else FAILED


def valid(name):
    """A name that Finder can show, and that a row of the answer can hold. Hidden files have none."""
    if not name or name[0] in ". " or name[-1] == " " or "/" in name:
        return False
    try:
        if len(name.encode("utf-8")) > 220:
            return False
    except UnicodeEncodeError:
        return False
    return not any(unicodedata.category(c) == "Cc" for c in name)


def plain(info):
    """A second name for a file could be one of a secret elsewhere, so a file with several is left out."""
    return stat.S_ISREG(info.st_mode) and info.st_nlink == 1


def rename(folder, old, new):
    """Gives a finished copy its name. It fails when the name is in use, also when that happened just now."""
    call = ctypes.CDLL(None, use_errno=True).renameat2
    if call(folder, os.fsencode(old), folder, os.fsencode(new), 1) != 0:        # RENAME_NOREPLACE
        code = ctypes.get_errno()
        raise OSError(code, os.strerror(code))


def numbered(name, count, folder):
    """“Memo 2.txt”. The end of a long name goes, so that there is room for the number."""
    stem, ext = (name, "") if folder else os.path.splitext(name)
    if len(ext.encode()) > 40:
        stem, ext = name, ""
    tail = f" {count}{ext}"
    while len((stem+tail).encode()) > 220:
        stem = stem[:-1]
    return stem.rstrip(" ")+tail


class Place:
    """Folders of one variant. Everything is reached through a descriptor of the folder above it."""
    def __init__(self, root, names, modes, levels=32):
        self.root, self.names, self.levels = root, names, levels
        self.file_mode, self.folder_mode = modes

    def open(self, path):
        parts = path.split("/") if path else []
        if len(parts) > self.levels or (parts and parts[0] not in self.names) or not all(map(valid, parts)):
            raise Problem(REFUSED)
        # The home folder itself may be a link. What it holds may not.
        fd = os.open(self.root, os.O_RDONLY | os.O_DIRECTORY | os.O_CLOEXEC)
        try:
            for part in parts:
                below = os.open(part, FOLDER, dir_fd=fd)
                os.close(fd)
                fd = below
            return fd
        except OSError:
            os.close(fd)
            raise

    def allowed(self, path, name):
        """Beside the six folders there are others in the home folder, and they don't exist here."""
        return valid(name) and (bool(path) or name in self.names)

    def list(self, path):
        """The items as (is a folder, name, bytes, time), and how many are left out."""
        fd = self.open(path)
        items, left = [], 0
        try:
            with os.scandir(fd) as entries:
                for count, entry in enumerate(entries):
                    if count >= SCANNED:
                        left += 1
                        break
                    if entry.name.startswith(".") or (not path and entry.name not in self.names):
                        continue
                    try:
                        info = entry.stat(follow_symlinks=False)
                    except OSError:
                        continue
                    folder = stat.S_ISDIR(info.st_mode)
                    if self.allowed(path, entry.name) and (folder or path and plain(info)):
                        items.append((folder, entry.name, info.st_size, int(info.st_mtime)))
                    else:
                        left += 1
        finally:
            os.close(fd)
        items.sort(key=lambda item: item[1].casefold())
        return items[:ROWS], left+max(0, len(items)-ROWS)

    def file(self, path):
        """A descriptor of a file and its size."""
        folder, _, name = path.rpartition("/")
        if not folder or not valid(name):
            raise Problem(REFUSED)
        above = self.open(folder)
        try:
            return regular(name, above)
        finally:
            os.close(above)


def regular(name, above):
    fd = os.open(name, FILE, dir_fd=above)
    info = os.fstat(fd)
    if not plain(info):
        os.close(fd)
        raise Problem(MISSING)
    return fd, info


def holder(base, parts):
    """The folder that holds an item of a tree."""
    fd = os.dup(base)
    try:
        for part in parts[:-1]:
            below = os.open(part, FOLDER, dir_fd=fd)
            os.close(fd)
            fd = below
        return fd
    except OSError:
        os.close(fd)
        raise


def erase(above, name):
    """Only for a copy of our own that isn't finished."""
    try:
        os.unlink(name, dir_fd=above)
        return
    except IsADirectoryError:
        pass
    except FileNotFoundError:
        return
    fd = os.open(name, FOLDER, dir_fd=above)
    try:
        for below in os.listdir(fd):
            erase(fd, below)
    finally:
        os.close(fd)
    os.rmdir(name, dir_fd=above)


class Tree:
    """What belongs to one chosen item. Hidden files, links and special files stay behind and are counted."""
    def __init__(self, above, name, room):
        self.rows, self.bytes, self.left, self.depth, self.room = [], 0, 0, 0, room
        self.add(above, (name,), True)

    def add(self, above, parts, first=False):
        if len(self.rows) >= self.room:
            raise Problem(MANY)
        if not valid(parts[-1]):
            self.left += 1
            return
        info = os.stat(parts[-1], dir_fd=above, follow_symlinks=False)
        if stat.S_ISDIR(info.st_mode):
            if len(parts) > 32:
                raise Problem(DEEP)
            self.rows.append((parts, True))
            self.depth = max(self.depth, len(parts))
            fd = os.open(parts[-1], FOLDER, dir_fd=above)
            try:
                for name in sorted(os.listdir(fd)):
                    self.add(fd, (*parts, name))
            finally:
                os.close(fd)
        elif plain(info):
            self.rows.append((parts, False))
            self.bytes += info.st_size
        elif first:
            raise Problem("It is a link or a special file, which Native doesn’t copy.")
        else:
            self.left += 1


class Copy:
    """One batch, in a thread of its own, so that Finder goes on."""
    def __init__(self, source, target, folder, wanted, changed):
        self.source, self.target, self.folder, self.wanted, self.changed = source, target, folder, wanted, changed
        self.stopped = threading.Event()
        self.done = self.total = self.left = 0
        self.made, self.note, self.running = [], "", True
        self.thread = threading.Thread(target=self.run, daemon=True)

    def run(self):
        name = ""
        try:
            target = self.target.open(self.folder)
            try:
                trees, count = [], 0
                for place, name in self.wanted:
                    if not self.source.allowed(place, name):
                        raise Problem(REFUSED)
                    above = self.source.open(place)
                    try:
                        tree = Tree(above, name, ITEMS-count)
                    finally:
                        os.close(above)
                    if tree.depth and self.folder.count("/")+1+tree.depth > min(LEVELS, self.target.levels):
                        raise Problem(DEEP)
                    trees.append((place, name, tree))
                    count += len(tree.rows)
                    self.total += tree.bytes
                    self.left += tree.left
                room = os.fstatvfs(target)
                if self.total >= room.f_bavail*room.f_frsize:
                    name = ""
                    raise Problem(SPACE)
                for place, name, tree in trees:
                    if self.stopped.is_set():
                        break
                    self.item(place, name, tree, target)
                if self.left:
                    self.note = ("1 hidden file or link was left out." if self.left == 1 else
                                 f"{self.left} hidden files and links were left out.")
            finally:
                os.close(target)
        except (Problem, OSError) as error:
            self.note = (f"“{name}”: " if valid(name) else "")+reason(error)
        finally:
            self.running = False
            self.changed()

    def item(self, place, name, tree, target):
        above = self.source.open(place)
        # The copy has a hidden name until it is complete, so that nothing half done is ever seen.
        hidden = ".copy-"+secrets.token_hex(8)
        try:
            for parts, folder in tree.rows:
                if self.stopped.is_set():
                    return
                into = holder(target, (hidden, *parts[1:]))
                try:
                    last = parts[-1] if parts[1:] else hidden
                    if folder:
                        os.mkdir(last, self.target.folder_mode, dir_fd=into)
                    else:
                        self.contents(above, parts, into, last)
                finally:
                    os.close(into)
            if self.stopped.is_set():
                return
            count, new = 1, name
            while True:
                try:
                    rename(target, hidden, new)
                    break
                except FileExistsError:
                    count += 1
                    new = numbered(name, count, tree.rows[0][1])
            self.made.append(new)
            self.changed()
        finally:
            os.close(above)
            erase(target, hidden)       # nothing is there any more when it went well

    def contents(self, above, parts, into, name):
        fd = holder(above, parts)
        try:
            source, info = regular(parts[-1], fd)
        finally:
            os.close(fd)
        try:
            out = os.open(name, NEW, self.target.file_mode, dir_fd=into)
            try:
                while not self.stopped.is_set() and (data := os.read(source, PIECE)):
                    self.done += len(data)
                    while data:
                        data = data[os.write(out, data):]
                    self.changed()
                os.utime(out, ns=(info.st_atime_ns, info.st_mtime_ns))
            finally:
                os.close(out)
        finally:
            os.close(source)


def replace(above, name, old, new):
    """Puts a new text in the place of the old one, whole or not at all."""
    def current():
        fd, info = regular(name, above)
        with os.fdopen(fd, "rb") as file:
            if info.st_size != len(old) or file.read(TEXT+1) != old:
                raise Problem(CHANGED)
        return info
    info = current()
    if not info.st_mode & 0o200 or info.st_uid != os.getuid():
        raise Problem(LOCKED)
    hidden = ".save-"+secrets.token_hex(8)
    fd = os.open(hidden, NEW, 0o600, dir_fd=above)
    try:
        with os.fdopen(fd, "wb") as out:
            out.write(new)
            out.flush()
            os.fchmod(fd, stat.S_IMODE(info.st_mode) & 0o777)
            os.fsync(fd)
        if (now := current()).st_ino != info.st_ino or now.st_mtime_ns != info.st_mtime_ns:
            raise Problem(CHANGED)
        os.replace(hidden, name, src_dir_fd=above, dst_dir_fd=above)
        hidden = None
        os.fsync(above)
    finally:
        if hidden:
            os.unlink(hidden, dir_fd=above)


def installed(home):
    return Path("/usr/lib/pacific-shell").is_dir() or (home/".config/pacific-shell").is_dir()


class Controller:
    def __init__(self, home=None, there=None):
        home = home or Path.home()
        self.there = installed(home) if there is None else there
        self.other = Place(home, NAMES, (0o666, 0o777))
        self.own = Place(home/".local/share/pacific-native", OWN, (0o600, 0o700), LEVELS)
        self.mode, self.answered = "off", 0
        self.folder = self.looked = self.saved = None
        self.looks = self.jobs = self.saves = 0
        self.watched, self.changed = {}, []
        self.job, self.waiting = None, []
        self.fresh = threading.Event()

    def open(self, place):
        self.place = place
        (place/"look").mkdir(mode=0o700)

    def close(self):
        """Also called after a request that makes no sense, so nothing ends here."""

    def finish(self):
        if self.job and self.job.running:
            self.job.stopped.set()
            self.job.thread.join(8)

    def timeout(self):
        return .1 if self.job and (self.job.running or self.fresh.is_set()) else EVERY if self.watched else None

    def time(self, path):
        try:
            fd = self.other.open(path)
        except (Problem, OSError):
            return 0
        try:
            return os.fstat(fd).st_mtime_ns
        finally:
            os.close(fd)

    def moved(self):
        """The time of a folder says that its names have changed. Each change is told once."""
        now = {path: self.time(path) for path in self.watched}
        self.changed = [path for path in now if now[path] != self.watched[path]]
        self.watched = now
        return bool(self.changed)

    # ---- requests
    def handle(self, packet, stopped):
        if packet == b"timeout":
            return self.status() if self.fresh.is_set() or self.moved() else None
        try:
            command, *words = packet.decode("utf-8").split("\t")
            action = {"mode": self.allow, "list": self.show, "look": self.look, "save": self.save, "take": self.take, "give": self.give,
                      "stop": self.stop}[command]
            action(*words)
        except (KeyError, TypeError, ValueError):
            pass        # A damaged request changes nothing. The answer tells Native how things are.
        self.answered += 1
        return self.status()

    def allow(self, mode):
        if mode not in ("off", "read", "write"):
            raise ValueError
        self.mode = mode
        if mode != "write":
            self.stop()
        if mode == "off":
            self.folder = self.looked = self.saved = None
            self.watched = {}
            self.clear()

    def shared(self):
        if self.mode == "off" or not self.there:
            raise Problem(REFUSED)

    def show(self, path):
        items, left, problem = [], 0, ""
        try:
            self.shared()
            before = self.time(path)        # what changes during the list is told as a change
            items, left = self.other.list(path)
            self.watched.pop(path, None)
            self.watched[path] = before
            if len(self.watched) > WATCHED:
                # The six folders stand in Finder all the time. Of the others, the one asked for longest ago goes.
                self.watched.pop(next((p for p in self.watched if p not in NAMES), path))
        except (Problem, OSError) as error:
            problem = reason(error)
        rows = [("folder" if folder else "file", name, size, time) for folder, name, size, time in items]
        (self.place/"next-list").write_text(table(rows), encoding="utf-8")
        os.replace(self.place/"next-list", self.place/"list")
        # A path that was refused can hold anything, so it isn't repeated.
        self.folder = (path if problem != REFUSED else "", problem, left)

    def clear(self):
        for old in (self.place/"look").iterdir():
            old.unlink()

    def look(self, path):
        name = problem = ""
        self.clear()
        self.looks += 1
        try:
            self.shared()
            ending = os.path.splitext(path)[1].lower()
            most = TEXT if ending in TEXTS else PICTURE if ending in PICTURES else 0
            if not most:
                raise Problem("Native can’t show this kind of file yet.")
            fd, info = self.other.file(path)
            with os.fdopen(fd, "rb") as source:
                data = source.read(most+1) if info.st_size <= most else b""
            if not data and info.st_size or len(data) > most:
                raise Problem("This file is too large to show.")
            name = f"{self.looks}{ending}"
            (self.place/"look"/name).write_bytes(data)
        except (Problem, OSError) as error:
            name, problem = "", reason(error)
        self.looked = (self.looks, path if problem != REFUSED else "", name, problem)

    def save(self, path):
        problem = ""
        self.saves += 1
        try:
            self.shared()
            folder, _, name = path.rpartition("/")
            if self.mode != "write" or not folder or not valid(name) or os.path.splitext(name)[1].lower() not in TEXTS:
                raise Problem(REFUSED)
            # Native's own folder is the only place that it can write to.
            own = self.own.open("")
            try:
                fd, _ = regular(HANDOVER, own)
                with os.fdopen(fd, "rb") as file:
                    length, _, texts = file.read(2*TEXT+64).partition(b"\n")
                os.unlink(HANDOVER, dir_fd=own)
            finally:
                os.close(own)
            old, new = texts[:int(length)], texts[int(length):]
            if int(length) > len(texts) or len(old) > TEXT or len(new) > TEXT:
                raise Problem(FAILED)
            above = self.other.open(folder)
            try:
                replace(above, name, old, new)
            finally:
                os.close(above)
        except (Problem, OSError, ValueError) as error:
            problem = FAILED if isinstance(error, ValueError) else reason(error)
        self.saved = (self.saves, problem)

    def take(self, part, target, source, *names):
        self.copy(self.other, self.own, self.mode != "off", part, target, source, names)

    def give(self, part, target, source, *names):
        self.copy(self.own, self.other, self.mode == "write", part, target, source, names)

    def copy(self, source, target, allowed, part, folder, place, names):
        if part not in ("more", "last") or not folder or not names or self.job and self.job.running:
            raise ValueError
        if self.waiting and self.waiting[0][:3] != (source, target, folder):
            self.waiting = []
        self.waiting += [(source, target, folder, place, name) for name in names]
        if len(self.waiting) > CHOSEN:
            self.waiting = []
            raise ValueError
        if part == "more":
            return
        wanted, self.waiting = [row[3:] for row in self.waiting], []
        self.jobs += 1
        self.job = Copy(source, target, folder, wanted, self.fresh.set)
        if not allowed or not self.there:
            self.job.running, self.job.note = False, REFUSED
            return
        self.job.thread.start()

    def stop(self):
        self.waiting = []
        if self.job:
            self.job.stopped.set()

    # ---- the answer
    def status(self):
        self.fresh.clear()
        rows = [("state", self.answered, self.mode, int(self.there))]
        if self.folder:
            rows.append(("folder", *self.folder))
        if self.looked:
            rows.append(("look", *self.looked))
        if self.saved:
            rows.append(("saved", *self.saved))
        if self.changed:
            rows += [("changed", path) for path in self.changed]
            self.changed = []
        if self.job:
            job, running = self.job, self.job.running
            rows.append(("job", self.jobs, "running" if running else "done", job.done, job.total, job.note))
            if not running:
                rows += [("made", name) for name in job.made]
        return table(rows)


def table(rows):
    return "".join("\t".join(map(str, row))+"\n" for row in rows)
