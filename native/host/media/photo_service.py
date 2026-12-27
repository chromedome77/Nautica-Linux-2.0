"""Preview's host side: which photo is open, what is kept of it, and every file that is written.

The pixels are made by photo_engine.py, sealed off with one photo and one folder for its answers. The desktop asks with row
numbers of the last list, never with a path. Photos come from the account's Pictures folder. The original of a photo that
Save replaces is kept first, in the same place as Pacific Shell does, so both know each other's edits.
"""
from datetime import datetime
import hashlib
import json
import math
import os
from pathlib import Path
import shutil
import stat
import subprocess
import tempfile
import threading
from urllib.parse import unquote
from host.media import camera_files as media
from host.media.camera_service import Decoder, pictures_folder, plain, preview, stop
from host.core.registry import REGISTRY, executable

SLIDERS = ("exposure", "contrast", "highlights", "shadows", "whites", "blacks", "temperature", "tint", "vibrance", "saturation",
           "clarity", "sharpness", "noise", "vignette")
LOOKS = ("none", "vivid", "warm", "cool", "fade", "mono", "noir", "sepia")
INPLACE = {".jpg": "JPEG", ".jpeg": "JPEG", ".png": "PNG", ".tif": "TIFF", ".tiff": "TIFF", ".bmp": "BMP"}
EXPORT = {"jpeg": ".jpg", "png": ".png", "tiff": ".tif"}
PHOTOS = media.RAW | set(INPLACE) | {".webp", ".avif", ".gif"}
MAGIC = {"JPEG": (b"\xff\xd8\xff",), "PNG": (b"\x89PNG\r\n\x1a\n",), "TIFF": (b"II*\0", b"MM\0*"), "BMP": (b"BM",)}
MOST = 2000         # photos in one list
LONGEST = 2048      # the picture that follows a slider


# ------------------------------------------------------------ recipes

def fresh():
    return {**{name: 0.0 for name in SLIDERS}, "look": "none", "curve": [[0, 0], [1, 1]],
            "quarters": 0, "flip": False, "angle": 0.0, "crop": [0.0, 0.0, 1.0, 1.0]}


def clean(recipe):
    """A recipe with nothing in it that the calculation can't take."""
    found = fresh()
    try:
        def number(value, low, high):
            value = float(value)
            return max(low, min(high, value)) if math.isfinite(value) else 0.0
        for name in SLIDERS:
            found[name] = number(recipe.get(name, 0), -1, 1)
        found["look"] = recipe.get("look") if recipe.get("look") in LOOKS else "none"
        points = sorted([number(x, 0, 1), number(y, 0, 1)] for x, y in recipe.get("curve", found["curve"]))
        if 2 <= len(points) <= 16 and all(b[0]-a[0] > .005 for a, b in zip(points, points[1:])):
            found["curve"] = [[0, 0], [1, 1]] if points == [[0, 0], [1, 1]] else points
        found["quarters"], found["flip"] = int(recipe.get("quarters", 0)) % 4, bool(recipe.get("flip"))
        found["angle"] = number(recipe.get("angle", 0), -45, 45)
        x0, y0, x1, y1 = (number(v, 0, 1) for v in recipe.get("crop", (0, 0, 1, 1)))
        if x1-x0 > .01 and y1-y0 > .01:
            found["crop"] = [x0, y0, x1, y1]
    except (TypeError, ValueError, AttributeError):
        return fresh()
    return found


def pack(recipe):
    """One line for the desktop: thousandths, and millionths for the crop."""
    return ";".join((",".join(str(round(recipe[n]*1000)) for n in SLIDERS), recipe["look"],
                     ",".join(f"{round(x*1000)}:{round(y*1000)}" for x, y in recipe["curve"]),
                     str(recipe["quarters"]), str(int(recipe["flip"])), str(round(recipe["angle"]*1000)),
                     ",".join(str(round(v*1000000)) for v in recipe["crop"])))


def unpack(text):
    sliders, look, curve, quarters, flip, angle, crop = text.split(";")
    numbers = [int(v)/1000 for v in sliders.split(",")]
    if len(numbers) != len(SLIDERS):
        raise ValueError
    return clean({**dict(zip(SLIDERS, numbers)), "look": look, "curve": [[int(v)/1000 for v in p.split(":")] for p in curve.split(",")],
                  "quarters": int(quarters), "flip": flip == "1", "angle": int(angle)/1000, "crop": [int(v)/1000000 for v in crop.split(",")]})


