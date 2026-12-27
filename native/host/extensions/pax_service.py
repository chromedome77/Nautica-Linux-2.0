"""Pacific's side of the extensions. It lives with the other services, so neither a crash of the desktop nor one of an
extension ends it. One thread does everything: it starts and watches the extensions, checks each wish against what the user
agreed to, and tells the desktop what to draw. The desktop reads the file “status” and writes requests, one per line."""
from collections import deque
from contextlib import contextmanager
from functools import cache
import hashlib
import json
import os
from pathlib import Path
import queue
import secrets
import selectors
import socket
import tempfile
import threading
import time
from urllib.parse import urlsplit
from urllib.request import HTTPSHandler, ProxyHandler, Request, build_opener

from host.extensions import pax_format as pax
from host.network.forecast import NoRedirect
from host.extensions.pax_box import Box
from host.extensions.pax_store import Store
from host.core.safety import audit

HERE = Path(__file__).resolve().parents[2]
INTERFACE = 1                           # the same number is in pax_client.py, which must not be imported here
CRASHES, WITHIN, TRIAL = 3, 600, 60
DELAYS = (2, 10)
MESSAGE, PAGE, PAGE_TIME = 16384, 4*1024*1024, 15
RATE, BURST = 10, 20                    # messages in a second, and how many at once
NOTE_EVERY, NOTE_BURST = 20, 3          # seconds for a notification
CHIPS = {"coretemp": "processor", "k10temp": "processor", "zenpower": "processor", "cpu_thermal": "processor",
         "amdgpu": "graphics", "nouveau": "graphics", "i915": "graphics", "xe": "graphics", "nvme": "disk", "drivetemp": "disk"}


def looks(extension):
    return (extension.symbol, extension.color) if extension else (pax.SYMBOLS[0], "Gray")


def line(row):
    """One row for the desktop, which reads lines of 2048 bytes. Every field stays, and if there is too much, the longest one
    gets shorter. What the user agrees to is never that long: the format allows five addresses of 100 characters each."""
    fields = [pax.clean(value, 600).encode() for value in row]
    while (over := sum(map(len, fields))+len(fields)-1900) > 0:
        longest = max(range(len(fields)), key=lambda n: len(fields[n]))
        fields[longest] = fields[longest][:-over].decode("utf-8", "ignore").encode()
    return b"\t".join(fields).decode()


class Refused(Exception):
    def __init__(self, kind, text):
        super().__init__(text)
        self.kind = kind


# ------------------------------------------------------------------ what Pacific does for an extension

def temperatures(root=Path("/sys/class/hwmon")):
    found = []
    for chip in sorted(root.glob("hwmon*")):
        try:
            name = pax.clean((chip/"name").read_text(), 40)
        except OSError:
            continue
        for file in sorted(chip.glob("temp*_input"))[:64]:
            try:
                value = int(file.read_text())/1000
            except (OSError, ValueError):
                continue
            label = file.with_name(file.name.replace("_input", "_label"))
            try:
                label = pax.clean(label.read_text(), 40)
            except OSError:
                label = ""
            if -40 < value < 150:
                found.append({"name": (name+" "+label).strip(), "kind": CHIPS.get(name, "other"), "celsius": round(value, 1)})
    return found[:128]


@cache
def card():
    from host.system.process_devices import Card            # NVIDIA's library is only loaded when somebody asks
    return Card()


def graphics(cards=Path("/sys/bus/pci/drivers/nvidia")):
    """NVIDIA's cards tell their temperature only through NVIDIA's own library. One that sleeps isn't woken up for this."""
    try:
        states = [file.read_text().strip() for file in cards.glob("*:*/power/runtime_status")]
    except OSError:
        states = []
    if not states or "suspended" in states or not card().lib:
        return []
    value = card().number("nvmlDeviceGetTemperature", 0)
    return [{"name": "nvidia", "kind": "graphics", "celsius": float(value)}] if 0 < value < 150 else []


