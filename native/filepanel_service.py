"""Native Finder's FileChooser backend. One isolated Swift sheet and one private channel per request.

The sheet receives names and row numbers, never host paths or a session bus. Only checked rows
from the current listing can be exported. The XDG frontend owns sandbox document grants.
"""
from contextlib import contextmanager
import fnmatch
import json
import os
from pathlib import Path
import secrets
import plistlib
import pwd
import subprocess
import tempfile
import threading
import time

from gi.repository import Gio, GLib
from isolation import HERE, MOUNT, NATIVE, display, namespace
from variants_service import Place, Problem, FOLDER, valid, plain, OWN, PICTURES, TEXTS, TEXT, PICTURE

BUS = "org.freedesktop.impl.portal.desktop.pacificnative"
PATH = "/org/freedesktop/portal/desktop"
FACE = "org.freedesktop.impl.portal.FileChooser"
METHODS = ("OpenFile", "SaveFile", "SaveFiles")
ARGS = ''.join(f'<arg type="{t}" direction="in"/>' for t in ("o","s","s","s","a{sv}"))
OUT = '<arg type="u" direction="out"/><arg type="a{sv}" direction="out"/>'
XML = f'''<node><interface name="{FACE}">{''.join(f'<method name="{m}">{ARGS}{OUT}</method>' for m in METHODS)}</interface>
<interface name="org.freedesktop.impl.portal.Request"><method name="Close"/></interface></node>'''
V = GLib.Variant
HYBRID, ROOT, RECENT = "Pacific-Hybrid", "Pacific", "Recents"


def words(label):
    return label.replace("__","\0").replace("_","").replace("\0","_")[:256]


def decode(data):
    return bytes(data).removesuffix(b"\0").decode()


def fits(name, rules):
    if not rules:
        return True
    mime = None
    for kind, pattern in rules:
        if pattern in ("*", "*.*", "*/*"):
            return True
        if kind == 0 and fnmatch.fnmatchcase(name.lower(), pattern.lower()):
            return True
        if kind == 1:
            mime = mime or Gio.content_type_guess(name, None)[0]
            if Gio.content_type_is_a(mime, pattern):
                return True
    return False


def drives():
    media = Path("/run/media")/pwd.getpwuid(os.getuid()).pw_name
    try:
        if media.resolve() == media:
            return [p for p in media.iterdir() if valid(p.name) and not p.is_symlink() and p.is_mount()][:32]
    except OSError:
        pass
    return []


def preference(root, domain):
    fd = parent = None
    try:
        parent = os.open(root/"Preferences", FOLDER)
        fd = os.open(f"org.pacific.{domain}.plist", os.O_RDONLY|os.O_NONBLOCK|os.O_NOFOLLOW, dir_fd=parent)
        info = os.fstat(fd)
        if plain(info) and info.st_size <= 524288:
            value = plistlib.loads(os.read(fd, info.st_size))
            # Match PacificPreferences.Envelope, including its schema version.
            if isinstance(value, dict) and value.get("version")==1 and isinstance(value.get("values"),dict):
                return value["values"]
    except (OSError,ValueError,plistlib.InvalidFileException):
        pass
    finally:
        if fd is not None:
            os.close(fd)
        if parent is not None:
            os.close(parent)
    return {}


def pdf_preview(data):
    # Untrusted PDFs go to a separate decoder with no display, network, home or bus.
    command = ["/usr/bin/bwrap","--unshare-all","--die-with-parent","--new-session","--cap-drop","ALL",
               "--clearenv","--setenv","HOME","/tmp","--setenv","LANG","C.UTF-8","--tmpfs","/tmp","--dev","/dev",
               "--ro-bind","/usr","/usr","--symlink","usr/lib","/lib","--symlink","usr/lib","/lib64",
               "--ro-bind","/etc/fonts","/etc/fonts","--ro-bind-try","/var/cache/fontconfig","/var/cache/fontconfig",
               "--chdir","/tmp","--","/usr/bin/prlimit","--cpu=3","--as=536870912","--",
               "/usr/bin/pdftoppm","-scale-to","1536","-singlefile","-png","-"]
    try:
        result = subprocess.run(command,input=data,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,timeout=5)
        if not result.returncode and result.stdout.startswith(b"\x89PNG\r\n\x1a\n"):
            return result.stdout
    except (OSError,subprocess.TimeoutExpired):
        pass


