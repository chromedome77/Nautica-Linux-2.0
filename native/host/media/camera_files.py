"""Read-only camera discovery, photo dates and non-destructive downloads.

The engine of Hybrid's Image Capture, without its toolkit. Nothing here writes to a card,
and nothing here decodes a picture: headers are read with struct, pixels in camera_decoder.py."""
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from datetime import datetime
import os
import hashlib
from pathlib import Path
import stat
import json
import shutil
import struct
import tempfile
import threading

SONY = {".arw", ".sr2", ".srf"}
RAW = SONY | {".dng", ".cr2", ".cr3", ".nef", ".nrw", ".orf", ".rw2", ".raf", ".pef"}

MOVIES = {".mp4", ".mov", ".m4v", ".avi", ".mts", ".m2ts", ".mpg", ".mxf"}
MEDIA = RAW | MOVIES | {".jpg", ".jpeg", ".heic", ".heif", ".hif", ".png", ".tif", ".tiff", ".webp", ".avif"}
CAMERA_DIRS = {"dcim", "private/m4root/clip", "private/avchd/bdmv/stream", "mp_root"}
HEAD = 128*1024


@dataclass(frozen=True)
class Glance:
    """What the first 128 KiB of a photo tell: enough for a date folder and a picture in a grid."""
    taken: datetime | None = None
    turn: int = 1
    tiny: bytes = b""       # the 160 pixel JPEG of the camera
    preview: tuple = ()     # where the Full HD JPEG is: (offset, size)
    adobe: bool = False


def directory(head, base, at):
    """One TIFF directory as {tag: value or (offset, bytes)}, and where the next one is. Damaged entries are left out."""
    order = {b"II":"<", b"MM":">"}[head[base:base+2]]
    count, = struct.unpack_from(order+"H", head, base+at)
    found = {}
    for n in range(min(count, 512)):
        try:
            tag, kind, size, value = struct.unpack_from(order+"HHII", head, base+at+2+n*12)
        except struct.error:
            return found, 0
        if kind == 3 and size == 1:
            value, = struct.unpack_from(order+"H", head, base+at+2+n*12+8)
        elif kind in (2, 7) and size > 4:
            value = head[base+value:base+value+size]
        found[tag] = value
    try:
        return found, struct.unpack_from(order+"I", head, base+at+2+count*12)[0]
    except struct.error:
        return found, 0


