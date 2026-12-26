"""One clipboard for Native and the apps beside it.

Native can't see the desktop's clipboard from its sandbox. This service passes on what was copied, both ways:
text with its styles, pictures and files. One copy has several forms, and each app takes the one it can use. As on a Mac,
it stays after the app it came from has quit, except when that app marked it as a password. It needs a window server that lets a program watch the clipboard; without that, or without
wl-clipboard, Native keeps a clipboard of its own.

    /run/clipboard/text      from Native: “text LENGTH”, “styled LENGTH” or “files LENGTH”, a new line, and so many bytes. A styled
                             text begins with a line of its marks, see clipboard_styles.py; files are names, one in each line.
                             “pick LENGTH” with a number takes that entry of the history, “wipe 1” forgets it
    /run/clipboard/history   to Native: the number of the entry that the clipboard holds, “secret” or nothing; then a line for each
                             entry, the newest first: number, kind, forms, and the beginning of its text or its names
    /run/clipboard/status    to Native: “text”, “files”, “picture” or “clear”, a tab, a number, a tab, the marks of a text or the
                             path of a picture; then the text, or the names of the files"""
import os
from pathlib import Path
import re
import secrets
import select
import subprocess
import threading
import time
from urllib.parse import quote, unquote, urlsplit

import clipboard_styles
from safety import audit
import variants_service

PASTE = "/usr/bin/wl-paste"
MOST = 1024*1024            # bytes of a text
KEPT, KEPT_BYTES = 30, 96*1024*1024     # the history, only in this process
PICTURE = 64*1024*1024      # bytes of a picture
TEXT = "text/plain;charset=utf-8"
TEXTS = (TEXT, "UTF8_STRING", "text/plain", "TEXT", "STRING")
FILES, COPIED = "text/uri-list", "x-special/gnome-copied-files"
STYLED = ("text/html", "text/rtf", "application/rtf")
OTHER = "Pacific-Hybrid"
FOLDER = "Clipboard"
# Says for each new selection what kind it is: data, nil, clear or sensitive.
NOTICE = "cat >/dev/null; printf '%s\\n' \"$CLIPBOARD_STATE\""


def clean(data):
    """Text without the signs that could give a terminal orders."""
    text = data.decode("utf-8", "replace").replace("\r\n", "\n").replace("\r", "\n")
    return re.sub(r"[\x00-\x08\x0b-\x1f\x7f-\x9f]", "", text)


def find(name, data, other):
    """A file or folder as Finder calls it, through no link and nothing hidden. data is Native's folder, other the variants' controller."""
    if name.startswith(OTHER+"/"):
        if not other:
            raise ValueError("not shared")
        other.shared()
        place, inner = other.other, name[len(OTHER)+1:]
        if inner in ("", "."):
            raise ValueError("outside")
        try:
            fd = place.open(inner)
        except NotADirectoryError:
            fd = place.file(inner)[0]
        os.close(fd)
        return place.root/inner
    root = data.resolve()
    path = root/name
    if path.resolve(strict=True) != path or path == root or not path.is_relative_to(root) or any(part.startswith(".") for part in path.relative_to(root).parts):
        raise ValueError("outside")
    return path


def deliver(fd, data):
    """The app that pastes may be slow or stop reading."""
    try:
        os.set_blocking(fd, False)
        view, end = memoryview(data), time.monotonic()+20
        while view and select.select([], [fd], [], max(0, end-time.monotonic()))[1]:
            view = view[os.write(fd, view):]
    except OSError:
        pass
    finally:
        os.close(fd)


