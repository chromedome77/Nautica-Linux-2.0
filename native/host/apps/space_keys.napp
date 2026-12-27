"""Between an app in its space and the session bus: of the saved passwords it only sees those that it stored itself.

The Secret Service gives every program all passwords once the keyring is open. So this stands in front of xdg-dbus-proxy, which decides
about everything else, and reads the calls that go to the keyring:

* A search has to name the app itself, the way browsers do (“application: chromium”). A search that doesn't gets a mark of the space added,
  and so does a new password. What was found or made this way is the app's own, and it may read and delete only that.
* No collections are made, renamed, locked or deleted, and no password changes its attributes.

Everything else passes unread. A connection that breaks the rules of the protocol ends."""
import os
from pathlib import Path
import re
import socket
import struct
import threading

from gi.repository import Gio, GLib

NAME, ROOT = "org.freedesktop.secrets", "/org/freedesktop/secrets"
SERVICE, COLLECTION, ITEM = (f"org.freedesktop.Secret.{k}" for k in ("Service", "Collection", "Item"))
PROPERTIES = "org.freedesktop.DBus.Properties"
MARK = "local.pacific.space"
CALL, RETURN, ERROR = 1, 2, 3
CAPABLE = Gio.DBusCapabilityFlags.UNIX_FD_PASSING
MOST, TALK = 128*1024*1024, 16384       # bytes of one message, and of what comes before the first


class Broken(Exception):
    pass


def plain(text):
    return re.sub(r"[^a-z0-9]", "", text.casefold())


def length(head):
    """The size of the message that begins with these 16 bytes."""
    if head[:1] not in (b"l", b"B"):
        raise Broken
    body, _, fields = struct.unpack(("<" if head[:1] == b"l" else ">")+"III", head[4:16])
    size = 16+(fields+7 & ~7)+body
    if size > MOST or fields > MOST:
        raise Broken
    return size


def header(blob):
    return blob[:16+struct.unpack(("<" if blob[:1] == b"l" else ">")+"I", blob[12:16])[0]]


def read(blob):
    try:
        return Gio.DBusMessage.new_from_blob(blob, CAPABLE)
    except GLib.Error:
        raise Broken from None


