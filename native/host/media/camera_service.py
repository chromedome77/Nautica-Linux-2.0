"""Image Capture's host half: find cameras, list their photos, copy the chosen ones to Pictures.

The desktop never names a file. It sends the numbers of rows in the last list, with the number of
that list, so an old request can't reach a new camera. Cards are only read. Copies go to the
account's Pictures folder and never replace a file. Pixels are decoded in a sealed-off process."""
from collections import OrderedDict
from dataclasses import dataclass, field
from pathlib import Path
import os
import pwd
import re
import shlex
import stat
import struct
import subprocess
import threading
import time

from host.media import camera_files as media
from host.media.camera_decoder import HEADER, LIMIT
from host.core.isolation import stop
from host.core.registry import REGISTRY, executable

ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
MOST = 20000          # items in one list: the choice of the person has to fit in one request
KEPT = 400            # previews in memory-backed storage
SMALL, LARGE = 420, 2048
MAKERS = ("sony", "canon", "nikon", "fujifilm", "olympus", "panasonic", "leica")
FORMATS = ("both", "raw", "jpeg")


@dataclass(frozen=True)
class Source:
    root: Path
    name: str
    folders: tuple
    remote: bool = False
    manual: bool = False
    speed: int = field(default=0, compare=False)  # of the USB link, in Mbit/s


# ------------------------------------------------------------ words

def plain(text, limit=120):
    """A name from a card in one short row. It can hold anything."""
    text = "".join(c if c.isprintable() else "�" for c in str(text))
    return text if len(text) <= limit else text[:limit-1]+"…"


def amount(size):
    """Sizes as Finder of the Hybrid desktop writes them."""
    if size < 1000:
        return f"{size} byte{'' if size == 1 else 's'}"
    for unit in ("kB", "MB", "GB"):
        size /= 1000
        if size < 1000:
            break
    else:
        size, unit = size/1000, "TB"
    return f"{size:.1f} {unit}"


def duration(seconds):
    return f"{max(1, round(seconds))} s" if seconds < 90 else f"{round(seconds/60)} min"