# ------------------------------------------------------------ originals and recipes

def finish(path):
    """Make sure that the pixels are on the disk before anything is replaced."""
    with open(path, "rb") as stream:
        os.fsync(stream.fileno())


def draft(folder, end):
    handle, name = tempfile.mkstemp(prefix=".edit-", suffix=end, dir=folder)
    os.close(handle)
    return Path(name)


class Keep:
    """What was done to a photo, and the original of one that Save replaced. In the account's own data folder."""
    def __init__(self, path):
        self.path = Path(path).resolve()
        base = Path(os.environ.get("XDG_DATA_HOME") or Path.home()/".local/share")
        self.folder = base/"pacific-shell"/"photo-edits"/hashlib.sha256(os.fsencode(self.path)).hexdigest()[:24]
        self.note, self.original = self.folder/"recipe.json", self.folder/("original"+self.path.suffix.lower())
        self.loose = self.folder/"unsaved.json"

    def stamp(self):
        info = self.path.stat()
        return [info.st_size, info.st_mtime_ns]

    def read(self):
        """The recipe of this very file, or None. After a change by another program it is a new photo."""
        try:
            found = json.loads(self.note.read_text())
            if found["stamp"] != self.stamp() or found["replaced"] and not self.original.is_file():
                return None
            return clean(found["recipe"])
        except (OSError, ValueError, KeyError, TypeError):
            return None

    def unsaved(self):
        """Changes that were not saved when the window was closed, or None."""
        try:
            found = json.loads(self.loose.read_text())
            return clean(found["recipe"]) if found["stamp"] == self.stamp() else None
        except (OSError, ValueError, KeyError, TypeError):
            return None

    def set_aside(self, recipe):
        """Keep changes that are not saved yet for the next time. None: there are none."""
        if recipe is None:
            return self.loose.unlink(missing_ok=True)
        self.put(self.loose, {"path": str(self.path), "stamp": self.stamp(), "recipe": recipe})

    def put(self, note, about):
        self.folder.mkdir(parents=True, exist_ok=True, mode=0o700)
        new = note.with_suffix(".new")
        new.write_text(json.dumps(about))
        os.replace(new, note)

    @property
    def edited(self):
        """Whether the file on the disk is an edited one whose original is kept."""
        return self.read() is not None and self.original.is_file()

    def write(self, recipe, replaced):
        self.put(self.note, {"path": str(self.path), "stamp": self.stamp(), "replaced": replaced, "recipe": recipe})

    def guard(self):
        """Keep a copy of the file as it is now, unless its original is kept already."""
        if self.edited:
            return
        self.folder.mkdir(parents=True, exist_ok=True, mode=0o700)
        if self.original.exists():      # the original of an earlier photo with this name
            n = 1
            while (old := self.folder/f"earlier-{n}{self.path.suffix.lower()}").exists():
                n += 1
            self.original.rename(old)
        new = self.folder/"original.new"
        shutil.copy2(self.path, new)
        finish(new)
        os.replace(new, self.original)

    def revert(self):
        """Put the original back."""
        if not self.edited:
            raise ValueError("The original of this photo isn't here any more.")
        new = draft(self.path.parent, self.path.suffix)
        try:
            shutil.copy2(self.original, new)
            finish(new)
            os.replace(new, self.path)
        finally:
            new.unlink(missing_ok=True)
        for left in (self.note, self.original, self.loose):
            left.unlink(missing_ok=True)


def beside(path, end):
    """A free name next to a photo: “DSC1 edited.jpg”, then “DSC1 edited 2.jpg”."""
    n = 1
    while True:
        found = path.with_name(f"{path.stem} edited{'' if n == 1 else f' {n}'}{end}")
        if not found.exists() and not found.is_symlink():
            return found
        n += 1


def bring(result, target, kind):
    """The engine's file, only when it is a plain one of the promised kind, into a draft on the photo's own disk."""
    with open(os.open(result, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC), "rb") as stream:
        if not stat.S_ISREG(os.fstat(stream.fileno()).st_mode) or not stream.read(8).startswith(MAGIC[kind]):
            raise ValueError("The new picture wasn't written completely.")
        stream.seek(0)
        with open(target, "wb") as out:
            shutil.copyfileobj(stream, out, 1024*1024)
            out.flush()
            os.fsync(out.fileno())