class Panel:
    def __init__(self, sharing, method, title, options):
        self.sharing, self.method = sharing, method
        self.save, self.batch = method == "SaveFile", method == "SaveFiles"
        self.folder = self.batch or not self.save and bool(options.get("directory"))
        self.multiple = method == "OpenFile" and bool(options.get("multiple"))
        extension = options.get("pacific_extension","")
        self.extension = extension if isinstance(extension,str) and valid(extension) else ""
        self.files = [decode(n) for n in options.get("files",())] if self.batch else []
        if self.batch and (not 0 < len(self.files) <= 1000 or not all(map(valid,self.files))):
            raise ValueError
        self.filters = [] if self.folder else list(options.get("filters",()))
        first = options.get("current_filter") if not self.folder else None
        if first and first not in self.filters:
            self.filters.append(first)
        self.format = self.filters.index(first) if first else 0
        if len(self.filters)>128 or sum(len(r) for _,r in self.filters)>2048:
            raise ValueError
        self.choices, controls = [], []
        for key, label, choices, initial in options.get("choices",()):
            choices = choices or [("false","Off"),("true","On")]
            keys = [k for k,_ in choices]
            self.choices.append((key,keys))
            controls.append(dict(label=words(label),values=[words(v) for _,v in choices],
                                 selected=keys.index(initial) if initial in keys else 0))
        if len(controls)>32:
            raise ValueError
        root = sharing.own.root
        self.disks = {"External/"+p.name:p for p in drives()}
        self.recent = not preference(root,"privacy").get("hideRecents")
        appearance = preference(root,"appearance")
        location, name = "Documents", options.get("current_name","Untitled")
        current = decode(options.get("current_file",b"")) if self.save else ""
        folder = decode(options.get("current_folder",b""))
        if current:
            folder, name = os.path.split(current)
        if folder:
            for prefix, place in [("",root),(HYBRID,sharing.other.root),*self.disks.items()]:
                if Path(folder).is_relative_to(place):
                    path = "/".join(filter(None,[prefix,*Path(folder).relative_to(place).parts]))
                    try:
                        source, inner = self.resolve(path)
                        os.close(source.open(inner))
                        location = path or ROOT
                    except (Problem,OSError):
                        pass
                    break
        self.locations = [ROOT]+([HYBRID] if sharing.there and sharing.mode!="off" else [])+list(self.disks)
        favorites = preference(root,"finder").get("sidebarItems")
        if isinstance(favorites,list):
            favorites = [s for s in favorites[:64] if isinstance(s,str)]
        else:
            favorites = None
        self.config = dict(title=title[:128] or ("Save" if self.save or self.batch else "Choose a Folder" if self.folder else "Choose Files"),
                           mode="save" if self.save else "folder" if self.folder else "open",multiple=self.multiple,
                           button=words(options.get("accept_label","")) or ("Save" if self.save or self.batch else "Open"),
                           location=location,name=name if valid(name) else "Untitled",locations=self.locations,
                           recent=self.recent,favorites=favorites,formats=[n[:128] or "Supported Files" for n,_ in self.filters],
                           format=self.format,choices=controls,dark=bool(appearance.get("dark",True)),accent=appearance.get("accent","blue"))
        self.rows, self.location, self.replacement = [], "", None

    def resolve(self, path, write=False):
        top, _, rest = path.partition("/")
        if top == HYBRID:
            self.sharing.shared()
            if write and self.sharing.mode != "write":
                raise Problem("Pacific-Hybrid is read-only.")
            return self.sharing.other, rest
        if top == "External":
            name = rest.split("/",1)[0]
            disk = self.disks.get("External/"+name)
            if not disk or disk not in drives():
                raise Problem("The drive is no longer available.")
            return Place(disk.parent,(name,),(0o666,0o777)), rest
        if path == ROOT:
            return self.sharing.own, ""
        if top not in OWN:
            raise Problem("This location isn’t shared.")
        return self.sharing.own, path

    def listing(self, path):
        if path == RECENT and self.recent:
            rows, queue = [], list(OWN)
            for _ in range(160):
                if not queue or len(rows)>=4000:
                    break
                here = queue.pop(0)
                try:
                    entries = self.sharing.own.list(here)[0]
                except (OSError,Problem):
                    continue
                for folder,name,size,modified in entries:
                    if folder:
                        if len(queue)<160:
                            queue.append(here+"/"+name)
                    else:
                        rows.append((modified,here+"/"+name,size))
            return [(False,key,size) for _,key,size in sorted(rows,reverse=True)[:500]],False,0
        place, inner = self.resolve(path)
        rows, more = place.list(inner)
        target = bool(inner) and (self.method=="OpenFile" or place is not self.sharing.other or self.sharing.mode=="write")
        return [(folder,name if path==ROOT else path+"/"+name,size) for folder,name,size,_ in rows], target, more

    def show(self, location, index):
        if index not in range(max(1,len(self.filters))):
            raise ValueError
        self.location, self.format, self.rows, self.replacement = location,index,[],None
        data, target, note = [],False,""
        try:
            data, target, more = self.listing(location)
            if more:
                note = f"{more} or more items not shown"
            elif not target and location.startswith(HYBRID) and self.method!="OpenFile":
                note = "Choose a writable folder."
        except (OSError,Problem):
            note = "This location is unavailable."
        rules = self.filters[index][1] if self.filters else []
        for folder,key,size in data:
            enabled = folder or not self.folder and fits(Path(key).name,rules)
            self.rows.append(dict(path=key,folder=folder,enabled=enabled,bytes=size))
        return dict(rows=self.rows,destination=target,note=note)

    def checked(self, key, folder, write=False):
        place, inner = self.resolve(key,write)
        if not inner:
            raise ValueError
        fd = place.open(inner) if folder else place.file(inner)[0]
        try:
            if write and not os.access(f"/proc/self/fd/{fd}",os.W_OK):
                raise PermissionError
        finally:
            os.close(fd)
        return place.root/inner

    def preview(self, index, directory):
        if not 0<=index<len(self.rows):
            raise ValueError
        row = self.rows[index]
        if row["folder"] or not row["enabled"]:
            raise ValueError
        key = row["path"]
        place, inner = self.resolve(key)
        ext = Path(key).suffix.lower()
        limit = TEXT if ext in TEXTS else PICTURE if ext in PICTURES or ext==".pdf" else 0
        if not limit:
            return dict(note="No preview available")
        fd, info = place.file(inner)
        with os.fdopen(fd,"rb") as source:
            if info.st_size>limit or len(data:=source.read(limit+1))>limit:
                return dict(note="Too large to preview")
        if ext in TEXTS:
            return dict(text=data.decode("utf-8","replace"))
        if ext==".pdf":
            data,ext = pdf_preview(data),".png"
            if not data:
                return dict(note="No PDF preview available")
        name = f"preview-{secrets.token_hex(8)}{ext}"
        for old in directory.glob("preview-*"):
            old.unlink()
        (directory/name).write_bytes(data)
        return dict(image=name)

    def answer(self, indices, name, replace, choices):
        if len(choices)!=len(self.choices) or not all(0<=i<len(keys) for i,(_,keys) in zip(choices,self.choices)):
            raise ValueError
        if len(indices)!=len(set(indices)) or len(indices)> (2000 if self.multiple else 1):
            raise ValueError
        picked = []
        for i in indices:
            if not 0<=i<len(self.rows):
                raise ValueError
            row = self.rows[i]
            if not row["enabled"] or row["folder"]!=self.folder:
                raise ValueError
            picked.append(row["path"])
        if self.save:
            if picked or not valid(name):
                raise ValueError
            if self.extension and not Path(name).suffix:
                name += "."+self.extension
                if not valid(name):
                    raise ValueError
            folder = self.checked(self.location,True,True)
            target = folder/name
            try:
                info = target.lstat()
            except FileNotFoundError:
                pass
            else:
                if not plain(info):
                    raise PermissionError
                stamp = (target, info.st_dev, info.st_ino, info.st_ctime_ns)
                if not replace or self.replacement!=stamp:
                    self.replacement = stamp
                    return dict(replace=name)
                self.checked(self.location+"/"+name,False,True)
            paths = [target]
        else:
            if self.folder and not picked:
                picked = [self.location]
            if not picked:
                raise ValueError
            paths = [self.checked(key,self.folder,self.batch) for key in picked]
            if self.batch:
                folder, paths, used = paths[0], [], set()
                for name in self.files:
                    path, n = folder/name, 1
                    stem,ext = os.path.splitext(name)
                    while path in used or os.path.lexists(path):
                        path = folder/f"{stem} ({n}){ext}"
                        n += 1
                        if n>10000 or not valid(path.name):
                            raise ValueError
                    paths.append(path)
                    used.add(path)
        results = {"uris":V("as",[p.as_uri() for p in paths])}
        if self.method=="OpenFile":
            results["writable"] = V("b",False)
        if self.filters:
            results["current_filter"] = V("(sa(us))",self.filters[self.format])
        if choices:
            results["choices"] = V("a(ss)",[(k,keys[i]) for i,(k,keys) in zip(choices,self.choices)])
        return results