class Keys:
    """What one app may do with the keyring. Shared by all its connections, as a browser has several."""
    def __init__(self, launcher, names, schemas=(), owner=None):
        self.launcher, self.names, self.schemas = launcher, frozenset(names), frozenset(schemas)
        self.mine, self.owners, self.ask = set(), set(), owner or self.owner

    @staticmethod
    def owner():
        bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        return bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "GetNameOwner", GLib.Variant("(s)", (NAME,)),
                             None, Gio.DBusCallFlags.NONE, 3000, None).unpack()[0]

    def keyring(self, sender):
        """Whether an answer comes from the keyring. A name with a colon never comes back, so one look is enough."""
        if sender not in self.owners:
            try:
                self.owners.add(self.ask())
            except GLib.Error:
                return False
        return bool(sender) and sender in self.owners

    def known(self, key, value):
        """Whether an attribute names this app."""
        if key == "application":
            return plain(value) in self.names
        return key == "xdg:schema" and (value in self.schemas or
                                        self.launcher.count(".") > 1 and (value == self.launcher or value.startswith(self.launcher+".")))

    def claim(self, attributes):
        found = {k: v for k, v in attributes.items() if k != MARK}
        return found if any(self.known(k, v) for k, v in found.items()) else {**found, MARK: self.launcher}

    def call(self, message):
        """The call as it goes on, and what its answer brings: “items”, “item” or nothing. None refuses it."""
        path, face, verb, body = message.get_path(), message.get_interface(), message.get_member(), message.get_body()
        parts = path.removeprefix(ROOT).strip("/").split("/")
        place = ("service" if path == ROOT else "collection" if len(parts) == 2 and parts[0] in ("collection", "aliases") else
                 "item" if len(parts) == 3 and parts[0] == "collection" else parts[0] if len(parts) == 2 and parts[0] in ("session", "prompt") else "")
        kind = body.get_type_string() if body else "()"
        if not place or (place == "item" and path not in self.mine):
            return None
        if face in ("org.freedesktop.DBus.Introspectable", "org.freedesktop.DBus.Peer"):
            return message, ""
        if face == PROPERTIES:
            return (message, "") if verb in ("Get", "GetAll") or (verb == "Set" and place == "item" and kind == "(ssv)" and body.unpack()[1] == "Label") else None
        if place == "service" and face == SERVICE:
            if verb in ("OpenSession", "ReadAlias"):
                return message, ""
            if verb == "Unlock" and kind == "(ao)":
                return (message, "") if all(o in self.mine or o.startswith(ROOT+"/") and o.count("/") == 5 for o in body.unpack()[0]) else None
            if verb == "GetSecrets" and kind == "(aoo)":
                return (message, "") if set(body.unpack()[0]) <= self.mine else None
        if verb == "SearchItems" and kind == "(a{ss})" and (place, face) in (("service", SERVICE), ("collection", COLLECTION)):
            message.set_body(GLib.Variant("(a{ss})", (self.claim(body.unpack()[0]),)))
            return message, "items"
        if verb == "CreateItem" and kind == "(a{sv}(oayays)b)" and (place, face) == ("collection", COLLECTION):
            told = body.get_child_value(0)
            words = {told.get_child_value(i).get_child_value(0).get_string(): told.get_child_value(i).get_child_value(1).get_variant()
                     for i in range(told.n_children())}
            given = words.get(ITEM+".Attributes", GLib.Variant("a{ss}", {}))
            if given.get_type_string() != "a{ss}" or set(words)-{ITEM+".Attributes", ITEM+".Label", ITEM+".Type"}:
                return None
            words[ITEM+".Attributes"] = GLib.Variant("a{ss}", self.claim(given.unpack()))
            message.set_body(GLib.Variant.new_tuple(GLib.Variant("a{sv}", words), body.get_child_value(1), body.get_child_value(2)))
            return message, "item"
        if place == "item" and face == ITEM and verb in ("GetSecret", "SetSecret", "Delete"):
            if verb == "Delete":
                self.mine.discard(path)         # a later password may get the same number
            return message, ""
        if (place, face, verb) in (("session", "org.freedesktop.Secret.Session", "Close"), ("prompt", "org.freedesktop.Secret.Prompt", "Prompt"),
                                   ("prompt", "org.freedesktop.Secret.Prompt", "Dismiss")):
            return message, ""
        return None

    def learn(self, what, message):
        """The answer to a search or a new password: these are the app's own from now on."""
        body = message.get_body()
        kind = body.get_type_string() if body else ""
        if not self.keyring(message.get_sender()):
            return
        if what == "items" and kind in ("(aoao)", "(ao)"):
            self.mine.update(*body.unpack())
        elif what == "item" and kind == "(oo)" and body.unpack()[0] != "/":
            self.mine.add(body.unpack()[0])