class Offer:
    """Holds the clipboard with all forms of one copy until another app copies something. wl-copy can only hold one form.
    Each form is sent when an app asks for it. Every object of the connection belongs to this one thread."""
    def __init__(self, forms):
        self.forms, self.done, self.error = forms, False, None
        self.ready = threading.Event()
        self.wake, self.waker = os.pipe()
        self.thread = threading.Thread(target=self.run, daemon=True)
        self.thread.start()
        if not self.ready.wait(5) or self.error:
            self.end()
            raise OSError("The clipboard can't be taken.") from self.error

    def end(self):
        self.done = True
        try:
            os.write(self.waker, b"x")
        except OSError:
            pass

    def run(self):
        display = None
        try:
            from pywayland.client import Display
            from pywayland.protocol.ext_data_control_v1 import ExtDataControlManagerV1
            from pywayland.protocol.wayland import WlSeat
            display = Display()
            display.connect()
            have, registry = {}, display.get_registry()

            def found(registry, number, name, version):
                for kind in (ExtDataControlManagerV1, WlSeat):
                    if name == kind.name and name not in have:
                        have[name] = registry.bind(number, kind, 1)
            registry.dispatcher["global"] = found
            display.roundtrip()
            manager = have[ExtDataControlManagerV1.name]
            source, device = manager.create_data_source(), manager.get_data_device(have[WlSeat.name])
            source.dispatcher["send"] = lambda _, kind, fd: threading.Thread(target=deliver, args=(fd, self.forms.get(kind, b"")), daemon=True).start()
            source.dispatcher["cancelled"] = lambda _: setattr(self, "done", True)
            # An offer has to be held until the event that names it: pywayland finds it only while something refers to it.
            offers = []
            device.dispatcher["data_offer"] = lambda _, offer: offers.append(offer)

            def named(_, offer):
                while offers:
                    offers.pop().destroy()
            device.dispatcher["selection"] = device.dispatcher["primary_selection"] = named
            for kind in self.forms:
                source.offer(kind)
            device.set_selection(source)
            display.roundtrip()
            self.ready.set()
            while not self.done:
                display.dispatch(block=False)
                display.flush()
                if not self.done and display.get_fd() in select.select([display.get_fd(), self.wake], [], [])[0]:
                    display.dispatch(block=True)
        except Exception as error:      # also the end of the window server
            self.error = error
        finally:
            self.done = True
            if display:
                display.disconnect()
            self.ready.set()
            os.close(self.wake)
            os.close(self.waker)