def command(directory, parent, modal):
    binaries = HERE if (HERE/"PacificNative").is_file() else HERE.parent/"Packages/native-build"
    env = dict(NATIVE, LIBGL_ALWAYS_SOFTWARE="1", __EGL_VENDOR_LIBRARY_FILENAMES="/usr/share/glvnd/egl_vendor.d/50_mesa.json",
               PACIFIC_PANEL_PARENT=parent[8:] if parent.startswith("wayland:") and len(parent)<1024 else "",
               PACIFIC_PANEL_MODAL=str(int(modal)))
    args = namespace(env,display(),guest=False)
    args[args.index("--chdir")+1]=MOUNT
    for name in ("PacificNative","icons"):
        args += ["--ro-bind",str(binaries/name),MOUNT+"/"+name]
    return args+["--ro-bind",str(directory),"/run/filepanel","--",MOUNT+"/PacificNative","--file-panel"]


def snapshot(directory, data):
    (directory/"next").write_text(json.dumps(data,ensure_ascii=False))
    os.replace(directory/"next",directory/"status")


class Request:
    def __init__(self, service, call, method, arguments):
        self.service, self.call, self.method = service,call,method
        self.handle, _, self.parent, self.title, self.options = arguments.unpack()
        self.child, self.finished = None,threading.Event()
        self.registration = service.bus.register_object(self.handle,service.node.interfaces[1],self.close,None,None)
        self.watch = Gio.bus_watch_name_on_connection(service.bus,call.get_sender(),Gio.BusNameWatcherFlags.NONE,None,lambda *_:self.end(2))
        service.live.add(self)
        threading.Thread(target=self.run,daemon=True).start()

    def close(self, bus, sender, path, face, method, args, call):
        if sender!=self.call.get_sender():
            call.return_dbus_error("org.freedesktop.DBus.Error.AccessDenied","Different request owner")
            return
        call.return_value(None)
        self.end(2)

    def end(self, code, results=None):
        if self.finished.is_set():
            return
        self.finished.set()
        self.service.live.remove(self)
        Gio.bus_unwatch_name(self.watch)
        self.service.bus.unregister_object(self.registration)
        if self.child and self.child.poll() is None:
            self.child.terminate()
        self.call.return_value(V("(ua{sv})",(code,results or {})))

    def run(self):
        response = (2,None)
        try:
            panel = Panel(self.service.sharing,self.method,self.title,self.options)
            with tempfile.TemporaryDirectory(dir="/dev/shm",prefix="pacific-panel-") as tmp:
                directory = Path(tmp)
                snapshot(directory,dict(config=panel.config,**panel.show(panel.config["location"],panel.format)))
                if self.finished.is_set():
                    return
                args = command(directory,self.parent,self.options.get("modal",True))
                with subprocess.Popen(args,stdin=subprocess.PIPE,stdout=subprocess.PIPE) as child:
                    self.child = child
                    try:
                        while not self.finished.is_set():
                            line = child.stdout.readline(32768)
                            if not line.endswith(b"\n"):
                                break
                            request = json.loads(line)
                            if request=="cancel":
                                response = (1,None)
                                break
                            try:
                                if "visit" in request:
                                    data = panel.show(request["visit"],request["format"])
                                elif "look" in request:
                                    data = panel.preview(request["look"],directory)
                                else:
                                    data = panel.answer(request["pick"],request["name"],request["replace"],request["choices"])
                                    if "uris" in data:
                                        response = (0,data)
                                        break
                            except (OSError,Problem,ValueError,IndexError):
                                data = dict(note="This selection is unavailable. Check the name or choose another location.")
                            snapshot(directory,data)
                            child.stdin.write(b"1")
                            child.stdin.flush()
                    finally:
                        if child.poll() is None:
                            child.kill()
        except (OSError,ValueError,KeyError,TypeError,Problem,GLib.Error):
            pass
        finally:
            self.service.context.invoke_full(GLib.PRIORITY_DEFAULT,lambda *_:self.end(*response))