def sensors():
    return graphics()+temperatures()


def memory(file=Path("/proc/meminfo")):
    values = dict(line.split(":", 1) for line in file.read_text().splitlines())
    return {key: int(values[name].split()[0])*1024 for key, name in (("total", "MemTotal"), ("available", "MemAvailable"))}


def allowed_address(url, hosts):
    """Only https, only the hosts that the user saw, and nothing hidden in the address."""
    try:
        parts = urlsplit(url)
        fine = (parts.scheme == "https" and parts.hostname in hosts and parts.port in (None, 443) and "@" not in parts.netloc
                and url.isascii() and url.isprintable() and " " not in url and len(url) <= 2000)
    except ValueError:
        fine = False
    if not fine:
        raise Refused("permission", "Only https pages of these hosts may be loaded: "+", ".join(sorted(hosts)) if hosts
                      else "This extension has no permission to load pages.")
    return url


def load(url):
    """Certificates are checked, and a page can't send Pacific on to another address."""
    client = build_opener(ProxyHandler({}), NoRedirect(), HTTPSHandler())
    end, data = time.monotonic()+PAGE_TIME, bytearray()
    try:
        with client.open(Request(url, headers={"User-Agent": "Pacific extension", "Accept-Encoding": "identity"}), timeout=5) as page:
            while part := page.read1(65536):
                data += part
                if len(data) > PAGE:
                    raise Refused("failed", "The page is larger than 4 MB.")
                if time.monotonic() > end:
                    raise Refused("failed", "The page took too long.")
    except (OSError, ValueError) as wrong:          # HTTPError and URLError are OSErrors
        raise Refused("failed", "The page can't be loaded: "+pax.clean(getattr(wrong, "reason", wrong), 120)) from wrong
    return bytes(data)


# ------------------------------------------------------------------ one running extension

class Runner:
    def __init__(self, identifier, extension, box, now):
        self.identifier, self.extension, self.box, self.began = identifier, extension, box, now
        self.menu, self.folders = None, []
        self.tokens, self.counted, self.resume = BURST, now, 0
        self.notes, self.noted = NOTE_BURST, now
        self.look = now+0.5
        self.working = 0

    def may(self, name):
        if not self.extension.permission(name):
            raise Refused("permission", f"Permissions.plist doesn't ask for “{name}”.")
        return self.extension.permission(name)

    def take(self, now):
        """Whether one more message may be read now. If not, it waits in the socket, and so does its sender."""
        self.tokens = min(BURST, self.tokens+(now-self.counted)*RATE)
        self.counted = now
        if self.tokens < 1:
            self.resume = now+(1-self.tokens)/RATE+0.05
            return False
        self.tokens -= 1
        return True