class Desktop:
    """The clipboard that all apps share."""
    offer = None

    def watch(self):
        return subprocess.Popen([PASTE, "--watch", "/bin/sh", "-c", NOTICE], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)

    def read(self, *words, most=65536):
        """What an app offers, or None. The app may be slow, dead, or send without end."""
        p = subprocess.Popen([PASTE, *words], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        data, end = bytearray(), time.monotonic()+5
        try:
            while len(data) <= most:
                left = end-time.monotonic()
                if left <= 0 or not select.select([p.stdout], [], [], left)[0]:
                    return None
                piece = os.read(p.stdout.fileno(), 65536)
                if not piece:
                    return bytes(data) if p.wait(1) == 0 else None
                data += piece
            return None
        except subprocess.TimeoutExpired:
            return None
        finally:
            p.kill()
            p.stdout.close()
            p.wait()

    def types(self):
        return (self.read("--list-types") or b"").decode("utf-8", "replace").split("\n")

    def get(self, kind, most):
        return self.read("--no-newline", "--type", kind, most=most)

    def put(self, forms):
        self.offer = Offer(forms)       # the window server ends the one before

    def finish(self):
        if self.offer and not self.offer.done:
            self.offer.end()
            self.offer.thread.join(2)


class Controller:
    def __init__(self, other=None, desktop=None, data=None):
        self.other = other          # the controller of variants_service: whether Hybrid's files are shared, and which
        self.desktop = desktop or Desktop()
        self.data = data or Path.home()/".local/share/pacific-native"
        self.lock = threading.Lock()
        self.held = None            # what the clipboard holds: {type: bytes}
        self.mark = "application/x-pacific-"+secrets.token_hex(8)       # tells our own copies from those of other apps
        self.secret = False
        self.history, self.entries = [], 0      # [number, kind, forms]
        self.count = 0
        self.place = self.watcher = None

    def open(self, place):
        self.place = place
        os.mkfifo(place/"text", mode=0o600)
        # Open for both, so that no end is missing when Native begins to write.
        self.pipe = os.open(place/"text", os.O_RDWR | os.O_CLOEXEC)
        try:
            self.watcher = self.desktop.watch()
        except OSError:
            self.watcher = None
        if self.watcher:
            threading.Thread(target=self.listen, daemon=True).start()
        threading.Thread(target=self.receive, daemon=True).start()

    def close(self):
        """Also called after a request that makes no sense, so nothing ends here. The watcher ends with its window server or in finish."""

    def finish(self):
        if self.watcher:
            self.watcher.kill()
        self.desktop.finish()

    def handle(self, packet, stopped):
        return None

    # ---- from the other apps
    def listen(self):
        for line in self.watcher.stdout:
            try:
                with self.lock:
                    self.changed(line.decode().strip())
            except (OSError, ValueError, subprocess.SubprocessError, variants_service.Problem):
                audit("service_failed")

    def changed(self, state):
        if state in ("nil", "clear"):
            if self.secret or state == "clear":
                self.held, self.secret = None, False
                self.remember()
                self.tell("clear")
            elif self.held:
                self.put()              # the app has quit
            return
        types = self.desktop.types()
        if self.mark in types:
            return
        self.secret = state == "sensitive" or "x-kde-passwordManagerHint" in types
        files = {} if self.secret else self.forms(types, (FILES, COPIED))
        if FILES in files and (names := self.names(files[FILES])):
            self.held = {**files, **self.forms(types, (TEXT,))}
            self.remember()
            self.tell("files", body="\n".join(names))
            return
        # Office apps also offer a picture of the text, and drawing it takes them a while.
        if text := next((t for t in TEXTS if t in types), None):
            if data := self.desktop.get(text, MOST):
                self.held = {**files, TEXT: data, **({} if self.secret else self.forms(types, STYLED))}
                self.remember()
                self.tell_text()
        elif "image/png" in types:
            data = self.desktop.get("image/png", PICTURE)
            if data and data.startswith(b"\x89PNG\r\n\x1a\n"):
                self.held = {**files, "image/png": data}
                self.remember()
                self.tell("picture", self.picture(data))

    def tell_text(self):
        body, styled = clean(self.held[TEXT]), self.held.get("text/html")
        self.tell("text", clipboard_styles.runs(body, styled) if styled else "", body)

    def remember(self):
        """What the clipboard holds now goes to the top of the history. A password never gets there."""
        now = "secret" if self.secret else ""
        if self.held and not self.secret:
            kind = "files" if FILES in self.held else "picture" if "image/png" in self.held else "text"
            words = lambda forms: forms.get(FILES) or forms.get(TEXT) or forms.get("image/png")
            old = next((e for e in self.history if e[1] == kind and words(e[2]) == words(self.held)), None)
            if old:
                self.history.remove(old)
            else:
                self.entries += 1
            self.history.insert(0, [old[0] if old else self.entries, kind, self.held])
            while len(self.history) > KEPT or len(self.history) > 1 and sum(len(d) for e in self.history for d in e[2].values()) > KEPT_BYTES:
                self.history.pop()
            now = str(self.history[0][0])
        self.publish("history", now+"\n"+"".join("\t".join((str(n), kind, *self.describe(kind, forms)))+"\n" for n, kind, forms in self.history))

    def describe(self, kind, forms):
        """The names of the forms, and what a list shows of the content: lines with \x1f between them."""
        names = [name for name, there in (("Files", FILES in forms), ("Picture", "image/png" in forms), ("Text", TEXT in forms),
                                          ("Styled text", "text/html" in forms), ("RTF", "text/rtf" in forms or "application/rtf" in forms)) if there]
        if kind == "picture":
            data = forms["image/png"]
            text = f"{int.from_bytes(data[16:20])} × {int.from_bytes(data[20:24])} pixels"
        elif kind == "files":
            text = "\n".join(unquote(line.rstrip("/").rpartition("/")[2]) for line in forms[FILES].decode("utf-8", "replace").split() if line.startswith("file:"))
        else:
            text = clean(forms[TEXT][:4000])
        return ", ".join(names), "\x1f".join(line.replace("\t", "    ")[:200] for line in clean(text.encode()).split("\n")[:40]).encode()[:1200].decode("utf-8", "ignore")

    def pick(self, number):
        """An entry of the history is on the clipboard again, with all its forms."""
        _, kind, forms = next(e for e in self.history if e[0] == number)
        self.held, self.secret = forms, False
        self.put()
        self.remember()
        if kind == "files" and (names := self.names(forms[FILES])):
            self.tell("files", body="\n".join(names))
        elif TEXT in forms:
            self.tell_text()
        elif "image/png" in forms:
            self.tell("picture", self.picture(forms["image/png"]))

    def forms(self, types, wanted):
        return {kind: data for kind in wanted if kind in types and (data := self.desktop.get(kind, MOST))}

    def put(self):
        self.desktop.put({**self.held, **({"UTF8_STRING": self.held[TEXT], "text/plain": self.held[TEXT]} if TEXT in self.held else {}), self.mark: b""})

    def names(self, listed):
        """Files that were copied in another app, as Finder calls them. None if Finder can't reach one of them."""
        names = []
        for line in listed.decode("utf-8", "replace").splitlines():
            if not line or line.startswith("#"):
                continue
            url = urlsplit(line)
            path = Path(unquote(url.path))
            try:
                if url.scheme != "file" or url.netloc not in ("", "localhost") or "\n" in str(path):
                    return None
                own = path.is_relative_to(self.data)
                if not own and not self.other:
                    return None
                name = str(path.relative_to(self.data)) if own else OTHER+"/"+str(path.relative_to(self.other.other.root))
                find(name, self.data, self.other)
            except (OSError, ValueError, variants_service.Problem):
                return None
            names.append(name)
        return names

    def picture(self, data):
        """Pictures are files in Native. Only the last one is kept."""
        folder = self.data/FOLDER
        folder.mkdir(mode=0o700, exist_ok=True)
        if folder.is_symlink():
            raise PermissionError
        for old in folder.glob("Pasted *.png"):
            old.unlink()
        name = time.strftime("Pasted %Y-%m-%d %H.%M.%S.png")
        fd = os.open(folder/name, os.O_CREAT | os.O_EXCL | os.O_WRONLY | os.O_NOFOLLOW | os.O_CLOEXEC, 0o600)
        with os.fdopen(fd, "wb") as out:
            out.write(data)
        return FOLDER+"/"+name

    def tell(self, kind, detail="", body=""):
        self.count += 1
        self.publish("status", f"{kind}\t{self.count}\t{detail}\n{body}")

    def publish(self, name, text):
        (self.place/"new").write_text(text, encoding="utf-8", newline="")
        os.replace(self.place/"new", self.place/name)

    # ---- from Native
    def receive(self):
        while True:
            try:
                kind, length = self.header()
                data = self.exactly(length)
            except ValueError:
                audit("request_rejected")
                self.drain()            # to the beginning of the next one
                continue
            try:
                with self.lock:
                    self.copied(kind, data)
            except (OSError, ValueError, StopIteration, subprocess.SubprocessError, variants_service.Problem):
                audit("service_failed")

    def exactly(self, length):
        data, end = bytearray(), time.monotonic()+3
        while len(data) < length:
            if not select.select([self.pipe], [], [], max(0, end-time.monotonic()))[0]:
                raise ValueError("incomplete")
            data += os.read(self.pipe, length-len(data))
        return bytes(data)

    def header(self):
        line = os.read(self.pipe, 1)
        while not line.endswith(b"\n"):
            line += self.exactly(1)
            if len(line) > 24:
                raise ValueError("no header")
        m = re.fullmatch(rb"(text|styled|files|pick|wipe) (\d{1,7})\n", line)
        if not m or not 0 < int(m[2]) <= MOST:
            raise ValueError("no header")
        return m[1].decode(), int(m[2])

    def drain(self):
        while select.select([self.pipe], [], [], .2)[0]:
            os.read(self.pipe, 65536)

    def copied(self, kind, data):
        if kind == "wipe":
            self.history = self.history[:1] if self.held and not self.secret else []
            self.remember()
            return
        if not self.watcher or self.watcher.poll() is not None:
            return
        if kind == "pick":
            self.pick(int(data))
            return
        if kind == "files":
            forms = self.files(data.decode().split("\n"))
        elif kind == "styled":
            runs, _, text = data.decode().partition("\n")
            forms = {TEXT: text.encode(), "text/html": clipboard_styles.html(text, runs)}
        else:
            forms = {TEXT: data}
        self.held, self.secret = forms, False
        self.put()
        self.remember()

    def files(self, names):
        """A folder gets the files, and a text field their names. A single picture can also be pasted into a text or a chat."""
        paths = [find(name, self.data, self.other) for name in names]
        links = [f"file://{quote(str(path))}" for path in paths]
        forms = {FILES: "".join(link+"\r\n" for link in links).encode(), COPIED: "\n".join(["copy", *links]).encode()}
        if len(paths) == 1 and paths[0].suffix.lower() == ".png" and paths[0].stat().st_size <= PICTURE:
            picture = {"image/png": paths[0].read_bytes()}
            # A screenshot for the clipboard is a file only because Native keeps it as one. No name: a chat would take that instead.
            return picture if names[0].startswith(FOLDER+"/") else {**picture, **forms}
        return {**forms, TEXT: "\n".join(path.name for path in paths).encode()}