def glance(path):
    """Read a Sony RAW's or JPEG's header in one go. On a card this is one small request, not the whole file."""
    with Path(path).open("rb", buffering=0) as stream:
        head = stream.read(HEAD)
    base = 0
    if head[:2] == b"\xff\xd8":
        base = head.find(b"Exif\0\0", 0, 4096)+6
        if base < 6:
            return Glance()
    try:
        start, = struct.unpack_from({b"II":"<I", b"MM":">I"}[head[base:base+2]], head, base+4)
        main, following = directory(head, base, start)
        photo = directory(head, base, main[34665])[0] if isinstance(main.get(34665), int) else {}
        small = directory(head, base, following)[0] if following else {}
    except (KeyError, struct.error):
        return Glance()
    taken = None
    for value in (photo.get(36867), photo.get(36868), main.get(306)):
        try:
            taken = datetime.strptime(value[:19].decode("ascii"), "%Y:%m:%d %H:%M:%S")
            break
        except (TypeError, ValueError):
            continue
    tiny = b""
    at, size = small.get(513), small.get(514)
    if isinstance(at, int) and isinstance(size, int) and size < 65536:
        tiny = head[base+at:base+at+size]
        if len(tiny) != size or tiny[:2] != b"\xff\xd8":
            tiny = b""
    preview = ()
    if base:
        # A Sony JPEG keeps a second, smaller picture after the first. The MPF directory says where.
        mark = head.find(b"MPF\0")
        if mark > 0:
            try:
                order = {b"II":"<", b"MM":">"}[head[mark+4:mark+6]]
                begin, = struct.unpack_from(order+"I", head, mark+8)
                entries = directory(head, mark+4, begin)[0].get(0xB002, b"")
                for n in range(1, len(entries)//16):
                    kind, size, at = struct.unpack_from(order+"III", entries, n*16)
                    if kind & 0xffffff in (0x10001, 0x10002):
                        preview = (mark+4+at, size)
            except (KeyError, TypeError, struct.error):
                pass
    elif isinstance(main.get(513), int) and isinstance(main.get(514), int):
        preview = (main[513], main[514])
    if preview and not 0 < preview[1] <= 32*1024*1024:
        preview = ()
    turn = main.get(274)
    return Glance(taken, turn if turn in range(1, 9) else 1, tiny, preview, photo.get(40961) == 2)


@dataclass(frozen=True)
class Item:
    path: Path
    size: int
    modified: int
    taken: datetime
    remote: bool = False
    look: Glance = field(default=Glance(), compare=False, repr=False)

    @property
    def kind(self):
        ext = self.path.suffix.lower()
        return ("Sony RAW" if ext in SONY else "RAW" if ext in RAW else
                "Movie" if ext in MOVIES else ext[1:].upper())


def capture_date(path, fallback):
    """Use the camera's calendar day, without a time zone conversion. Otherwise the date of the file."""
    try:
        if path.suffix.lower() in RAW | {".jpg", ".jpeg"}:
            return glance(path).taken or fallback
    except OSError:
        pass
    return fallback


@dataclass(eq=False)
class Shot:
    """One press of the shutter: a RAW, a JPEG or both. A movie is a shot of its own."""
    items: list
    skipped: bool = False

    @property
    def name(self):
        return self.items[0].path.stem

    @property
    def face(self):
        """The file whose preview is the quickest to read."""
        return next((i for i in self.items if i.path.suffix.lower() in SONY), self.items[0])

    def chosen(self, formats):
        """The files that an import takes. Movies come along with every choice."""
        if formats == "both":
            return self.items
        return [i for i in self.items if i.path.suffix.lower() in MOVIES or (i.path.suffix.lower() in RAW) == (formats == "raw")]


def shots(items):
    found = {}
    for item in items:
        # A movie and a photo can have the same number.
        key = item.path.with_suffix(""), item.path.suffix.lower() in MOVIES
        found.setdefault(key, Shot([])).items.append(item)
    return list(found.values())


def directories(root):
    """Match names case-insensitively on cards formatted on other systems."""
    def find(folder, patterns):
        try:
            for entry in folder.iterdir():
                name = entry.name.casefold()
                matches = [part for part in patterns if part.split("/")[0] == name]
                if not matches or entry.is_symlink() or not entry.is_dir():
                    continue
                if name in matches:
                    yield entry
                else:
                    yield from find(entry, [part.split("/", 1)[1] for part in matches])
        except OSError:
            return
    return tuple(sorted(find(root, CAMERA_DIRS)))


def camera_folders(root, remote=False):
    """MTP exposes one folder per storage slot above DCIM."""
    found = directories(root)
    if remote and not found:
        try:
            return tuple(folder for slot in root.iterdir() if not slot.is_symlink() and slot.is_dir()
                         for folder in directories(slot))
        except OSError:
            return ()
    return found


def scan(roots, stopped, remote=False):
    """Yield batches on a worker thread. Ignore links, dot files and special files."""
    def fail(problem):
        raise problem
    batch = []
    for root in roots:
        for folder, children, names in os.walk(root, onerror=fail):
            parent = Path(folder)
            children[:] = sorted(d for d in children if not d.startswith(".") and not (parent/d).is_symlink())
            before = None
            for name in sorted(names):
                if stopped.is_set():
                    return
                path = parent/name
                if name.startswith(".") or path.suffix.lower() not in MEDIA:
                    continue
                info = path.lstat()
                if not stat.S_ISREG(info.st_mode) or not info.st_size:
                    continue
                try:
                    date = datetime.fromtimestamp(info.st_mtime) if info.st_mtime > 0 else datetime.now()
                except (OSError, OverflowError, ValueError):
                    date = datetime.now()
                # Opening an MTP item may transfer the entire file. Inspect it only after Download.
                # A RAW and its JPEG always come in the same batch.
                if len(batch) >= 16 and batch[-1].path.with_suffix("") != path.with_suffix(""):
                    yield batch
                    batch = []
                look = Glance()
                if not remote and path.suffix.lower() not in MOVIES:
                    if before and before.path.stem == path.stem and abs(before.modified-info.st_mtime_ns) <= 2e9:
                        look = before.look  # The JPEG of the RAW just read. Don't open it as well.
                    elif path.suffix.lower() in RAW | {".jpg", ".jpeg"}:
                        look = glance(path)
                    date = look.taken or capture_date(path, date)
                batch.append(Item(path, info.st_size, info.st_mtime_ns, date, remote, look))
                before = batch[-1] if look.taken else None
    if batch:
        yield batch


class Library:
    """The photos that are in Pictures already, in any folder, whichever way they got there."""
    def __init__(self, pictures):
        self.found = {}
        for folder, children, names in os.walk(pictures):
            children[:] = [d for d in children if not d.startswith(".")]
            for name in names:
                if not name.startswith(".") and os.path.splitext(name)[1].lower() in MEDIA:
                    self.found.setdefault(name.casefold(), []).append(Path(folder)/name)

    def existing(self, item):
        """Same name, size and time. The numbers of a camera start again, so the name alone says nothing."""
        for path in self.found.get(item.path.name.casefold(), ()):
            try:
                info = path.lstat()
            except OSError:
                continue
            if stat.S_ISREG(info.st_mode) and info.st_size == item.size and abs(info.st_mtime_ns-item.modified) <= 2e9:
                return path


class Cancelled(Exception):
    pass


def check(stopped):
    if stopped.is_set():
        raise Cancelled()


def same_file(left, right, size, stopped):
    try:
        info = right.lstat()
        if not stat.S_ISREG(info.st_mode) or info.st_size != size:
            return False
        with left.open("rb") as a, right.open("rb") as b:
            while True:
                check(stopped)
                block = a.read(1024*1024)
                if block != b.read(1024*1024):
                    return False
                if not block:
                    return True
    except FileNotFoundError:
        return False


BLOCK, AHEAD = 4*1024*1024, 16*1024*1024


def download(item, pictures, dated, stopped, progress=lambda n: None):
    """Copy one file, and return its place and whether it is new."""
    return fetch(item, pictures, dated, stopped, progress)()


def fetch(item, pictures, dated, stopped, progress=lambda n: None):
    """Read one file from the card. The returned function checks and publishes the copy, and must be called once.

    Only this half needs the card, so the next file can be read while the last one is checked."""
    check(stopped)
    src = item.path
    pictures.mkdir(mode=0o700, parents=True, exist_ok=True)
    def directory(day):
        if not dated:
            return pictures
        folder = pictures/day.date().isoformat()
        folder.mkdir(mode=0o700, exist_ok=True)
        if folder.is_symlink() or not folder.is_dir():
            raise OSError("The date folder must be a regular folder.")
        return folder

    def unchanged(info):
        if not stat.S_ISREG(info.st_mode) or (info.st_size, info.st_mtime_ns) != (item.size, item.modified):
            raise OSError("The file changed. Refresh the camera and try again.")

    unchanged(src.lstat())
    folder = pictures if item.remote else directory(item.taken)
    if not item.remote and same_file(src, folder/src.name, item.size, stopped):
        return lambda: (folder/src.name, False)
    # Use a hidden, private staging file. No changes, even temporary ones, on the card.
    out = tempfile.NamedTemporaryFile(dir=folder, prefix=".camera-", suffix=src.suffix, delete=False)
    temp = Path(out.name)
    digest = hashlib.sha256()
    try:
        written = 0
        with out, open(os.open(src, os.O_RDONLY | os.O_NOFOLLOW), "rb", buffering=0) as source:
            unchanged(os.fstat(source.fileno()))
            while True:
                if not item.remote:
                    # Keep the card busy while this block is hashed and written.
                    os.posix_fadvise(source.fileno(), written, AHEAD, os.POSIX_FADV_WILLNEED)
                block = source.read(BLOCK)
                if not block:
                    break
                check(stopped)
                digest.update(block)
                out.write(block)
                written += len(block)
                progress(written)
            if written != item.size:
                raise OSError("The camera sent an incomplete file.")
            unchanged(os.fstat(source.fileno()))
    except BaseException:
        temp.unlink(missing_ok=True)
        raise
    return lambda: publish(item, temp, digest, folder, directory if item.remote and dated else None, stopped)


def publish(item, temp, digest, folder, directory, stopped):
    """Check what the disk holds, then name it with link(2), which never replaces an existing file."""
    src = item.path
    try:
        with temp.open("rb") as saved:
            os.fsync(saved.fileno())
            # Without this, the check would read memory and not the disk.
            os.posix_fadvise(saved.fileno(), 0, 0, os.POSIX_FADV_DONTNEED)
            if hashlib.file_digest(saved, "sha256").digest() != digest.digest():
                raise OSError("The saved copy could not be verified.")
        if directory:
            folder = directory(capture_date(temp, item.taken))
        if item.modified > 0:
            os.utime(temp, ns=(item.modified, item.modified))
        number = 1
        while True:
            check(stopped)
            target = folder/(src.name if number == 1 else f"{src.stem} {number}{src.suffix}")
            try:
                os.link(temp, target)
                return target, True
            except FileExistsError:
                if same_file(temp, target, item.size, stopped):
                    return target, False
                number += 1
    finally:
        temp.unlink(missing_ok=True)


def transfer(items, pictures, dated, stopped, history, progress=lambda n, item, amount: None):
    """Copy files one after the other, and check each while the next one is read.

    Returns the saved places by source, how many were there already, and what went wrong."""
    copied, there, errors = {}, 0, []
    room = threading.Semaphore(3)

    def finish(item, publish):
        nonlocal there
        try:
            place, new = publish()
            history.remember(item, place)
            copied[item.path] = place
            there += not new
        except Cancelled:
            pass
        except OSError as problem:
            errors.append(f"{item.path.name} — {problem.strerror or problem}")
        finally:
            room.release()

    def known(item):
        """An import that is still in place needs no second look at the card."""
        place = history.existing(item)
        folder = pictures/item.taken.date().isoformat() if dated else pictures
        return place if place and (item.remote or place.parent == folder) else None

    present = {item.path: place for item in items if (place := known(item))}
    needed = sum(item.size for item in items if item.path not in present)
    pictures.mkdir(mode=0o700, parents=True, exist_ok=True)
    if needed and needed+256*1024*1024 > shutil.disk_usage(pictures).free:
        return copied, there, ["There is not enough free space for these photos."]
    amount = 0
    with ThreadPoolExecutor(1) as checker:
        for n, item in enumerate(items, 1):
            if stopped.is_set() or errors:
                break
            if item.path in present:
                copied[item.path] = present[item.path]
                there += 1
            else:
                room.acquire()
                try:
                    progress(n, item, amount)
                    ready = fetch(item, pictures, dated, stopped, lambda part: progress(n, item, amount+part))
                except (Cancelled, OSError) as problem:
                    room.release()
                    if isinstance(problem, OSError):
                        errors.append(f"{item.path.name} — {problem.strerror or problem}")
                    break
                checker.submit(finish, item, ready)
            amount += item.size
    return copied, there, errors


class History:
    """What was imported before, and which photos the person didn't want.

    Hybrid's Image Capture keeps the same file. Only the changes made here are merged into it."""
    def __init__(self, file):
        self.file = file
        self.changes = {}
        self.records = self.read()

    def read(self):
        try:
            records = json.loads(self.file.read_text())
            return records if isinstance(records, dict) else {}
        except (OSError, ValueError):
            return {}

    def put(self, key, value):
        self.changes[key] = value
        if value is None:
            self.records.pop(key, None)
        else:
            self.records[key] = value

    @staticmethod
    def key(item):
        return f"{item.path.parent.name}/{item.path.name}/{item.size}/{item.modified}"

    def remember(self, item, destination):
        self.put(self.key(item), [str(destination), destination.stat().st_ctime_ns])

    def existing(self, item):
        try:
            name, stamp = self.records[self.key(item)]
            info = Path(name).lstat()
            if stat.S_ISREG(info.st_mode) and info.st_size == item.size and info.st_ctime_ns == stamp:
                return Path(name)
        except (OSError, KeyError, TypeError, ValueError):
            pass

    def skip(self, item, skipped=True):
        key = "skip:"+self.key(item)
        if skipped:
            self.put(key, True)
        elif key in self.records:
            self.put(key, None)

    def skipped(self, item):
        return "skip:"+self.key(item) in self.records

    def save(self):
        if not self.changes:
            return
        records = self.read()
        for key, value in self.changes.items():
            if value is None:
                records.pop(key, None)
            else:
                records[key] = value
        self.file.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        with tempfile.NamedTemporaryFile("w", dir=self.file.parent, prefix=".camera-", delete=False) as out:
            try:
                json.dump(records, out)
                out.flush()
                os.fsync(out.fileno())
                os.replace(out.name, self.file)
            except BaseException:
                os.unlink(out.name)
                raise
        self.records = records
        self.changes = {}
