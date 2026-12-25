"""One clipboard for Native and the apps beside it.

Native can't see the desktop's clipboard from its sandbox. This service passes on what was copied, both ways:
text and pictures, and files from Native. As on a Mac, it stays after the app it came from has quit, except when that app
marked it as a password. It needs a window server that lets a program watch the clipboard; without that, or without
wl-clipboard, Native keeps a clipboard of its own.

    /run/clipboard/text      from Native: “text LENGTH” or “files LENGTH”, a new line, and so many bytes
    /run/clipboard/status    to Native: “text”, “picture” or “clear”, a tab, a number, for a picture its path; then the text"""
import os
from pathlib import Path
import re
import select
import subprocess
import threading
import time
from urllib.parse import quote

from safety import audit

COPY, PASTE = "/usr/bin/wl-copy", "/usr/bin/wl-paste"
MOST = 1024*1024            # bytes of a text
PICTURE = 64*1024*1024      # bytes of a picture
TEXT = "text/plain;charset=utf-8"
TEXTS = (TEXT, "UTF8_STRING", "text/plain", "TEXT", "STRING")
FOLDER = "Clipboard"
# Says for each new selection what kind it is: data, nil, clear or sensitive.
NOTICE = "cat >/dev/null; printf '%s\\n' \"$CLIPBOARD_STATE\""


def clean(data):
    """Text without the signs that could give a terminal orders."""
    text = data.decode("utf-8", "replace").replace("\r\n", "\n").replace("\r", "\n")
    return re.sub(r"[\x00-\x08\x0b-\x1f\x7f-\x9f]", "", text)


class Desktop:
    """The clipboard that all apps share."""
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

    def put(self, kind, data):
        subprocess.run([COPY, "--type", kind], input=data, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5, check=True)


class Controller:
    def __init__(self, desktop=None, data=None):
        self.desktop = desktop or Desktop()
        self.data = data or Path.home()/".local/share/pacific-native"
        self.lock = threading.Lock()
        self.held = None            # what the clipboard holds: (type, bytes)
        self.secret = False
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

    def handle(self, packet, stopped):
        return None

    # ---- from the other apps
    def listen(self):
        for line in self.watcher.stdout:
            try:
                with self.lock:
                    self.changed(line.decode().strip())
            except (OSError, ValueError, subprocess.SubprocessError):
                audit("service_failed")

    def changed(self, state):
        if state in ("nil", "clear"):
            if self.secret or state == "clear":
                self.held, self.secret = None, False
                self.tell("clear")
            elif self.held:
                self.desktop.put(*self.held)        # the app has quit
            return
        types = self.desktop.types()
        self.secret = state == "sensitive" or "x-kde-passwordManagerHint" in types
        text = next((t for t in TEXTS if t in types), None)
        if "image/png" in types and "text/uri-list" not in types:
            data = self.desktop.get("image/png", PICTURE)
            if data and data.startswith(b"\x89PNG\r\n\x1a\n") and ("image/png", data) != self.held:
                self.held = ("image/png", data)
                self.tell("picture", self.picture(data))
        elif text:
            data = self.desktop.get(text, MOST)
            if data and (TEXT, data) != self.held and not (self.held and self.held[0] == "text/uri-list" and "text/uri-list" in types):
                self.held = (TEXT, data)
                self.tell("text", body=clean(data))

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
        (self.place/"new").write_text(f"{kind}\t{self.count}\t{detail}\n{body}", encoding="utf-8", newline="")
        os.replace(self.place/"new", self.place/"status")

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
            except (OSError, ValueError, subprocess.SubprocessError):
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
        m = re.fullmatch(rb"(text|files) (\d{1,7})\n", line)
        if not m or not 0 < int(m[2]) <= MOST:
            raise ValueError("no header")
        return m[1].decode(), int(m[2])

    def drain(self):
        while select.select([self.pipe], [], [], .2)[0]:
            os.read(self.pipe, 65536)

    def copied(self, kind, data):
        if not self.watcher or self.watcher.poll() is not None:
            return                  # wl-copy would have to take the keyboard for a moment
        new = (TEXT, data) if kind == "text" else self.files(data.decode().split("\n"))
        self.held, self.secret = new, False
        self.desktop.put(*new)

    def files(self, names):
        """Only what lies in Native's own folder. A single picture can also be pasted into a text or a chat."""
        root = self.data.resolve()
        paths = [(root/name).resolve(strict=True) for name in names]
        if not all(p.is_relative_to(root) and p != root for p in paths):
            raise ValueError("outside")
        if len(paths) == 1 and paths[0].suffix.lower() == ".png" and paths[0].stat().st_size <= PICTURE:
            return "image/png", paths[0].read_bytes()
        return "text/uri-list", "".join(f"file://{quote(str(p))}\r\n" for p in paths).encode()