def chosen(mask, count):
    """Row numbers from six bits per character."""
    if len(mask) != (count+5)//6:
        raise ValueError
    return [n for n in range(count) if ALPHABET.index(mask[n//6]) >> n%6 & 1]


# ------------------------------------------------------------ cameras

def pictures_folder(home):
    """The account's Pictures folder, wherever it was moved to inside the home folder."""
    try:
        for line in (home/".config/user-dirs.dirs").read_text().splitlines():
            if line.startswith("XDG_PICTURES_DIR="):
                name = shlex.split(line.partition("=")[2])[0]
                path = Path(name.replace("$HOME", str(home), 1))
                if home in path.parents and ".." not in path.parts:
                    return path
    except (OSError, ValueError, IndexError):
        pass
    return home/"Pictures"


def mounted(table="/proc/self/mountinfo"):
    """Removable disks and phones that are open for this account, as (folder, device number)."""
    user = Path("/run/media")/pwd.getpwuid(os.getuid()).pw_name
    places = (user, Path("/media"), Path("/mnt"))
    for line in Path(table).read_text(errors="replace").splitlines():
        parts = line.split()
        path = Path(re.sub(r"\\([0-7]{3})", lambda m: chr(int(m[1], 8)), parts[4]))
        if any(place in path.parents for place in places):
            yield path, parts[2]
    shared = Path("/run/user")/str(os.getuid())/"gvfs"
    try:
        for path in sorted(shared.iterdir()):
            if path.name.startswith(("mtp:", "gphoto2:")):
                yield path, ""
    except OSError:
        pass


def usb(number):
    """Maker and model of the camera behind a disk, and the speed of its cable in Mbit/s."""
    try:
        for parent in (Path("/sys/dev/block")/number).resolve(strict=True).parents:
            if (parent/"idVendor").is_file():
                speed = int(float((parent/"speed").read_text()))
                make = (parent/"manufacturer").read_text().strip()
                product = (parent/"product").read_text().strip()
                if make.lower() not in MAKERS:
                    return "", speed
                return (product if product.lower().startswith(make.lower()) else f"{make} {product}"), speed
    except (OSError, ValueError):
        pass
    return "", 0


def sample():
    """Tests name their own folder and never look at the computer's real cameras."""
    return Path(os.environ["PACIFIC_CAMERA"]) if os.environ.get("PACIFIC_CAMERA") else None


def testing():
    return os.environ.get("PACIFIC_TEST") == "1"


def cameras():
    if testing():
        root = sample()
        folders = media.camera_folders(root) if root and root.is_dir() else ()
        return [Source(root, "Sony ILCE-7C", folders)] if folders else []
    found = []
    for path, number in mounted():
        remote = not number
        folders = media.camera_folders(path, remote)
        if folders:
            name, speed = ("", 0) if remote else usb(number)
            found.append(Source(path, name or path.name, folders, remote, speed=speed))
    return found


def disks():
    """What changes when something is plugged in or taken out."""
    if testing():
        return ()
    try:
        return tuple(sorted(os.listdir("/sys/class/block"))), tuple(mounted())
    except OSError:
        return ()


def connect():
    """Open cards of cameras and card readers as Finder does. No unlocking and no password."""
    if testing():
        return
    open_already = {line.split()[2] for line in Path("/proc/self/mountinfo").read_text().splitlines()}
    for device in sorted(Path("/sys/class/block").iterdir()):
        try:
            number = (device/"dev").read_text().strip()
            facts = dict(line[2:].split("=", 1) for line in (Path("/run/udev/data")/("b"+number)).read_text().splitlines()
                         if line.startswith("E:") and "=" in line)
        except OSError:
            continue
        if (number in open_already or facts.get("ID_FS_TYPE") not in ("vfat", "exfat") or
                facts.get("ID_FS_LABEL", "").upper() == "PMHOME" or not re.fullmatch("[a-z0-9]+", device.name)):
            continue
        card = any(key.startswith(("ID_DRIVE_FLASH", "ID_DRIVE_MEDIA_FLASH")) for key in facts)
        if usb(number)[0] or card:
            try:
                subprocess.run(["/usr/bin/udisksctl", "mount", "--no-user-interaction", "-b", "/dev/"+device.name],
                               stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=20)
            except (OSError, subprocess.TimeoutExpired):
                pass


# ------------------------------------------------------------ previews

def sealed():
    here = Path(__file__).resolve().parent
    return [executable(REGISTRY["bwrap"]), "--unshare-user", "--unshare-net", "--unshare-pid", "--unshare-ipc",
            "--unshare-uts", "--disable-userns", "--die-with-parent", "--new-session", "--clearenv", "--cap-drop", "ALL",
            "--ro-bind", "/usr", "/usr", "--symlink", "usr/lib", "/lib", "--symlink", "usr/lib", "/lib64",
            "--ro-bind", str(here/"camera_decoder.py"), "/decoder.py", "--proc", "/proc", "--dev", "/dev",
            "--size", "268435456", "--tmpfs", "/tmp", "--", "/usr/bin/python3", "-I", "/decoder.py"]


class Decoder:
    def __init__(self):
        self.process = None

    def picture(self, data, edge, turn=1, adobe=False, raw=False):
        if not 0 < len(data) <= LIMIT:
            return b""
        for _ in range(2):
            if not self.process or self.process.poll() is not None:
                self.process = subprocess.Popen(sealed(), stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                                stderr=subprocess.DEVNULL, env={"PATH": "/usr/bin"})
            # A picture that hangs the decoder ends the decoder.
            clock = threading.Timer(45, self.process.kill)
            clock.start()
            try:
                self.process.stdin.write(HEADER.pack(len(data), edge, turn, adobe, raw)+data)
                self.process.stdin.flush()
                size, = struct.unpack("<I", self.process.stdout.read(4))
                if size > 32*1024*1024:
                    raise ValueError
                picture = self.process.stdout.read(size)
                return picture if len(picture) == size else b""
            except (OSError, ValueError, struct.error):
                self.close()
                return b""
            finally:
                clock.cancel()

    def close(self):
        if self.process:
            stop(self.process)
            for pipe in (self.process.stdin, self.process.stdout):
                try:
                    pipe.close()
                except OSError:
                    pass
            self.process = None


def contents(path, start=0, size=None):
    """Bytes of a regular file. Never through a link."""
    with open(os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC), "rb", buffering=0) as stream:
        info = os.fstat(stream.fileno())
        if not stat.S_ISREG(info.st_mode) or (size or info.st_size) > LIMIT:
            raise OSError("Not a photo")
        stream.seek(start)
        data, left = bytearray(), size or info.st_size
        while left > 0 and (part := stream.read(left)):
            data += part
            left -= len(part)
        return bytes(data)


def preview(decoder, item, place, edge):
    """The camera's own preview when there is one, so a grid never reads whole photos from a card."""
    suffix = item.path.suffix.lower()
    if suffix in media.MOVIES:
        still = item.path.parent.parent/"THMBNL"/(item.path.stem+"T01.JPG")
        return decoder.picture(contents(still), edge) if still.is_file() else b""
    if item.remote and place == item.path:
        return b""  # Opening it would transfer the whole photo.
    look = media.Glance()
    if suffix in media.RAW | {".jpg", ".jpeg"}:
        look = media.glance(place)
        if look.preview and (suffix in media.RAW or edge <= 1080):
            picture = decoder.picture(contents(place, *look.preview), edge, look.turn, look.adobe)
            if picture:
                return picture
    raw = suffix in media.RAW
    return decoder.picture(contents(place), edge, 1, look.adobe and not raw, raw)


# ------------------------------------------------------------ the service

class Controller:
    def __init__(self):
        self.lock = threading.RLock()
        self.wake = threading.Condition(self.lock)
        self.folder = None
        self.working = 0  # previews that are being made, also those of a card that is closed by now
        self.reset()

    def reset(self):
        self.active = self.changed = self.scanning = self.busy = False
        self.sources, self.source, self.manual = [], None, None
        self.items, self.shots, self.saved = [], [], {}
        self.generation = getattr(self, "generation", 0)+1
        self.revision = self.made = 0
        # Goes on after closing. The desktop waits for a new number, and would miss one that starts over.
        self.answered = getattr(self, "answered", 0)
        self.note = self.result = self.summary = self.fault = ""
        self.fraction = 0
        self.stop_scan, self.stop_copy = threading.Event(), threading.Event()
        self.queue, self.files, self.workers, self.copier = OrderedDict(), OrderedDict(), [], None
        self.seen, self.checked = (), 0
        self.place, self.choices = None, []
        self.history = None

    def open(self, folder):
        """The channel's own folder, which the desktop sees read-only."""
        self.folder = folder
        (folder/"thumbs").mkdir(mode=0o700)

    def timeout(self):
        if not self.active:
            return None
        return .05 if self.scanning or self.busy or self.queue or self.working or self.changed else 1.5

    # -------------------------------------------------------- requests

    def handle(self, packet, stopped):
        if packet == b"timeout":
            if time.monotonic()-self.checked > 1.4 and not self.busy:
                self.checked = time.monotonic()
                now = disks()
                if now != self.seen:
                    self.seen = now
                    self.background(self.discover)
            return self.status() if self.changed else None
        try:
            command, *values = packet.decode("ascii").split("\t")
            action = {"open": self.start, "close": self.leave, "refresh": self.refresh, "source": self.pick,
                      "look": self.look, "import": self.download, "stop": self.cancel, "browse": self.browse,
                      "choose": self.choose}[command]
            with self.lock:
                action(*values)
        except (KeyError, TypeError, ValueError, IndexError, UnicodeError):
            pass  # An old or damaged request changes nothing. The answer tells the desktop where things are.
        self.answered += 1
        return self.status()

    def background(self, work, *values):
        def run():
            try:
                work(*values)
            except OSError:
                with self.lock:
                    self.fault = "Couldn’t read the camera. Reconnect it and click Refresh."
                    self.changed = True
        thread = threading.Thread(target=run, daemon=True)
        thread.start()
        return thread

    def current(self, generation):
        if int(generation) != self.generation:
            raise ValueError

    def start(self):
        if self.active:
            return
        self.active, self.seen, self.checked = True, disks(), time.monotonic()
        self.home = Path.home()
        self.pictures = pictures_folder(self.home)
        self.history = media.History(self.home/".local/state/pacific-shell/camera-imports.json")
        for _ in range(2):
            worker = threading.Thread(target=self.work, daemon=True)
            self.workers.append(worker)
            worker.start()
        self.background(self.find)

    def find(self):
        connect()
        self.discover()

    def refresh(self):
        if self.active and not self.busy:
            self.fault = ""
            self.background(self.again)

    def again(self):
        connect()
        self.discover(force=True)

    def leave(self):
        if self.busy:
            return
        self.close()

    def pick(self, number):
        if self.active and not self.busy:
            source = self.sources[self.index(number, self.sources)]
            if source != self.source:
                self.read(source)

    @staticmethod
    def index(text, rows):
        number = int(text)
        if not 0 <= number < len(rows):
            raise ValueError
        return number

    def look(self, generation, edge, numbers):
        self.current(generation)
        edge = int(edge)
        if edge not in (SMALL, LARGE):
            raise ValueError
        wanted = OrderedDict(((self.index(n, self.items), edge), True) for n in numbers.split(",")[:200])
        # What is on the screen now comes first, and what has left it isn't wanted any more.
        large = [key for key in self.queue if key[1] == LARGE and edge == SMALL]
        self.queue = OrderedDict((key, True) for key in (*large, *wanted) if key not in self.files)
        self.wake.notify_all()

    def cancel(self):
        self.stop_copy.set()
        if self.busy:
            self.note = "Stopping…"
            self.changed = True

    # -------------------------------------------------------- cameras

    def discover(self, force=False):
        found = cameras()
        with self.lock:
            if not self.active or self.busy:
                return
            if self.manual and self.manual.root.is_dir() and all(s.root != self.manual.root for s in found):
                found.append(self.manual)
            self.sources = found
            self.changed = True
            same = next((s for s in found if self.source and s.root == self.source.root), None)
            if same and not force:
                return
            self.read(same or (found[0] if found else None))

    def read(self, source):
        """Start a new list. Everything that belongs to the last one ends here."""
        self.stop_scan.set()
        self.stop_scan = event = threading.Event()
        self.generation += 1
        self.source = source
        self.items, self.shots, self.saved = [], [], {}
        self.result = self.summary = self.fault = self.note = ""
        self.queue.clear()
        for name in self.files.values():
            name.unlink(missing_ok=True)
        self.files.clear()
        self.scanning = bool(source)
        self.write_list()
        if source:
            self.background(self.scan, source, event)

    def scan(self, source, event):
        problem = ""
        written = 0
        try:
            library = media.Library(self.pictures)
            for batch in media.scan(source.folders, event, source.remote):
                saved = {i.path: place for i in batch if (place := self.history.existing(i) or library.existing(i))}
                with self.lock:
                    if event.is_set():
                        return
                    room = MOST-len(self.items)
                    self.items += batch[:room]
                    self.saved.update(saved)
                    if len(batch) > room:
                        problem = f"Only the first {MOST:,} items are shown."
                        break
                    if time.monotonic()-written > .4:
                        self.write_list()
                        written = time.monotonic()
        except OSError:
            problem = "Couldn’t read the camera. Reconnect it and click Refresh."
        with self.lock:
            if not event.is_set():
                self.scanning = False
                self.fault = problem
                self.write_list()

    # -------------------------------------------------------- previews

    def work(self):
        decoder = Decoder()
        try:
            while True:
                with self.lock:
                    # The card is quicker with one reader.
                    while self.active and (not self.queue or self.busy):
                        self.wake.wait()
                    if not self.active:
                        return
                    key, _ = self.queue.popitem(last=False)
                    generation, item = self.generation, self.items[key[0]]
                    place = self.saved.get(item.path, item.path)
                    self.working += 1
                try:
                    picture = preview(decoder, item, place, key[1])
                except (OSError, ValueError):
                    picture = b""
                with self.lock:
                    self.working -= 1
                    if generation != self.generation or not self.active:
                        continue
                    # An empty file says that there is nothing to wait for.
                    path = self.folder/"thumbs"/f"{generation}-{key[0]}-{key[1]}.jpg"
                    hidden = path.with_suffix(".part")
                    hidden.write_bytes(picture)
                    os.replace(hidden, path)
                    self.files[key] = path
                    while len(self.files) > KEPT:
                        self.files.popitem(last=False)[1].unlink(missing_ok=True)
                    self.made += 1
                    self.changed = True
        finally:
            decoder.close()

    # -------------------------------------------------------- import

    def download(self, generation, kind, formats, earlier, mask):
        self.current(generation)
        if self.busy or self.scanning or kind not in ("review", "dated", "flat") or formats not in FORMATS:
            raise ValueError
        wanted, left = [], []
        if kind == "review":
            kept = set(chosen(mask, len(self.shots)))
            for n, shot in enumerate(self.shots):
                if not self.offered(shot, formats, earlier == "1"):
                    continue
                if n in kept:
                    wanted += [i for i in shot.chosen(formats) if i.path not in self.saved]
                else:
                    left += shot.items
        else:
            wanted = [self.items[n] for n in chosen(mask, len(self.items))]
        if not wanted:
            raise ValueError
        self.busy, self.fraction = True, 0
        self.fault = self.summary = self.result = ""
        self.stop_copy = threading.Event()
        self.note = f"Importing {len(wanted):,} item{'' if len(wanted) == 1 else 's'}…"
        self.copier = threading.Thread(target=self.copy, args=(wanted, left, kind != "flat", self.stop_copy))
        self.copier.start()

    def offered(self, shot, formats, earlier):
        """The review shows new shots only: nothing imported, and nothing left out before."""
        files = shot.chosen(formats)
        return bool(files) and not all(i.path in self.saved for i in files) and (
            earlier or not all(self.history.skipped(i) for i in shot.items))

    def copy(self, wanted, left, dated, event):
        total, start, last = sum(i.size for i in wanted), time.monotonic(), 0

        def step(n, item, done):
            nonlocal last
            now = time.monotonic()
            if now-last < .14:
                return
            last = now
            rate = done/max(.1, now-start)
            pace = f"   ·   {amount(int(rate))}/s, {duration((total-done)/rate)} left" if done and now-start > 2 else ""
            with self.lock:
                if not event.is_set():
                    self.fraction = min(1, done/total)
                    self.note = (f"Importing {n:,} of {len(wanted):,}   ·   {plain(item.path.name, 40)}   ·   "
                                 f"{amount(done)} of {amount(total)}{pace}")
                    self.changed = True
        try:
            copied, there, errors = media.transfer(wanted, self.pictures, dated, event, self.history, step)
            if not errors and not event.is_set():
                for item in left:
                    self.history.skip(item)
                for item in wanted:
                    self.history.skip(item, False)
        except OSError as problem:
            copied, there, errors = {}, 0, [problem.strerror or "The import could not start."]
        try:
            self.history.save()
        except OSError:
            errors.append("The list of imported photos could not be saved.")
        elapsed = max(.1, time.monotonic()-start)
        with self.lock:
            self.saved.update(copied)
            self.busy = False
            folders = {path.parent for path in copied.values()}
            if copied:
                where = next(iter(folders)).name if len(folders) == 1 else f"{len(folders)} date folders"
                count = len({path.with_suffix("") for path in copied})
                noun = "item" if any(path.suffix.lower() in media.MOVIES for path in copied) else "photo"
                self.result = f"{count:,} {noun}{' is' if count == 1 else 's are'} in Pictures, in {plain(where)}."
            rate = f"   ·   {amount(int(sum(i.size for i in wanted if i.path in copied)/elapsed))}/s" if len(copied) > there else ""
            self.note = ""
            self.summary = (f"{'Stopped. ' if event.is_set() or errors else ''}{len(copied)-there:,} downloaded, "
                            f"{there:,} already in Pictures   ·   {elapsed:.0f}s{rate}")
            self.fault = plain(errors[0], 200) if errors else ""
            self.write_list()
            self.wake.notify_all()

    # -------------------------------------------------------- choose a folder

    def browse(self, number=""):
        """Only disks that were plugged in. The home folder isn't offered to the desktop."""
        if number == "":
            self.place = None
        elif number == "up":
            self.place = None if any(self.place == path for path, _ in self.volumes()) else self.place and self.place.parent
        else:
            self.place = self.choices[self.index(number, self.choices)]
        if self.place is None:
            self.choices = [path for path, _ in self.volumes()]
        else:
            with os.scandir(self.place) as entries:
                self.choices = sorted((Path(e.path) for e in entries if not e.name.startswith(".") and
                                       e.is_dir(follow_symlinks=False)), key=lambda p: p.name.casefold())[:500]
        rows = ["at\t"+(plain(self.place.name) if self.place else "")]
        self.publish("folders", rows+["folder\t"+plain(path.name) for path in self.choices])

    def volumes(self):
        return [(sample(), "")] if testing() and sample() else [] if testing() else list(mounted())

    def choose(self):
        if self.busy or not self.place:
            raise ValueError
        self.manual = Source(self.place, self.place.name, media.camera_folders(self.place) or (self.place,), manual=True)
        self.sources = [s for s in self.sources if not s.manual and s.root != self.place]+[self.manual]
        self.read(self.manual)

    # -------------------------------------------------------- answers

    def publish(self, name, rows):
        hidden = self.folder/("next-"+name)
        hidden.write_text("\n".join(rows)+"\n", encoding="utf-8")
        os.replace(hidden, self.folder/name)

    def write_list(self):
        """One row for each shot, then one for each file with the number of its shot."""
        self.shots = media.shots(self.items)
        self.revision += 1
        rows, number = [f"list\t{self.generation}\t{self.revision}"], {}
        for n, shot in enumerate(self.shots):
            taken = shot.items[0].taken
            number.update((id(item), n) for item in shot.items)
            rows.append("\t".join(("shot", plain(shot.name), f"{taken:%-I:%M %p}", f"{taken:%Y%m%d}",
                                   f"{taken:%A, %B %-d, %Y}", str(taken.hour),
                                   str(int(all(self.history.skipped(i) for i in shot.items))))))
        for item in self.items:
            suffix = item.path.suffix.lower()
            sort = "raw" if suffix in media.RAW else "movie" if suffix in media.MOVIES else "jpeg" if suffix in (".jpg", ".jpeg") else "other"
            rows.append("\t".join(("file", str(number[id(item)]), plain(item.path.name), plain(item.kind), sort,
                                   f"{item.taken:%b %-d, %Y at %-I:%M %p}", str(item.size), str(int(item.path in self.saved)))))
        self.publish("list", rows)
        self.changed = True

    def status(self):
        with self.lock:
            self.changed = False
            phase = "copying" if self.busy else "scanning" if self.scanning else "ready"
            rows = [("state", self.generation, phase, self.revision, self.made, self.answered)]
            rows += [("source", plain(s.name, 60), "folder" if s.manual else "camera", int(s == self.source), s.speed)
                     for s in self.sources[:24]]
            rows += [("progress", round(self.fraction*1000)), ("note", self.note), ("summary", self.summary),
                     ("result", self.result), ("fault", self.fault)]
            return "\n".join("\t".join(map(str, row)) for row in rows)+"\n"

    def close(self):
        """Stop a copy cleanly, so no half file stays in Pictures."""
        with self.lock:
            self.active = False
            self.stop_scan.set()
            self.stop_copy.set()
            self.wake.notify_all()
            copier = self.copier
        if copier:
            copier.join(8)
        with self.lock:
            for name in self.files.values():
                name.unlink(missing_ok=True)
            self.reset()
