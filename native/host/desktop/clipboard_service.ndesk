"""Session pasteboard. Native publishes snapshots and answers promises through its private FIFO.
The Wayland seat and the protocol both run on one event loop. No content enters logs or preferences.
See Pasteboard.md for the wire format and lifetime rules.
"""
import asyncio
import os
from pathlib import Path
import re
import secrets
import subprocess
import threading
import time
from urllib.parse import unquote, urlsplit

from host.media import audio_clip
from host.desktop import clipboard_styles
from host.desktop.clipboard_wayland import Desktop
from host.files.file_transfer import Exports, PORTAL, MAX_FILES
from host.core.safety import audit
from host.files import variants_service as v

KEPT, KEPT_BYTES = 30, 96<<20
MOST, BUNDLE, PICTURE = 1<<20, 4<<20, 64<<20
TEXT = "text/plain;charset=utf-8"
TEXTS = (TEXT, "UTF8_STRING", "text/plain", "TEXT", "STRING")
FILES, COPIED = "text/uri-list", "x-special/gnome-copied-files"
HTML, PNG = "text/html", "image/png"
STRING, PATHS = "public.utf8-plain-text", "org.pacific.paths"
MARKS, PICTURE_PATH = "org.pacific.marks", "org.pacific.picture-path"
CUSTOM = "application/vnd.pacific.uti;id="
AUDIO_PATH = "org.pacific.audio-path"
MIME = {**audio_clip.FORMATS, STRING: TEXT, "public.html": HTML, "public.rtf": "text/rtf", "public.png": PNG,
        "public.jpeg": "image/jpeg", "com.adobe.pdf": "application/pdf"}
OTHER, FOLDER = "Pacific-Hybrid", "Clipboard"
ID = re.compile(r"[A-Za-z0-9][A-Za-z0-9.-]{0,127}\Z")
ERRORS = (OSError, ValueError, v.Problem)


def clean(data):
    text = data.decode("utf-8", "replace").replace("\r\n", "\n").replace("\r", "\n")
    return re.sub(r"[\x00-\x08\x0b-\x1f\x7f-\x9f]", "", text)


def custom(name):
    return ID.fullmatch(name) and name not in (*MIME, PATHS, MARKS, PICTURE_PATH, AUDIO_PATH, "public.file-url", "public.svg-image")


def offered(types):
    """Only validated file lists can become paths. The vendor prefix cannot impersonate a built-in."""
    result = {}
    for identifier, mime in MIME.items():
        choices = TEXTS if mime == TEXT else ("text/rtf", "application/rtf") if mime == "text/rtf" else (mime,)
        if mime == audio_clip.WAV:
            choices = (mime, "audio/x-wav", "audio/wave", "audio/vnd.wave")
        if mime == "audio/flac":
            choices = (mime, "audio/x-flac")
        if match := next((kind for kind in choices if kind in types), None):
            result[identifier] = match
    for kind in types:
        if kind.startswith(CUSTOM) and custom(identifier := kind[len(CUSTOM):]) and len(result) < 32:
            result[identifier] = kind
    return result


def unpack(data):
    result, at = {}, 0
    while at < len(data):
        end = data.index(b"\n", at, at+160)
        name, length = data[at:end].decode("ascii").split(" ")
        length, at = int(length), end+1
        if not ID.fullmatch(name) or name in result or len(result) >= 32 or not -1 <= length <= len(data)-at:
            raise ValueError("bad representation")
        result[name] = None if length < 0 else data[at:at+length]
        at += max(0, length)
    return result


def pack(forms):
    return b"".join(f"{name} {len(data) if data is not None else -1}\n".encode()+ (data or b"") for name, data in forms.items())