class Service:
    def __init__(self, folder, home=None, pacific=None, examples=None, start=Box):
        self.folder, self.home = Path(folder), Path(home or Path.home())
        self.pacific = pacific or pax.pacific_version(HERE)
        self.examples = examples or HERE/"extensions"
        self.start_box = start
        self.store = Store(self.home, self.pacific)
        self.running, self.crashes, self.again, self.ended = {}, {}, {}, {}
        self.found, self.faces, self.looked, self.ticket, self.watching = {}, {}, 0, None, False
        self.notices, self.serial, self.said = deque(maxlen=5), 0, (0, "")
        self.state, self.trouble = "ready", ""
        self.written, self.write_at, self.save_at, self.last = None, 0, 0, 0
        self.selector, self.results, self.rest = selectors.DefaultSelector(), queue.SimpleQueue(), b""
        self.wake, self.waker = os.pipe2(os.O_NONBLOCK|os.O_CLOEXEC)
        self.selector.register(self.wake, selectors.EVENT_READ, "wake")

    # -------------------------------------------------------------- the loop

    def open(self):
        try:
            self.store.open()
        except BlockingIOError:
            self.state, self.trouble = "busy", "Another Pacific-Native window is running the extensions."
        except (OSError, ValueError, pax.Problems) as wrong:
            self.state, self.trouble = "error", "Extensions can't be used: "+pax.clean(wrong, 120)
            audit("service_failed")
        if self.state == "ready":
            for identifier, item in list(self.store.items.items()):
                extension = self.usable(identifier)
                if item["On"] and extension and extension.login:
                    self.start(identifier)
                elif item["On"] and extension:
                    item["On"] = False
                    self.save_at = time.monotonic()
        self.write()

    def close(self):
        for identifier in list(self.running):
            self.stop(identifier)
        if self.state == "ready" and self.save_at:
            self.keep()
        self.store.close()
        self.selector.close()
        os.close(self.wake)
        os.close(self.waker)

    def due(self):
        times = [t for t in (self.write_at, self.save_at, *self.again.values()) if t]
        for runner in self.running.values():
            times += [t for t in (runner.look, runner.resume) if t]
            if self.store.items[runner.identifier]["Trial"]:
                times.append(runner.began+TRIAL)
        if self.ticket:
            times.append(self.ticket[2])
        return min(times, default=None)

    def step(self, longest=None):
        """Wait for the next thing and do it."""
        due = self.due()
        wait = None if due is None else max(0.0, due-time.monotonic())
        if longest is not None:
            wait = longest if wait is None else min(wait, longest)
        for key, _ in self.selector.select(wait):
            kind = key.data
            if kind == "wake":
                try:
                    os.read(self.wake, 4096)
                except BlockingIOError:
                    pass
            elif kind == "request":
                self.requests(os.read(key.fd, 65536))
            elif self.running.get(kind[1].identifier) is kind[1]:
                self.guard(kind[1], self.message if kind[0] == "socket" else self.left)
        while not self.results.empty():
            self.results.get()()
        self.clock(time.monotonic())

    def guard(self, runner, action, *more):
        """A fault of Pacific's own ends this extension, never the service."""
        try:
            action(runner, *more)
        except Exception:
            audit("service_failed")
            if self.running.get(runner.identifier) is runner:
                self.stop(runner.identifier)
                self.ended[runner.identifier] = "Pacific had to stop it."
                self.changed()

    def clock(self, now):
        for runner in list(self.running.values()):
            if runner.resume and now >= runner.resume:
                runner.resume = 0
                self.selector.register(runner.box.socket, selectors.EVENT_READ, ("socket", runner))
            if now >= runner.look:
                runner.look = now+runner.box.watch(now)
                runner.box.listen()
                if self.watching:
                    self.changed(2)
            item = self.store.items[runner.identifier]
            if item["Trial"] and now >= runner.began+TRIAL:
                item["Trial"] = False
                self.save_at = self.save_at or now
        for identifier, when in list(self.again.items()):
            if now >= when:
                del self.again[identifier]
                self.start(identifier)
        if self.ticket and now >= self.ticket[2]:
            self.ticket = None
            self.changed()
        if self.save_at and now >= self.save_at:
            self.keep()
        if self.write_at and now >= self.write_at:
            self.write()

    def later(self, work, done):
        """Something slow, in a thread of its own. done gets the result here, or the exception."""
        def run():
            try:
                result = work()
            except Exception as wrong:
                result = wrong
            self.results.put(lambda: done(result))
            try:
                os.write(self.waker, b"x")
            except OSError:
                pass
        threading.Thread(target=run, daemon=True).start()

    def keep(self):
        self.save_at = 0
        try:
            self.store.save()
        except OSError:
            audit("service_failed")

    # -------------------------------------------------------------- starting and ending

    def usable(self, identifier):
        try:
            return self.store.extension(identifier)
        except (OSError, ValueError) as wrong:        # Problems are ValueErrors
            self.ended[identifier] = pax.clean(wrong, 200) if isinstance(wrong, ValueError) else "Its files can't be read."
            return None

    def start(self, identifier):
        if identifier in self.running or identifier not in self.store.items:
            return
        self.again.pop(identifier, None)
        self.ended.pop(identifier, None)
        extension = self.usable(identifier)
        self.changed()
        if not extension:
            return
        folders = self.store.handed(identifier, extension)
        write = bool(folders) and extension.permission("Folders").write
        try:
            box = self.start_box(self.store.copies/extension.digest, extension.entry, [(name, fd, write) for name, fd in folders])
        except Exception:                             # any layer that is missing: rather not at all
            self.ended[identifier] = "The sandbox couldn't be set up, so it wasn't started."
            audit("extension_failed")
            return
        finally:
            for _, fd in folders:
                os.close(fd)
        runner = Runner(identifier, extension, box, time.monotonic())
        runner.folders = ["/folders/"+name for name, _ in folders]
        self.running[identifier] = runner
        self.selector.register(box.socket, selectors.EVENT_READ, ("socket", runner))
        self.selector.register(box.pidfd, selectors.EVENT_READ, ("end", runner))
        audit("extension_started")

    def drop(self, runner):
        del self.running[runner.identifier]
        for file in (runner.box.socket, runner.box.pidfd):
            try:
                self.selector.unregister(file)
            except KeyError:
                pass

    def stop(self, identifier):
        """Because the user or Pacific wants it. This isn't a crash."""
        self.again.pop(identifier, None)
        runner = self.running.get(identifier)
        if runner:
            self.drop(runner)
            runner.box.close()
        self.changed()

    def left(self, runner):
        """The extension has ended by itself."""
        identifier, now = runner.identifier, time.monotonic()
        self.drop(runner)
        why = pax.clean(runner.box.reason(), 200)
        runner.box.close()
        self.changed()
        if not why:
            self.ended[identifier] = "It has finished its work."
            return
        audit("extension_failed")
        item = self.store.items[identifier]
        if item["Trial"] and item["Previous"] and now-runner.began < TRIAL:
            before = item["Versions"][item["Previous"]]["Version"]
            text = f"Version {runner.extension.version} failed right after the update, so {before} is back. {why}"
            self.store.swap(identifier, text, bad=True)
            self.crashes.pop(identifier, None)
            self.note(runner.extension.name, "", text)
            self.start(identifier)
            return
        times = self.crashes.setdefault(identifier, deque(maxlen=CRASHES))
        times.append(now)
        if len(times) == CRASHES and now-times[0] < WITHIN:
            item.update(On=False, Note=f"Stopped after three crashes. {why}")
            self.note(runner.extension.name, "", item["Note"])
            self.crashes.pop(identifier)
            self.save_at = now
        else:
            recent = sum(now-t < WITHIN for t in times)
            self.again[identifier] = now+DELAYS[min(recent, len(DELAYS))-1]
            self.ended[identifier] = "It crashed and starts again. "+why

    # -------------------------------------------------------------- what extensions ask for

    def message(self, runner):
        if not runner.take(time.monotonic()):
            self.selector.unregister(runner.box.socket)
            return
        try:
            data = runner.box.socket.recv(MESSAGE+1)
        except BlockingIOError:
            return
        except OSError:
            data = b""
        if not data:                                  # it closed its end; the end of the process comes by itself
            self.selector.unregister(runner.box.socket)
            return
        number = None
        try:
            if len(data) > MESSAGE:
                raise Refused("form", "This message is too long.")
            try:
                asked = json.loads(data)
                number, do = asked["id"], asked["do"]
            except (ValueError, KeyError, TypeError, RecursionError):
                raise Refused("form", "This message can't be understood.") from None
            if type(number) is not int or not isinstance(do, str):
                raise Refused("form", "This message can't be understood.")
            self.reply(runner, number, self.wish(runner, number, do, asked))
        except Refused as wrong:
            self.send(runner, {"id": number if type(number) is int else 0, "error": wrong.kind, "text": str(wrong)})

    def send(self, runner, message, data=None):
        text = json.dumps(message).encode()
        try:
            if data is None:
                runner.box.socket.send(text)
            else:
                file = os.memfd_create("page", os.MFD_CLOEXEC)
                try:
                    with open(file, "wb", closefd=False) as out:
                        out.write(data)
                    os.lseek(file, 0, 0)
                    socket.send_fds(runner.box.socket, [text], [file])
                finally:
                    os.close(file)
        except BlockingIOError:                       # hundreds of answers that nobody reads
            self.stop(runner.identifier)
            self.ended[runner.identifier] = "It didn't listen to Pacific any more, so it was stopped."
        except OSError:
            pass                                      # it is ending

    LATER = object()

    def reply(self, runner, number, value):
        if value is self.LATER or self.running.get(runner.identifier) is not runner:
            return
        self.send(runner, {"id": number, "value": value} if not isinstance(value, bytes) else {"id": number},
                  value if isinstance(value, bytes) else None)

    def wish(self, runner, number, do, asked):
        if do == "hello":
            if asked.get("interface") != INTERFACE:
                raise Refused("form", "This interface isn't known.")
            return {"interface": INTERFACE, "folders": runner.folders,
                    "settings": runner.extension.values(self.store.items[runner.identifier]["Settings"])}
        if do == "menu":
            runner.may("MenuBar")
            lines, buttons = asked.get("lines", []), asked.get("buttons", [])
            if not all(isinstance(v, list) and len(v) <= 100 for v in (lines, buttons)):
                raise Refused("form", "Lines and buttons must be lists.")
            made = (pax.clean(asked.get("text", ""), 24), tuple(pax.clean(t, 60) for t in lines[:8]),
                    tuple(pax.clean(t, 40) for t in buttons[:6]))
            made = made if made[0] else None
            if made != runner.menu:
                runner.menu = made
                self.changed()
            return None
        if do == "notify":
            runner.may("Notifications")
            now = time.monotonic()
            runner.notes, runner.noted = min(NOTE_BURST, runner.notes+(now-runner.noted)/NOTE_EVERY), now
            if runner.notes < 1:
                raise Refused("often", f"Too many notifications. One in {NOTE_EVERY} seconds is allowed.")
            runner.notes -= 1
            self.note(runner.extension.name, pax.clean(asked.get("title", ""), 60), pax.clean(asked.get("text", ""), 200))
            return None
        if do == "temperatures":
            runner.may("Sensors")
            return self.slowly(runner, number, sensors)
        if do == "memory":
            runner.may("Memory")
            return memory()
        if do == "load":
            address = allowed_address(asked.get("url") if isinstance(asked.get("url"), str) else "", runner.may("Network").hosts)
            return self.slowly(runner, number, lambda: load(address))
        raise Refused("form", f"Pacific doesn't know “{pax.clean(do,40)}”.")

    def slowly(self, runner, number, work):
        if runner.working >= 2:
            raise Refused("often", "Wait for the answer before you ask again.")
        runner.working += 1
        def done(result):
            runner.working -= 1
            if self.running.get(runner.identifier) is not runner:
                return
            if isinstance(result, Refused):
                self.send(runner, {"id": number, "error": result.kind, "text": str(result)})
            elif isinstance(result, Exception):
                self.send(runner, {"id": number, "error": "failed", "text": "That didn't work."})
            else:
                self.reply(runner, number, result)
        self.later(work, done)
        return self.LATER

    def note(self, name, title, text):
        self.serial += 1
        # The name stands alone, so everybody can see who is speaking.
        self.notices.append((self.serial, name, " – ".join(filter(None, (title, text)))))
        self.changed(0)

    # -------------------------------------------------------------- what the desktop asks for

    def requests(self, data):
        lines = (self.rest+data).split(b"\n")
        self.rest = lines.pop()[-4096:]
        for line in lines[:50]:
            try:
                fields = line.decode("utf-8").split("\t")
                self.request(*fields)
            except (UnicodeDecodeError, TypeError, KeyError, IndexError):
                audit("request_rejected")
            except (OSError, ValueError) as wrong:
                self.say(pax.clean(wrong, 200) if isinstance(wrong, ValueError) else "That didn't work.")
        self.write()

    def say(self, text):
        self.said = (self.said[0]+1, text)

    def request(self, verb, *more):
        actions = {"list": self.look, "watch": self.watch, "ask": self.ask, "open": self.open_file, "cancel": self.cancel,
                   "confirm": self.confirm, "on": self.turn_on, "off": self.turn_off, "set": self.set, "folder": self.choose,
                   "restore": self.restore, "remove": self.remove, "button": self.press, "files": self.files}
        if self.state != "ready" and verb not in ("list", "watch", "files"):
            return self.say(self.trouble)
        actions[verb](*more)

    def watch(self, state):
        self.watching = state == "on"

    def look(self):
        """What is there to install: examples that come with Pacific, and what lies in the usual folders."""
        if self.state != "ready":
            return
        own = self.home/".local/share/pacific-native"
        places = [(self.examples, "Comes with Pacific")]+[(self.home/n, n) for n in ("Downloads", "Desktop", "Documents")]+[
            (own/n, n+" in Pacific-Native") for n in ("Downloads", "Desktop", "Documents")]
        def work():
            found, end = {}, time.monotonic()+3
            for folder, label in places:
                try:
                    names = sorted(name for name in os.listdir(folder) if name.lower().endswith(".pax") and not name.startswith("."))
                except OSError:
                    continue
                for name in names[:20]:
                    path = folder/name
                    if time.monotonic() > end:
                        return found
                    try:
                        made = pax.read(path, self.pacific)
                    except pax.Problems as wrong:
                        made = wrong
                    except OSError:
                        continue
                    if isinstance(made, pax.Extension):
                        made.files.clear()            # it is read again when somebody wants to install it
                    found[hashlib.sha256(os.fsencode(path)).hexdigest()[:16]] = path, label, made
            return found
        def done(result):
            self.found = result if isinstance(result, dict) else {}
            self.changed(0)
        self.later(work, done)

    def ask(self, key):
        self.offer(self.found[key][0])

    def own(self, path):
        """A name from Finder, which only knows Pacific-Native's own folders."""
        parts = path.split("/")
        if len(parts) < 2 or not parts[-1].lower().endswith(".pax") or any(not p or p.startswith(".") for p in parts):
            raise ValueError("That isn't an extension.")
        root = self.home/".local/share/pacific-native"
        target = root.joinpath(*parts)
        if target.parent.resolve() != root.resolve().joinpath(*parts[:-1]):
            raise ValueError("That isn't an extension.")
        return target

    def open_file(self, path):
        self.offer(self.own(path))

    def files(self, *paths):
        """Finder shows these and would like to know how they look."""
        self.looked += 1
        turn = self.looked
        def work():
            found, end = {}, time.monotonic()+3
            for path in paths[:60]:
                try:
                    if time.monotonic() < end:
                        found[path] = pax.face(self.own(path))
                except (OSError, ValueError):
                    pass
            return found
        def done(result):
            if turn == self.looked:              # a later question may have been answered first
                self.faces = result if isinstance(result, dict) else {}
                self.changed(0)
        self.later(work, done)

    def offer(self, path):
        def done(result):
            if isinstance(result, pax.Problems):
                more = len(result.found)-1
                self.say(f"“{pax.clean(path.name,60)}” can't be installed. {result.found[0]}"+(f" And {more} more." if more else ""))
            elif isinstance(result, Exception):
                self.say(f"“{pax.clean(path.name,60)}” can't be read.")
            else:
                self.ticket = secrets.token_hex(12), result, time.monotonic()+300
            self.changed(0)
        self.later(lambda: pax.read(path, self.pacific), done)

    def cancel(self):
        self.ticket = None

    def confirm(self, nonce):
        """Only for the very files that were shown."""
        ticket, self.ticket = self.ticket, None
        if not ticket or not secrets.compare_digest(ticket[0], nonce):
            raise ValueError("This question is no longer valid. Open the extension again.")
        extension = ticket[1]
        self.stop(extension.identifier)
        self.store.install(extension)
        self.crashes.pop(extension.identifier, None)
        audit("extension_installed")
        self.start(extension.identifier)
        self.look()

    def turn_on(self, identifier):
        self.store.items[identifier].update(On=True, Note="")
        self.crashes.pop(identifier, None)
        self.save_at = time.monotonic()
        self.start(identifier)

    def turn_off(self, identifier):
        self.store.items[identifier]["On"] = False
        self.save_at = time.monotonic()
        self.ended.pop(identifier, None)
        self.stop(identifier)

    def set(self, identifier, key, text):
        extension = self.store.known(identifier)
        setting = next(s for s in extension.settings if s.key == key) if extension else None
        if not setting:
            raise ValueError("This setting can't be changed now.")
        item = self.store.items[identifier]
        value = setting.parse(text)
        if extension.values(item["Settings"])[key] == value:
            return
        item["Settings"][key] = value
        self.save_at = self.save_at or time.monotonic()+1
        if identifier in self.running:
            self.send(self.running[identifier], {"event": "settings", "value": extension.values(item["Settings"])})

    def choose(self, identifier, verb, key):
        extension, item = self.store.known(identifier), self.store.items[identifier]
        permission = extension and extension.permission("Folders")
        if verb == "add":
            if not permission or key not in self.store.places(permission.write) or len(item["Folders"]) >= 4:
                raise ValueError("This folder can't be chosen.")
            item["Folders"] = [*dict.fromkeys([*item["Folders"], key])]
        else:
            item["Folders"] = [k for k in item["Folders"] if k != key]
        self.keep()
        if identifier in self.running:                # the sandbox can't be changed while it runs
            self.stop(identifier)
            self.start(identifier)

    def restore(self, identifier):
        on = self.store.items[identifier]["On"]
        self.stop(identifier)
        self.store.swap(identifier)
        self.crashes.pop(identifier, None)
        self.ended.pop(identifier, None)
        if on:
            self.start(identifier)

    def remove(self, identifier):
        self.store.items[identifier]
        self.stop(identifier)
        self.store.remove(identifier)
        self.ended.pop(identifier, None)
        audit("extension_removed")
        self.look()

    def press(self, identifier, number):
        runner = self.running.get(identifier)
        if runner and runner.menu and number.isdecimal() and int(number) < len(runner.menu[2]):
            self.send(runner, {"event": "button", "value": runner.menu[2][int(number)]})

    # -------------------------------------------------------------- what the desktop reads

    def changed(self, soon=0.5):
        """Several changes in a short time are shown together, so an extension can't keep the desktop busy."""
        when = max(time.monotonic(), self.last+soon)
        self.write_at = min(self.write_at, when) if self.write_at else when

    def rows(self):
        yield "state", self.state, self.trouble
        yield "say", *self.said
        for identifier, item in sorted(self.store.items.items(), key=lambda pair: pair[1]["Versions"][pair[1]["Current"]]["Name"].lower()):
            extension, runner = self.store.known(identifier), self.running.get(identifier)
            now, before = item["Versions"][item["Current"]], item["Versions"].get(item["Previous"])
            state = "running" if runner else "waiting" if identifier in self.again else "off"
            use = (f"{runner.box.load*100:.0f}", str(runner.box.memory//2**20)) if runner and self.watching else ("", "")
            yield ("extension", identifier, now["Name"], now["Version"], state, self.ended.get(identifier) or item["Note"],
                   *use, before["Version"] if before else "", "1" if extension and extension.login else "0",
                   extension.description if extension else "", extension.author if extension else "",
                   "paused" if runner and runner.box.paused else "", *looks(extension))
            if not extension:
                continue
            for permission in extension.permissions:
                yield "permission", permission.words[0], permission.reason
            values = extension.values(item["Settings"])
            for s in extension.settings:
                value = values[s.key]
                yield ("setting", s.key, s.kind, s.title, ("1" if value else "0") if s.kind == "Switch" else value,
                       s.low, s.high, s.unit, *s.choices)
            permission = extension.permission("Folders")
            if permission:
                for key, (_, label) in self.store.places(permission.write).items():
                    yield "folder", key, label, "1" if key in item["Folders"] else "0"
            if runner and runner.menu:
                yield "menu", runner.menu[0]
                for text in runner.menu[1]:
                    yield "line", text
                for text in runner.menu[2]:
                    yield "button", text
        for key, (path, label, made) in self.found.items():
            if isinstance(made, pax.Problems):
                yield "found", key, pax.clean(path.name, 60), "", label, "problem", made.found[0], *looks(None)
                continue
            item = self.store.items.get(made.identifier)
            if item and item["Current"] == made.digest:
                continue
            action = "install"
            if item:
                action = "update" if pax.number(made.version) > pax.number(item["Versions"][item["Current"]]["Version"]) else "replace"
            yield "found", key, made.name, made.version, label, action, made.description, *looks(made)
        if self.ticket:
            nonce, made, _ = self.ticket
            item = self.store.items.get(made.identifier)
            old = item["Versions"][item["Current"]] if item else None
            yield ("ask", nonce, made.name, made.version, old["Version"] if old else "", "1" if made.login else "0",
                   made.author, made.description, *looks(made))
            for permission in made.permissions:
                new = bool(old) and not permission.grants <= set(old["Allowed"])
                yield "grant", *permission.words, permission.reason, "1" if new else "0"
        for path, face in self.faces.items():
            yield "file", path, *face
        for number, title, text in self.notices:
            yield "notice", number, title, text

    def text(self):
        return "".join(line(row)+"\n" for row in self.rows())

    def write(self):
        self.write_at, self.last = 0, time.monotonic()
        text = self.text()
        if text == self.written:
            return
        try:
            (self.folder/"next").write_text(text, encoding="utf-8")
            os.replace(self.folder/"next", self.folder/"status")
            self.written = text
        except OSError:
            audit("service_failed")


@contextmanager
def channel(command):
    """The folder that the desktop sees, and the thread that all extensions belong to."""
    with tempfile.TemporaryDirectory(prefix="pacific-extensions-") as name:
        folder = Path(name)
        os.mkfifo(folder/"request", mode=0o600)
        fd = os.open(folder/"request", os.O_RDWR|os.O_NONBLOCK|os.O_CLOEXEC)
        stopping = threading.Event()
        service = Service(folder)
        service.selector.register(fd, selectors.EVENT_READ, "request")
        def run():
            try:
                service.open()
                while not stopping.is_set():
                    service.step()
            except Exception:
                audit("service_failed")
                try:
                    (folder/"next").write_text("state\terror\tThe extensions have stopped. They work again after the next login.\n")
                    os.replace(folder/"next", folder/"status")
                except OSError:
                    pass
            finally:
                service.close()
        worker = threading.Thread(target=run, daemon=True)
        index = command.index("--")
        command[index:index] = ["--ro-bind", name, "/run/extensions"]
        worker.start()
        try:
            yield
        finally:
            stopping.set()
            try:
                os.write(fd, b"\n")
            except BlockingIOError:
                pass
            worker.join(8)
            os.close(fd)