def export(result, path, kind):
    """A new file beside the photo. Never replaces one."""
    end = EXPORT[kind]
    new = draft(path.parent, end)
    try:
        bring(result, new, kind.upper())
        mask = os.umask(0)
        os.umask(mask)
        os.chmod(new, 0o666 & ~mask)
        while True:
            target = beside(path, end)
            try:
                os.link(new, target)            # fails when somebody else took the name just now
            except FileExistsError:
                continue
            except OSError:                     # a card or stick without hard links
                with open(target, "xb"):
                    pass
                os.replace(new, target)
            return target
    finally:
        new.unlink(missing_ok=True)


def replace(result, path, recipe):
    """Replace a photo by its edited self. The original is kept first."""
    keep = Keep(path)
    new = draft(keep.path.parent, keep.path.suffix)
    try:
        bring(result, new, INPLACE[keep.path.suffix.lower()])
        keep.guard()
        shutil.copystat(keep.path, new)
        os.utime(new)
        os.replace(new, keep.path)
        keep.write(recipe, True)
    finally:
        new.unlink(missing_ok=True)
    return keep.path


# ------------------------------------------------------------ the sealed engine

def card(here):
    """What the sealed engine needs for the graphics card: arguments for the namespace, or none. PACIFIC_PHOTO_CPU=1 leaves it out."""
    nodes = [Path("/dev")/n for n in ("nvidiactl", "nvidia0", "nvidia-uvm")]
    system = [Path("/sys")/n for n in ("devices/system/cpu", "devices/system/node", "module/nvidia", "module/nvidia_uvm")]
    root = here.parents[1]
    library = next((p for p in (root/"libpacific-photo.so", root.parent/"Packages/native-build/libpacific-photo.so") if p.is_file()), None)
    if os.getenv("PACIFIC_PHOTO_CPU") == "1" or not library or not all(p.is_char_device() for p in nodes) or not all(p.is_dir() for p in system):
        return []
    from host.media.photo_gpu import landlock
    if not landlock():
        return []
    args = ["--ro-bind", str(here/"photo_gpu.py"), "/engine/photo_gpu.py", "--ro-bind", str(library), "/engine/libpacific-photo.so"]
    for place in system:
        args += ["--ro-bind", str(place), str(place)]
    for node in nodes:
        args += ["--dev-bind", str(node), str(node)]
    return args


