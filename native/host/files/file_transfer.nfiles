"""Finder exports. Paths stay relative until a Wayland recipient asks for a representation."""
from contextlib import ExitStack
import os
from pathlib import Path
import select
import socket
import subprocess
import tempfile
import time
import threading
from urllib.parse import unquote, urlsplit

from gi.repository import Gio, GLib
from host.files.variants_service import Place, Problem, OWN, LEVELS

MAX_FILES = 500
PORTAL = "application/vnd.portal.filetransfer"
DOCUMENTS = "org.freedesktop.portal.Documents"
FACE = "org.freedesktop.portal.FileTransfer"
PATH = "/org/freedesktop/portal/documents"
V = GLib.Variant


class Exports:
    def __init__(self, root, sharing):
        self.own = Place(root, OWN, (0o600, 0o700), LEVELS)
        self.sharing, self.bus, self.listener = sharing, None, None
        self.lock = threading.Lock()
        self.pending = {}
        self.proxy = ExitStack()
        self.closed = False

    def item(self, name):
        key = name.removeprefix("Pacific-Hybrid/")
        place = self.own
        if key != name:
            if not self.sharing:
                raise ValueError
            self.sharing.shared()
            place = self.sharing.other
        if not key:
            raise ValueError
        try:
            fd = place.open(key)
        except NotADirectoryError:
            fd = place.file(key)[0]
        return place.root/key, fd

    def offer(self, names, portal, originals=None):
        if not names or len(names) > MAX_FILES or len(set(names)) != len(names):
            raise ValueError
        with ExitStack() as stack:
            paths, fds = [], []
            for name in names:
                path, fd = self.item(name)
                stack.callback(os.close, fd)
                if originals is not None and not os.path.samestat(originals[len(paths)], os.fstat(fd)):
                    raise ValueError("changed")
                paths.append(path)
                fds.append(fd)
            if portal:
                return self.register(fds)
            return "".join(p.as_uri()+"\r\n" for p in paths).encode()

    def arrive(self, uris):
        """The names in Native of files that another program drags here. One that isn't within reach refuses them all."""
        names = []
        for line in uris.splitlines():
            if not line or line[0] == "#":
                continue
            url = urlsplit(line)
            if url.scheme != "file" or url.netloc not in ("", "localhost"):
                raise ValueError
            path = Path(unquote(url.path, errors="strict"))
            if path.is_relative_to(self.own.root):
                name = str(path.relative_to(self.own.root))
            elif self.sharing:
                self.sharing.shared()
                name = "Pacific-Hybrid/"+str(path.relative_to(self.sharing.other.root))
            else:
                raise ValueError
            os.close(self.item(name)[1])
            if any(ord(c)<32 for c in name):
                raise ValueError
            names.append(name)
        if not names or len(names) > MAX_FILES:
            raise ValueError
        return "\t".join(names).encode()

    def connection(self):
        with self.lock:
            if self.closed:
                raise ValueError
            if not self.bus or self.bus.is_closed():
                self.proxy.close()
                address = ("unix:path=/run/user/"+str(os.getuid())+"/bus" if os.getenv("PACIFIC_NATIVE_SEAT") == "1"
                           else Gio.dbus_address_get_for_bus_sync(Gio.BusType.SESSION, None))
                # The document portal identifies the caller via /proc/PID/root.
                # Keep the supervisor non-dumpable. Only the host proxy needs to
                # be identifiable, and it only handles outbound file transfers.
                with ExitStack() as stack:
                    folder = stack.enter_context(tempfile.TemporaryDirectory(dir=os.environ.get("XDG_RUNTIME_DIR")))
                    path = folder+"/files"
                    rules = [f"--call={DOCUMENTS}={FACE}.{method}@{PATH}"
                             for method in ("StartTransfer","AddFiles","StopTransfer")]
                    proxy = stack.enter_context(subprocess.Popen(
                        ["/usr/bin/xdg-dbus-proxy","--fd=1",address,path,"--filter",*rules],
                        stdin=subprocess.DEVNULL,stdout=subprocess.PIPE))
                    stack.callback(proxy.terminate)
                    if not select.select([proxy.stdout],[],[],3)[0] or not proxy.stdout.read(1):
                        raise OSError("File transfer proxy unavailable")
                    flags = Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION
                    self.bus = Gio.DBusConnection.new_for_address_sync("unix:path="+path, flags, None, None)
                    self.proxy = stack.pop_all()
            return self.bus

    def register(self, fds):
        bus = self.connection()
        def call(method, args, handles=None):
            return bus.call_with_unix_fd_list_sync(DOCUMENTS, PATH, FACE, method, args, None,
                                                   Gio.DBusCallFlags.NONE, 3000, handles, None)[0].unpack()
        key, = call("StartTransfer", V("(a{sv})", ({"writable":V("b",False), "autostop":V("b",True)},)))
        def stop():
            try:
                call("StopTransfer", V("(s)", (key,)))
            except GLib.Error:
                pass    # already consumed, or the session ended
        try:
            for i in range(0, len(fds), 16):
                handles = Gio.UnixFDList.new()
                indices = [handles.append(fd) for fd in fds[i:i+16]]
                call("AddFiles", V("(saha{sv})", (key, indices, {})), handles)
        except Exception:
            stop()
            raise
        # A recipient may ask for the key and then abandon the drop.
        with self.lock:
            self.pending[key] = (time.monotonic()+60,stop)
        return key.encode()

    def expire(self):
        with self.lock:
            now = time.monotonic()
            stale = []
            while self.pending:
                key = next(iter(self.pending))
                if self.pending[key][0]>now and len(self.pending)<=64:
                    break
                stale.append(self.pending.pop(key)[1])
        for stop in stale:
            stop()

    def open(self, folder):
        self.listener = socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET)
        try:
            self.listener.bind(str(folder/"drag"))
        except OSError:
            self.listener.close()
            return    # an unavailable transport must not take the clipboard down too
        self.listener.listen(8)
        self.listener.settimeout(.5)
        threading.Thread(target=self.serve, daemon=True).start()

    def serve(self):
        while True:
            self.expire()
            try:
                client, _ = self.listener.accept()
            except TimeoutError:
                continue
            except OSError:
                return
            try:
                with client:
                    client.settimeout(1)
                    packet = client.recv(4097)
                    if packet[:1] not in (b"p", b"u", b"i") or len(packet)>4096:
                        continue
                    text = packet[1:].decode()
                    result = self.arrive(text) if packet[0]==ord("i") else self.offer(text.split("\t"), packet[0]==ord("p"))
                    if len(result)<=65536:
                        client.sendall(result)
            except (OSError, Problem, ValueError, GLib.Error):
                pass

    def close(self):
        if self.listener:
            self.listener.close()
        with self.lock:
            self.closed = True
            self.pending.clear()
            try:
                if self.bus and not self.bus.is_closed():
                    self.bus.close_sync(None)
            finally:
                self.proxy.close()