class Connection:
    """One connection of the app, and ours to xdg-dbus-proxy."""
    def __init__(self, app, bus, keys):
        self.app, self.bus, self.keys = app, bus, keys
        self.pending, self.lock, self.writing = {}, threading.Lock(), threading.Lock()
        self.begun, self.told, self.heard, self.number = False, 0, 0, 0x70000000

    def run(self):
        threads = [threading.Thread(target=self.guard, args=(work,), daemon=True) for work in (self.outgoing, self.incoming)]
        for thread in threads:
            thread.start()

    def guard(self, work):
        try:
            work()
        except (OSError, Broken, ValueError, GLib.Error):
            pass
        finally:
            for end in (self.app, self.bus):
                try:
                    end.shutdown(socket.SHUT_RDWR)
                except OSError:
                    pass

    def messages(self, source, talk):
        """Whole messages with their files. “talk” takes what comes before the first one, and says how much of it that is."""
        data, files = bytearray(), []
        try:
            while True:
                chunk, new, _, _ = socket.recv_fds(source, 1 << 18, 253)
                files += new
                if not chunk:
                    return
                data += chunk
                while used := talk(data):
                    del data[:used]
                while self.ready(talk) and len(data) >= 16 and len(data) >= (size := length(bytes(data[:16]))):
                    blob = bytes(data[:size])
                    del data[:size]
                    count = read(blob).get_num_unix_fds() if files else 0
                    if count > len(files):
                        raise Broken
                    mine, files = files[:count], files[count:]
                    try:
                        yield blob, mine
                    finally:
                        for fd in mine:
                            os.close(fd)
        finally:
            for fd in files:
                os.close(fd)

    def ready(self, talk):
        return self.begun and (talk == self.ask or self.heard == self.told)

    def ask(self, data):
        """The app introduces itself, line by line, until BEGIN. Each line but that gets one line as an answer."""
        if self.begun:
            return 0
        line, end, _ = bytes(data[:TALK]).partition(b"\r\n")
        if not end:
            if len(data) >= TALK:
                raise Broken
            return 0
        if line.lstrip(b"\0").split(b" ")[0] == b"BEGIN":
            self.begun = True
        else:
            self.told += 1
        self.bus.sendall(line+end)
        return len(line)+2

    def answer(self, data):
        if self.begun and self.heard == self.told:
            return 0
        line, end, _ = bytes(data[:TALK]).partition(b"\r\n")
        if not end:
            if len(data) >= TALK:
                raise Broken
            return 0
        self.heard += 1
        self.app.sendall(line+end)
        return len(line)+2

    @staticmethod
    def pass_on(target, blob, files):
        sent = socket.send_fds(target, [blob], files) if files else 0
        target.sendall(memoryview(blob)[sent:])

    def outgoing(self):
        for blob, files in self.messages(self.app, self.ask):
            if blob[1] == CALL:
                message = read(blob)
                serial = message.get_serial()
                with self.lock:
                    if serial in self.pending:
                        raise Broken
                ours = (message.get_path() or "").startswith(ROOT)
                if ours or message.get_destination() == NAME or ROOT.encode() in header(blob):
                    allowed = self.keys.call(message) if ours and not files else None
                    if not allowed:
                        self.refuse(message)
                        continue
                    message, what = allowed
                    if what:
                        with self.lock:
                            self.pending[serial] = what
                    blob = message.to_blob(CAPABLE)
            self.pass_on(self.bus, blob, files)

    def refuse(self, message):
        if message.get_flags() & Gio.DBusMessageFlags.NO_REPLY_EXPECTED:
            return
        self.number += 1
        error = Gio.DBusMessage.new_method_error_literal(message, "org.freedesktop.DBus.Error.AccessDenied", "This app only reaches its own passwords.")
        error.set_sender(message.get_destination())
        error.set_serial(self.number)
        with self.writing:
            self.app.sendall(error.to_blob(CAPABLE))

    def incoming(self):
        for blob, files in self.messages(self.bus, self.answer):
            if blob[1] in (RETURN, ERROR) and self.pending:
                message = read(blob)
                with self.lock:
                    what = self.pending.pop(message.get_reply_serial(), None)
                if what and blob[1] == RETURN:
                    self.keys.learn(what, message)      # before the app hears of it
            with self.writing:
                self.pass_on(self.app, blob, files)


def serve(path, behind, keys):
    """Listens at “path” for the app, and speaks to the bus at “behind”."""
    listener = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM | socket.SOCK_CLOEXEC)
    listener.bind(str(path))
    Path(path).chmod(0o600)
    listener.listen(32)

    def accept():
        while True:
            try:
                app, _ = listener.accept()
            except OSError:
                return
            bus = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM | socket.SOCK_CLOEXEC)
            try:
                bus.connect(str(behind))
            except OSError:
                app.close()
                continue
            Connection(app, bus, keys).run()
    threading.Thread(target=accept, daemon=True).start()
    return listener