class Service:
    def __init__(self, bus, sharing):
        self.bus, self.sharing, self.live = bus, sharing, set()
        self.node = Gio.DBusNodeInfo.new_for_xml(XML)
        self.context = GLib.MainContext.get_thread_default() or GLib.MainContext.default()
        self.registration = bus.register_object(PATH,self.node.interfaces[0],self.ask,None,None)

    def ask(self, bus, sender, path, face, method, arguments, call):
        try:
            if len(self.live)>=8 or arguments.get_size()>262144:
                raise ValueError
            Request(self,call,method,arguments)
        except (GLib.Error,ValueError,TypeError):
            call.return_value(V("(ua{sv})",(2,{})))

    def close(self):
        self.bus.unregister_object(self.registration)
        for request in list(self.live):
            request.end(2)


@contextmanager
def session(sharing):
    """Only the login seat owns this backend. A nested preview leaves its host desktop's portal alone."""
    if os.getenv("PACIFIC_NATIVE_SEAT")!="1":
        yield
        return
    with backend(sharing,"/run/user/"+str(os.getuid())):
        yield


@contextmanager
def backend(sharing,runtime):
    from isolation import stop
    address = "unix:path="+runtime+"/bus"
    context = GLib.MainContext.new()
    loop = GLib.MainLoop.new(context,False)
    context.push_thread_default()
    bus = service = frontend = worker = proxy = None
    desktop = "org.freedesktop.portal.Desktop"
    try:
        try:
            flags = Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT|Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION
            bus = Gio.DBusConnection.new_for_address_sync(address,flags,None,None)
            service = Service(bus,sharing)
            def dbus(method, args):
                return bus.call_sync("org.freedesktop.DBus","/org/freedesktop/DBus","org.freedesktop.DBus",method,args,
                                     None,Gio.DBusCallFlags.NONE,3000,None).unpack()[0]
            if dbus("RequestName",V("(su)",(BUS,4)))!=1:
                raise OSError("The backend already has an owner.")
            def run():
                context.push_thread_default()
                try:
                    loop.run()
                finally:
                    context.pop_thread_default()
            worker = threading.Thread(target=run,daemon=True)
            if not dbus("NameHasOwner",V("(s)",(desktop,))):
                # Links that an app opens go through here. The launchers from spaces.py come first, so they open inside the walls too.
                walled = Path(runtime,"pacific-spaces/launchers")
                (walled/"applications").mkdir(mode=0o700,parents=True,exist_ok=True)
                env = dict(PATH="/usr/bin",LANG="C.UTF-8",HOME=str(Path.home()),XDG_RUNTIME_DIR=runtime,XDG_DATA_HOME=str(walled),
                           XDG_CURRENT_DESKTOP="PacificNative",XDG_SESSION_TYPE="wayland",
                           XDG_DATA_DIRS=str(Path.home()/".local/share")+":"+NATIVE["XDG_DATA_DIRS"],DBUS_SESSION_BUS_ADDRESS=address)
                frontend = subprocess.Popen(["/usr/lib/xdg-desktop-portal"],env=env,stdin=subprocess.DEVNULL)
            # Fixed exception profiles previously had a private bus. Preserve that boundary.
            rules = [f"--call={desktop}=org.freedesktop.portal.FileChooser.*@{PATH}",
                     f"--call={desktop}=org.freedesktop.DBus.Properties.Get@{PATH}",
                     f"--call={desktop}=org.freedesktop.DBus.Properties.GetAll@{PATH}",
                     f"--call={desktop}=org.freedesktop.portal.Request.Close@{PATH}/request/*",
                     f"--broadcast={desktop}=org.freedesktop.portal.Request.Response@{PATH}/request/*",
                     f"--call={BUS}={FACE}.*@{PATH}",
                     f"--call={BUS}=org.freedesktop.impl.portal.Request.Close@{PATH}/request/*"]
            socket = Path(os.environ["XDG_RUNTIME_DIR"])/"panel-bus"
            proxy = subprocess.Popen(["/usr/bin/xdg-dbus-proxy",address,str(socket),"--filter",*rules],
                                     stdin=subprocess.DEVNULL)
        except (OSError,GLib.Error):
            from safety import audit
            audit("service_failed")
        finally:
            context.pop_thread_default()
        if worker:
            worker.start()
            # Do not race D-Bus autoactivation with a frontend missing our desktop name.
            deadline = time.monotonic()+3
            try:
                while time.monotonic()<deadline:
                    if frontend and frontend.poll() is None and not dbus("NameHasOwner",V("(s)",(desktop,))):
                        time.sleep(.025)
                    elif proxy and proxy.poll() is None and not socket.is_socket():
                        time.sleep(.01)
                    else:
                        break
            except GLib.Error:
                pass
        yield
    finally:
        if proxy:
            stop(proxy)
            socket.unlink(missing_ok=True)
        if frontend:
            stop(frontend)
        if worker:
            context.invoke_full(GLib.PRIORITY_DEFAULT,lambda *_:loop.quit())
            worker.join(3)
        if service:
            service.close()
        if bus and not bus.is_closed():
            bus.close_sync(None)