class Engine:
    def __init__(self, photo, out):
        here = Path(__file__).resolve().parent
        fast = card(here)
        self.inside = "/photo/picture"+photo.suffix.lower()
        self.process = subprocess.Popen(
            [executable(REGISTRY["bwrap"]), "--unshare-user", "--unshare-net", "--unshare-pid", "--unshare-ipc", "--unshare-uts",
             "--disable-userns", "--die-with-parent", "--new-session", "--clearenv", "--setenv", "PATH", "/usr/bin", "--cap-drop", "ALL",
             "--ro-bind", "/usr", "/usr", "--symlink", "usr/lib", "/lib", "--symlink", "usr/lib", "/lib64",
             "--ro-bind", str(here/"photo_engine.py"), "/engine/photo_engine.py", "--ro-bind", str(here/"camera_files.py"), "/engine/camera_files.py",
             "--ro-bind", str(photo), self.inside, "--bind", str(out), "/out", "--proc", "/proc", "--dev", "/dev", "--tmpfs", "/tmp", *fast,
             "--", "/usr/bin/python3", "-I", "-B", "/engine/photo_gpu.py" if fast else "/engine/photo_engine.py"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, env={"PATH": "/usr/bin"})

    def ask(self, seconds=120, **wish):
        """One question, one answer. An engine that hangs is ended."""
        clock = threading.Timer(seconds, self.process.kill)
        clock.start()
        try:
            self.process.stdin.write(json.dumps(wish).encode()+b"\n")
            self.process.stdin.flush()
            line = self.process.stdout.readline(1 << 20)
            answer = json.loads(line) if line.endswith(b"\n") else None
        except (OSError, ValueError):
            answer = None
        finally:
            clock.cancel()
        if not isinstance(answer, dict):
            raise OSError("The photo could not be read.")
        if "problem" in answer:
            raise ValueError(plain(str(answer["problem"]), 200) if answer.get("plain") else "Its contents could not be read.")
        return answer

    def close(self):
        stop(self.process)
        for pipe in (self.process.stdin, self.process.stdout):
            try:
                pipe.close()
            except OSError:
                pass


def reason(problem):
    if isinstance(problem, OSError):
        return {28: "The disk is full.", 13: "This folder can’t be written.", 30: "This disk is read-only.", 2: "The photo isn’t there any more."}.get(
            problem.errno, "The file could not be written.")
    return str(problem) if isinstance(problem, ValueError) and str(problem) else "Something went wrong while it was written."


# ------------------------------------------------------------ the service

class Controller:
    """Requests are answered at once by a number in the status. Pictures and saves follow from a thread of their own."""
    def __init__(self):
        self.lock = threading.RLock()
        self.wake = threading.Condition(self.lock)
        self.folder = None
        self.answered = self.generation = self.listing = 0
        self.reset()

    def reset(self):
        self.phase, self.photo, self.about = "empty", None, None
        self.saved, self.loose = fresh(), None
        self.frame, self.bars, self.offer = None, (), None
        self.note = self.trouble = ""
        self.wish, self.jobs, self.busy = None, [], False
        self.edited = False

    def open(self, folder):
        self.folder = folder
        (folder/"frames").mkdir(mode=0o700)
        (folder/"thumbs").mkdir(mode=0o700)
        self.home = Path.home()
        self.place, self.choices, self.photos = None, [], []
        self.queue, self.looking = [], False
        self.thread = None

    def handle(self, packet, stopped):
        if packet == b"timeout":
            return None
        try:
            command, *values = packet.decode("ascii").split("\t")
            action = {"open": self.pick, "file": self.drop, "close": self.leave, "browse": self.browse, "thumbs": self.look, "show": self.show,
                      "auto": self.auto, "balance": self.balance, "save": self.save, "aside": self.aside, "revert": self.revert}[command]
            with self.lock:
                action(*values)
        except (KeyError, TypeError, ValueError, IndexError, UnicodeError):
            pass
        except OSError:
            self.trouble = "The photo can’t be opened\tIt isn’t there any more, or can’t be read."
        with self.lock:
            self.answered += 1
            self.publish()
        return None         # published already, so nothing waits before the next request

    def publish(self):
        rows = [("state", self.answered, self.phase, self.generation, self.listing, int(self.busy))]
        if self.about:
            w, h = self.about["size"]
            rows += [("photo", plain(self.photo.name), int(w), int(h), int(self.about["raw"]), int(self.about["inplace"]), int(self.edited)),
                     ("saved", pack(self.saved)), ("loose", pack(self.loose) if self.loose else "")]
        elif self.photo:
            rows.append(("photo", plain(self.photo.name), 3, 2, 0, 0, 0))
        if self.frame:
            rows.append(("frame", *self.frame))
        rows += [("bars", ",".join(map(str, bar))) for bar in self.bars]
        if self.offer:
            rows.append(("offer", *self.offer))
        rows += [("note", self.note), ("trouble", self.trouble)]
        self.write("status", rows)

    def write(self, name, rows):
        new = self.folder/("next-"+name)
        new.write_text("\n".join("\t".join(map(str, row)) for row in rows)+"\n", encoding="utf-8")
        os.replace(new, self.folder/name)

    # -------------------------------------------------------- choosing

    def browse(self, step=""):
        """The folders and photos of Pictures, or of a folder in it. Links lead nowhere."""
        top = pictures_folder(self.home)
        if self.place is None or not self.place.is_dir():
            self.place = top
        if step == "up":
            if self.place != top:
                self.place = self.place.parent
        elif step:
            self.place = self.choices[self.number(step, self.choices)]
        folders, photos = [], []
        try:
            for entry in os.scandir(self.place):
                if entry.name.startswith("."):
                    continue
                if entry.is_dir(follow_symlinks=False):
                    folders.append(entry.name)
                elif entry.is_file(follow_symlinks=False) and os.path.splitext(entry.name)[1].lower() in PHOTOS:
                    photos.append(entry.name)
        except OSError:
            pass
        # Days are the names of most folders, so the newest comes first.
        self.choices = [self.place/name for name in sorted(folders, key=str.casefold, reverse=all(n[:1].isdigit() for n in folders))]
        self.photos = [self.place/name for name in sorted(photos, key=str.casefold)[:MOST]]
        self.listing += 1
        self.queue = []
        for old in (self.folder/"thumbs").iterdir():
            old.unlink(missing_ok=True)
        self.write("folders", [("at", "" if self.place == top else plain(self.place.name))]
                   + [("folder", plain(p.name)) for p in self.choices] + [("photo", plain(p.name)) for p in self.photos])

    def number(self, text, rows):
        n = int(text)
        if not 0 <= n < len(rows):
            raise ValueError
        return n

    def look(self, listing, numbers):
        if int(listing) != self.listing:
            raise ValueError
        self.queue = [self.number(n, self.photos) for n in numbers.split(",")[:200]]
        if self.queue and not self.looking:
            self.looking = True
            threading.Thread(target=self.make_thumbs, daemon=True).start()

    def make_thumbs(self):
        decoder = Decoder()
        try:
            while True:
                with self.lock:
                    if not self.queue:
                        self.looking = False
                        return
                    n, listing = self.queue.pop(0), self.listing
                    path = self.photos[n]
                target = self.folder/"thumbs"/f"{listing}-{n}-420.jpg"
                if target.exists():
                    continue
                try:
                    info = path.lstat()
                    item = media.Item(path, info.st_size, info.st_mtime_ns, datetime.fromtimestamp(info.st_mtime))
                    picture = preview(decoder, item, path, 420)
                except (OSError, ValueError):
                    picture = b""
                with self.lock:
                    if listing != self.listing:
                        continue
                    new = target.with_suffix(".part")
                    new.write_bytes(picture)
                    os.replace(new, target)
                    self.publish()
        finally:
            decoder.close()

    # -------------------------------------------------------- one photo

    def pick(self, listing, number):
        if int(listing) != self.listing or self.busy:
            raise ValueError
        path = self.photos[self.number(number, self.photos)]
        if not stat.S_ISREG(path.lstat().st_mode):
            raise ValueError
        self.begin(path)

    def drop(self, name):
        """A picture dragged from Finder. Only what lies in Native's own folders, by its real path."""
        root = (self.home/".local/share/pacific-native").resolve()
        path = (root/unquote(name, errors="strict")).resolve(strict=True)
        if self.busy or not path.is_relative_to(root) or path.suffix.lower() not in PHOTOS or not stat.S_ISREG(path.lstat().st_mode):
            raise ValueError
        self.begin(path)

    def begin(self, path):
        self.reset()
        self.generation += 1
        self.photo, self.phase = path, "opening"
        self.wake.notify_all()
        self.thread = threading.Thread(target=self.work, args=(self.generation, path, self.jobs, self.thread), daemon=True)
        self.thread.start()

    def leave(self):
        """The window closes. A save that is under way comes to its end by itself."""
        self.generation += 1
        self.phase, self.queue = "empty", []
        self.wish = None
        self.photo = self.about = self.frame = self.offer = None
        self.busy, self.note, self.trouble = False, "", ""
        self.bars = ()
        self.wake.notify_all()

    def ready(self):
        if self.phase != "ready":
            raise ValueError

    def show(self, serial, sharp, recipe):
        self.ready()
        self.wish = int(serial), sharp == "1", unpack(recipe)
        self.wake.notify_all()

    def job(self, *what):
        self.ready()
        self.jobs.append(what)
        self.wake.notify_all()

    def auto(self, serial, recipe): self.job("auto", int(serial), unpack(recipe))

    def balance(self, serial, x, y, recipe): self.job("balance", int(serial), unpack(recipe), min(1., max(0., int(x)/1e6)), min(1., max(0., int(y)/1e6)))

    def save(self, kind, recipe):
        self.ready()
        if self.busy or kind not in ("place", *EXPORT) or kind == "place" and not self.about["inplace"]:
            raise ValueError
        self.busy, self.note, self.trouble = True, "Saving…", ""
        self.job("save", kind, unpack(recipe))

    def revert(self):
        self.ready()
        if not self.busy and self.edited:
            self.busy = True
            self.job("revert")

    def aside(self, recipe):
        """Changes that are not saved, so that the window can always be closed."""
        self.ready()
        if not self.busy:
            try:
                Keep(self.photo).set_aside(None if recipe == "-" else unpack(recipe))
            except OSError:
                pass

    # -------------------------------------------------------- the thread of a photo

    def work(self, generation, path, jobs, before):
        if before:
            before.join()           # a save of the last photo comes first, it may be the same one
        frames = self.folder/"frames"/str(generation)
        frames.mkdir(mode=0o700)
        engine = None
        try:
            keep = Keep(path)
            saved = keep.read()
            source = keep.original if saved and keep.original.is_file() else path
            engine = Engine(source, frames)
            about = engine.ask(do="open", path=engine.inside, longest=LONGEST)
            about["inplace"] = bool(about["inplace"] and path.suffix.lower() in INPLACE and os.access(path, os.W_OK) and os.access(path.parent, os.W_OK))
            with self.lock:
                if generation != self.generation:
                    return
                self.about, self.saved, self.loose, self.edited = about, saved or fresh(), keep.unsaved(), keep.edited
                self.phase = "ready"
                self.publish()
            whole, seen, recent = not about["raw"], False, []
            while True:
                with self.lock:
                    while generation == self.generation and not self.wish and not jobs and (whole or not seen):
                        self.wake.wait()
                    if generation != self.generation and not jobs:
                        return
                    wish, self.wish = (self.wish, None) if generation == self.generation else (None, None)
                    job = jobs.pop(0) if not wish and jobs else None
                if wish:
                    self.picture(engine, generation, frames, recent, *wish)
                    seen = True
                elif job:
                    self.perform(engine, generation, path, frames, job)
                else:
                    # Every pixel of a RAW, after the first picture and once nobody is waiting for something.
                    whole = True
                    size = engine.ask(do="whole")["size"]
                    with self.lock:
                        if generation == self.generation:
                            self.about["size"] = size
                            self.publish()
        except (OSError, ValueError) as problem:
            with self.lock:
                if generation == self.generation:
                    failed = self.phase == "opening"
                    self.phase, self.busy = "failed", False
                    self.trouble = ("This photo can’t be edited\t" if failed else "Preview had to stop\t")+(str(problem) or "Its contents could not be read.")
                    self.publish()
        finally:
            if engine:
                engine.close()
            shutil.rmtree(frames, ignore_errors=True)

    @staticmethod
    def replaces(path):
        return path.suffix.lower() in INPLACE

    def picture(self, engine, generation, frames, recent, serial, sharp, recipe):
        answer = engine.ask(do="show", recipe=recipe, sharp=sharp)
        name = str(answer["frame"])
        if not name.rstrip("s").isdigit():
            raise ValueError
        with self.lock:
            if generation != self.generation:
                return
            old = self.frame
            self.frame = f"{generation}/{name}", serial, int(sharp)
            if not sharp:
                self.bars = [[max(0, min(1000, int(v))) for v in bar[:128]] for bar in answer["bars"][:3]]
            self.publish()
            # The desktop may be reading the last one, so it stays for one more turn. The engine uses the room of the oldest of three again.
            if not sharp:
                recent.append(name)
                del recent[:-3]
            keep = {name, old[0].split("/")[1] if old else name, *recent}
            for file in frames.iterdir():
                if file.name not in keep and file.name != "result":
                    file.unlink(missing_ok=True)

    def perform(self, engine, generation, path, frames, job):
        kind, *values = job
        if kind in ("auto", "balance"):
            serial, recipe, *place = values
            found = engine.ask(do=kind, recipe=recipe, **dict(zip("xy", place)))["recipe"]
            with self.lock:
                if generation == self.generation:
                    self.offer = serial, pack(clean(found)) if found else ""
                    self.publish()
            return
        made, problem, recipe = None, None, None
        try:
            if kind == "revert":
                Keep(path).revert()
            else:
                form, recipe = values
                result = frames/"result"
                engine.ask(300, do="write", recipe=recipe, kind=INPLACE[path.suffix.lower()] if form == "place" else form)
                made = replace(result, path, recipe) if form == "place" else export(result, path, form)
                result.unlink(missing_ok=True)
                if path.suffix.lower() in media.RAW:
                    Keep(path).write(recipe, False)
                if form == "place" or not self.replaces(path):
                    Keep(path).set_aside(None)
        except (OSError, ValueError, KeyError) as wrong:
            problem = wrong
        with self.lock:
            if generation != self.generation:
                return
            self.busy = False
            if kind == "revert":
                if problem:
                    self.trouble = "The original wasn’t restored\t"+reason(problem)
                    self.publish()
                else:
                    self.begin(path)        # begin again with the file as it is now
                    self.publish()
                return
            if problem:
                self.note = "It wasn’t saved"
                self.trouble = f"The photo wasn’t saved\t{reason(problem)} “{plain(path.name, 60)}” is unchanged."
            else:
                self.note, self.trouble = f"Saved “{plain(made.name, 80)}”", ""
                if form == "place" or not self.about["inplace"]:
                    self.saved, self.loose = recipe, None
                self.edited = Keep(path).edited
            self.publish()

    def close(self):
        """The session ends. A save comes to its end first."""
        with self.lock:
            thread = self.thread
            self.leave()
        if thread:
            thread.join(8)