def locate(name, own, other):
    place = own
    if name.startswith(OTHER+"/"):
        if not other:
            raise ValueError("not shared")
        other.shared()
        place, name = other.other, name[len(OTHER)+1:]
    if not name or ("/" not in name and name not in place.names):
        raise ValueError("outside")
    try:
        fd = place.open(name)
    except NotADirectoryError:
        fd = place.file(name)[0]
    try:
        return place, name, os.fstat(fd)
    finally:
        os.close(fd)


def find(name, data, other):
    place, inner, _ = locate(name, v.Place(data, (*v.OWN, "Trash"), (0o600, 0o700), v.LEVELS), other)
    return place.root/inner


class Controller:
    def __init__(self, other=None, desktop=None, data=None):
        self.other = other
        self.data = data or Path.home()/".local/share/pacific-native"
        self.own = v.Place(self.data, (*v.OWN, "Trash", FOLDER), (0o600, 0o700), v.LEVELS)
        self.desktop = desktop or Desktop()
        self.exports = Exports(self.data, other)
        self.count = self.last_write = self.question = 0
        self.cache, self.types, self.tasks = {}, {}, set()
        self.secret = self.connected = self.owns = False
        self.source = self.waiting = self.partial = None
        self.buffer = bytearray()
        self.history, self.entries, self.current = [], 0, 0

    def open(self, place):
        self.place = place
        self.exports.open(place)
        os.mkfifo(place/"text", mode=0o600)
        self.pipe = os.open(place/"text", os.O_RDWR | os.O_NONBLOCK | os.O_CLOEXEC)
        self.ready = threading.Event()
        self.thread = threading.Thread(target=asyncio.run, args=(self.run(),), daemon=True)
        self.thread.start()
        self.ready.wait(2)

    async def run(self):
        self.loop = asyncio.get_running_loop()
        self.stop = asyncio.Event()
        self.lock = asyncio.Lock()
        self.loop.add_reader(self.pipe, self.receive)
        try:
            try:
                self.desktop.open(self.changed)
                self.connected = True
            except (ImportError, KeyError, RuntimeError, OSError, ValueError):
                audit("service_failed")
            self.ready.set()
            await self.stop.wait()
        finally:
            self.reset()
            self.loop.remove_reader(self.pipe)
            os.close(self.pipe)
            self.desktop.finish()

    def finish(self):
        if self.thread.is_alive():
            self.loop.call_soon_threadsafe(self.stop.set)
            self.thread.join(3)
        self.exports.close()

    def handle(self, packet, stopped):
        return None

    def reset(self):
        self.current = 0
        self.count += 1
        for task in self.tasks:
            task.cancel()
        if self.waiting:
            self.waiting[2].cancel()
        self.waiting = self.source = None
        self.cache, self.types, self.secret, self.owns = {}, {}, False, False
        for name in ("answer", "provide", "status"):
            (self.place/name).unlink(missing_ok=True)

    def start(self, job):
        def finished(task):
            self.tasks.discard(task)
            if not task.cancelled() and task.exception():
                audit("service_failed")
        task = self.loop.create_task(job)
        self.tasks.add(task)
        task.add_done_callback(finished)

    def post(self, name, data):
        (self.place/"new").write_bytes(data)
        os.replace(self.place/"new", self.place/name)

    def tell(self, forms, what="offer"):
        self.post("status", f"{what} {self.count} {self.last_write}\n".encode()+pack(forms))

    def show_history(self):
        now = "secret" if self.secret else str(self.current or "")
        rows = ["\t".join((str(n), kind, *self.describe(kind, forms))) for n, kind, forms in self.history]
        self.post("history", ("\n".join([now, *rows])+"\n").encode())

    def remember(self, source):
        # Only concrete bytes belong to history. Promises hold their producer alive.
        forms = {k:d for k,d in source.items() if isinstance(d,bytes) and k not in TEXTS}
        if text := next((source[t] for t in TEXTS if isinstance(source.get(t),bytes)), None):
            forms[TEXT] = text
        key = next((k for k in (FILES,TEXT,PNG,*audio_clip.TYPES) if k in forms), None)
        if key and not self.secret:
            kind = {FILES:"files",TEXT:"text",PNG:"picture"}.get(key,"audio")
            old = next((e for e in self.history if e[0]==self.current or
                        (e[1]==kind and e[2].get(key)==forms[key])), None)
            if old:
                self.history.remove(old)
                self.current = old[0]
            else:
                self.entries += 1
                self.current = self.entries
            self.history.insert(0,(self.current,kind,forms))
            while len(self.history)>KEPT or len(self.history)>1 and sum(len(d) for _,_,f in self.history for d in f.values())>KEPT_BYTES:
                self.history.pop()
        self.show_history()

    def describe(self, kind, forms):
        """The names of the forms, and what a list shows of the content: lines with \x1f between them."""
        names = [name for name, there in (("Files", FILES in forms), ("Picture", "image/png" in forms), ("Text", TEXT in forms),
                                          ("Styled text", HTML in forms or MARKS in forms), ("RTF", "text/rtf" in forms or "application/rtf" in forms)) if there]
        if any(k in forms for k in audio_clip.TYPES):
            names.append("Audio")
        if kind == "audio":
            data = next(forms[m] for m in audio_clip.TYPES if m in forms)
            text = f"Audio clip · {(len(data)-44)/192000:.1f} s" if audio_clip.canonical(data) else "Audio clip"
        elif kind == "picture":
            data = forms["image/png"]
            text = f"{int.from_bytes(data[16:20])} × {int.from_bytes(data[20:24])} pixels"
        elif kind == "files":
            text = "\n".join(unquote(line.rstrip("/").rpartition("/")[2]) for line in forms[FILES].decode("utf-8", "replace").split() if line.startswith("file:"))
        else:
            text = clean(forms[TEXT][:4000])
        return ", ".join(names), "\x1f".join(line.replace("\t", "    ")[:200] for line in clean(text.encode()).split("\n")[:40]).encode()[:1200].decode("utf-8", "ignore")

    def pick(self, number):
        entry = next((e for e in self.history if e[0]==number), None)
        if not entry or not self.connected:
            return
        forms = entry[2].copy()
        selection = None
        if FILES in forms:
            names = self.names(forms[FILES])
            if not names:
                return
            try:
                current, selection = self.files(names)
            except ERRORS:
                return
            # Only the freshly validated list may be offered to other apps.
            forms.pop(COPIED,None)
            forms.pop(FILES)
            forms.update({k:d for k,d in current.items() if k in (FILES,COPIED)})
        marks = forms.pop(MARKS,None)
        if marks and HTML not in forms:
            forms[HTML] = clipboard_styles.html(clean(forms[TEXT]), marks.decode("ascii"))
        if TEXT in forms:
            forms.update({t:forms[TEXT] for t in ("UTF8_STRING","text/plain")})
        self.reset()
        self.restore(forms, selection)

    def restore(self, forms, selection=None):
        self.cache = forms
        self.put(forms, selection)
        self.owns = True
        self.types = offered(forms)
        self.start(self.imported(forms))

    # The source may disappear. Retain a bounded fallback and any representations actually requested.
    def changed(self, offer, lost=False):
        if lost:
            self.connected = False
        if offer is None and self.source is None and not self.owns:
            return
        kept = self.cache if offer is None and self.source and not self.secret and not lost else {}
        self.reset()
        if offer is None:
            if kept:
                self.restore(kept)
            else:
                self.show_history()
                self.tell({})
            return
        self.source = offer
        self.types = offered(offer.types)
        self.secret = offer.sensitive
        if self.secret:
            self.types = {STRING:self.types[STRING]} if STRING in self.types else {}
        self.start(self.imported(offer.types))

    async def get(self, mime):
        if mime in self.cache:
            return self.cache[mime]
        if not self.source:
            return None
        most = PICTURE if mime in (PNG,*audio_clip.TYPES) else MOST if mime in (*TEXTS, FILES, COPIED) else BUNDLE
        data = await self.source.get(mime, most)
        if not data or len(data) > most:
            return None
        if mime == PNG and not data.startswith(b"\x89PNG\r\n\x1a\n"):
            return None
        if not self.secret and sum(map(len,self.cache.values()))+len(data) <= PICTURE+2*BUNDLE:
            self.cache[mime] = data
        return data

    async def imported(self, kinds):
        # Do not leave a previous selection pasteable behind a stalled producer.
        version = self.count
        def revoke():
            if self.count == version:
                self.tell({})
                self.count += 1
        timeout = self.loop.call_later(.05, revoke)
        try:
            forms = await self.fallback(kinds)
        finally:
            timeout.cancel()
        snapshot = self.cache if PATHS in forms else {k:d for k,d in self.cache.items() if k not in (FILES,COPIED)}
        self.remember(snapshot)
        self.tell(forms)

    async def fallback(self, kinds):
        forms = dict.fromkeys(self.types)
        if not self.secret and (FILES in kinds or COPIED in kinds):
            listed = await self.get(FILES if FILES in kinds else COPIED)
            if listed:
                if FILES not in kinds:
                    listed = listed.partition(b"\n")[2]
                names = await asyncio.to_thread(self.names, listed)
                if names:
                    self.cache[FILES] = listed
                    return {PATHS:"\n".join(names).encode()}
        if STRING in self.types:
            text = await self.get(self.types[STRING])
            if text:
                forms[STRING] = clean(text).encode()
                if "public.html" in self.types:
                    forms[MARKS] = None
            else:
                forms.pop(STRING)
        if "public.png" in forms:
            if STRING not in forms and not await self.get(PNG):
                forms.pop("public.png")
            else:
                forms[PICTURE_PATH] = None
        if mime := self.audio_type():
            if STRING in forms or "public.png" in forms or await self.get(mime):
                forms[AUDIO_PATH] = None
            else:
                for t in audio_clip.FORMATS:
                    forms.pop(t,None)
        return forms

    def audio_type(self):
        return next((self.types[k] for k in audio_clip.FORMATS if k in self.types),None)

    async def copy_audio(self, data):
        if not self.connected:
            raise OSError
        self.reset()
        self.restore({audio_clip.WAV:data})

    async def paste_audio(self):
        version=self.count
        mime=self.audio_type()
        if not mime or self.secret:
            raise ValueError
        data=await self.get(mime)
        if version != self.count or not data:
            raise ValueError
        self.remember(self.cache)
        return mime,data

    async def answer(self, version, number, name):
        if version != self.count:
            return
        data = None
        cached = len(self.cache)
        try:
            if name == MARKS and "public.html" in self.types and STRING in self.types:
                text = self.cache.get(self.types[STRING])
                if text and (html := await self.get(HTML)):
                    data = (await asyncio.to_thread(clipboard_styles.runs, clean(text), html)).encode()
            elif name == AUDIO_PATH and self.audio_type():
                mime,raw = await self.paste_audio()
                clip = await asyncio.to_thread(audio_clip.decode, mime, raw)
                data = (await asyncio.to_thread(self.picture, audio_clip.wav(clip), ".wav")).encode()
            elif name == PICTURE_PATH and "public.png" in self.types:
                if png := await self.get(PNG):
                    data = (await asyncio.to_thread(self.picture, png)).encode()
            elif name in self.types and name != STRING:
                data = await self.get(self.types[name])
        except (*ERRORS, subprocess.SubprocessError):
            audit("service_failed")
        if version == self.count:
            if len(self.cache) != cached:
                self.remember(self.cache)
            self.post("answer", f"{version} {number} {int(data is not None)}\n".encode()+(data or b""))

    # Conversely, lazy Native representations are requested through an inotify wakeup.
    def promise(self, revision, name):
        resolved, value = False, None

        async def supply():
            nonlocal resolved, value
            async with self.lock:
                if revision != self.count:
                    return None
                if not resolved:
                    self.question += 1
                    reply = self.loop.create_future()
                    self.waiting = self.last_write, self.question, reply
                    self.post("provide", f"{self.last_write} {self.question} {name}\n".encode())
                    try:
                        value = await asyncio.wait_for(reply, 5)
                    except TimeoutError:
                        value = None
                    finally:
                        if self.waiting and self.waiting[2] is reply:
                            self.waiting = None
                    if value is not None and revision == self.count and sum(map(len,self.cache.values()))+len(value) <= PICTURE+2*BUNDLE:
                        self.cache[MIME.get(name, CUSTOM+name)] = value
                        self.remember(self.cache)
                    resolved = True
                return value
        return supply

    def publish(self, version, items):
        if version <= self.last_write:
            raise ValueError("stale")
        self.last_write = version
        self.reset()
        try:
            if not self.connected:
                raise OSError("no seat")
            marks = items.pop(MARKS, None)
            if marks and not items.get(STRING):
                raise ValueError("marks")
            selection = None
            if PATHS in items:
                if len(items) != 1 or not items[PATHS] or len(items[PATHS]) > MOST:
                    raise ValueError("files")
                forms, selection = self.files(items[PATHS].decode().split("\n"))
            else:
                forms = {}
                for name, data in items.items():
                    if name not in MIME and not custom(name):
                        raise ValueError("type")
                    if name == STRING and data and len(data) > MOST:
                        raise ValueError("text")
                    forms[MIME.get(name, CUSTOM+name)] = data if data is not None else self.promise(self.count, name)
            self.cache = {k:d for k,d in forms.items() if isinstance(d,bytes)}
            if marks:
                self.cache[MARKS] = marks
            if TEXT in forms:
                forms.update({t: forms[TEXT] for t in ("UTF8_STRING","text/plain")})
            self.put(forms, selection)
            self.owns = bool(forms)
            self.remember(self.cache)
        except ERRORS:
            self.show_history()
            self.tell({}, "failed")
            audit("request_rejected")

    def receive(self):
        self.buffer.extend(os.read(self.pipe, 65536))
        if self.partial:
            self.partial.cancel()
        while self.buffer:
            end = self.buffer.find(b"\n")
            if end < 0:
                if len(self.buffer) > 32:
                    self.buffer.clear()
                    audit("request_rejected")
                break
            # New writers precede each header with a line break. Discard a broken header
            # without discarding the next copy when both arrived in the same read.
            if not end:
                del self.buffer[0]
                continue
            match = re.fullmatch(rb"(board|read|supply|text|files|pick|wipe) ([0-9]{1,7})", self.buffer[:end])
            if not match or not 0 < (length := int(match[2])) <= BUNDLE+1024:
                del self.buffer[:end+1]
                audit("request_rejected")
                continue
            if len(self.buffer) < end+1+length:
                break
            data = bytes(self.buffer[end+1:end+1+length])
            del self.buffer[:end+1+length]
            try:
                self.handle_frame(match[1], data)
            except ERRORS:
                audit("request_rejected")
        if self.buffer:
            self.partial = self.loop.call_later(3, self.buffer.clear)

    def handle_frame(self, command, data):
        if command == b"board":
            version, body = data.split(b"\n", 1)
            self.publish(int(version), unpack(body))
        elif command == b"pick":
            self.pick(int(data))
        elif command == b"wipe" and data == b"1":
            self.history = [e for e in self.history if e[0]==self.current]
            self.show_history()
        elif command == b"supply":
            header, value = data.split(b"\n", 1)
            version, number, ok = map(int,header.split())
            if self.waiting and self.waiting[:2] == (version,number) and not self.waiting[2].done():
                self.waiting[2].set_result(value if ok and len(value) <= BUNDLE else None)
        elif command == b"read":
            version, number, name = data.decode("ascii").split()
            if len(self.tasks) < 2 and version.isdecimal() and number.isdecimal() and len(number) <= 20 and ID.fullmatch(name):
                self.start(self.answer(int(version), int(number), name))
        elif command in (b"text",b"files"):
            self.publish(self.last_write+1, {STRING if command==b"text" else PATHS:data})

    def names(self, listed):
        names = []
        try:
            for line in listed.decode().splitlines():
                if not line or line.startswith("#"):
                    continue
                url = urlsplit(line)
                if url.scheme != "file" or url.netloc not in ("", "localhost") or url.query or url.fragment:
                    return None
                path = Path(unquote(url.path, errors="strict"))
                if path.is_relative_to(self.data):
                    name = str(path.relative_to(self.data))
                elif self.other:
                    name = OTHER+"/"+str(path.relative_to(self.other.other.root))
                else:
                    return None
                locate(name, self.own, self.other)
                names.append(name)
                if len(names) > v.CHOSEN:
                    return None
        except ERRORS:
            return None
        return names

    def files(self, names):
        if not 0 < len(names) <= v.CHOSEN:
            raise ValueError("count")
        paths = [locate(name, self.own, self.other) for name in names]
        links = [(place.root/name).as_uri() for place,name,_ in paths]
        forms = {FILES: "".join(link+"\r\n" for link in links).encode(), COPIED: "\n".join(["copy", *links]).encode(),
                 TEXT: "\n".join(Path(name).name for name in names).encode()}
        if len(names) == 1 and names[0].lower().endswith(".png"):
            place, name, _ = paths[0]
            fd, info = place.file(name)
            with os.fdopen(fd, "rb") as stream:
                if info.st_size <= PICTURE:
                    data = stream.read(PICTURE+1)
                    if len(data) <= PICTURE and data.startswith(b"\x89PNG\r\n\x1a\n"):
                        if name.startswith(FOLDER+"/"):
                            return {PNG:data}, None
                        forms[PNG] = data
        return forms, (names, [info for _,_,info in paths])

    def put(self, forms, selection):
        # History stores concrete bytes. Only the live Wayland offer has
        # providers, so a portal key is never retained or replayed.
        if not selection:
            self.desktop.put(audio_clip.providers(forms))
            return
        names, originals = selection
        def provide(kind):
            if kind == PORTAL:
                return self.exports.offer(names, True, originals)
            for name, original in zip(names, originals):
                if not os.path.samestat(locate(name,self.own,self.other)[2], original):
                    raise ValueError("changed")
            return forms[kind]
        live = forms.copy()
        for mime in (FILES, COPIED):
            live[mime] = lambda kind=mime: asyncio.to_thread(provide, kind)
        if len(names) <= MAX_FILES and not any(n.partition("/")[0] in ("Trash",FOLDER) for n in names):
            live[PORTAL] = lambda: asyncio.to_thread(provide, PORTAL)
        self.desktop.put(live)

    def picture(self, data, suffix=".png"):
        """Create a private staging file when Finder or Terminal requests a path."""
        (self.data/FOLDER).mkdir(mode=0o700, exist_ok=True)
        folder = self.own.open(FOLDER)
        name = time.strftime("Pasted %Y-%m-%d %H.%M.%S ")+secrets.token_hex(4)+suffix
        try:
            fd = os.open(name, v.NEW, 0o600, dir_fd=folder)
            with os.fdopen(fd, "wb") as out:
                out.write(data)
            for old in os.listdir(folder):
                if old != name and re.fullmatch(r"Pasted [0-9]{4}-[0-9-]+ [0-9.]+(?: [0-9a-f]{8})?\.(?:png|wav)", old):
                    os.unlink(old, dir_fd=folder)
        finally:
            os.close(folder)
        return FOLDER+"/"+name
