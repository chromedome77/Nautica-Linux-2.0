"""Resource bounds shared by Native launchers and host-side adapters."""
import ctypes
import os
from pathlib import Path
import resource
import selectors
import stat
import subprocess
import sys
import time


def no_dumps():
    # execve can reset dumpability. Reapply inside each Native entry point.
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    libc = ctypes.CDLL(None, use_errno=True)
    if libc.prctl(4, 0, 0, 0, 0) != 0:  # PR_SET_DUMPABLE
        raise OSError("Core protection unavailable")


def bounded_file(path, limit):
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC)
    try:
        st = os.fstat(fd)
        if not stat.S_ISREG(st.st_mode) or st.st_size > limit:
            raise ValueError
        data = os.read(fd, limit+1)
        if len(data) > limit:
            raise ValueError
        return data
    finally:
        os.close(fd)


def output(args, *, timeout, env=None, limit=1024*1024, check=True):
    """Stop reading as soon as the time or byte budget is exhausted."""
    end = time.monotonic()+timeout
    data = bytearray()
    with subprocess.Popen(args, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                          stdin=subprocess.DEVNULL, env=env) as process:
        try:
            with selectors.DefaultSelector() as reader:
                reader.register(process.stdout, selectors.EVENT_READ)
                while True:
                    left = end-time.monotonic()
                    if left <= 0 or not reader.select(left):
                        raise subprocess.TimeoutExpired(args,timeout)
                    chunk = os.read(process.stdout.fileno(), min(16384,limit+1-len(data)))
                    if not chunk:
                        break
                    data.extend(chunk)
                    if len(data)>limit:
                        raise OSError("Reply exceeds size limit")
            code = process.wait(timeout=max(0,end-time.monotonic()))
            if check and code:
                raise subprocess.CalledProcessError(code,args)
            return bytes(data)
        finally:
            if process.poll() is None:
                process.kill()


# Only fixed event codes cross the broker boundary. The session and all guests
# lack any mapping of the host diagnostics directory.
BROKER_EVENTS = {b"D":"launch_denied",b"R":"rate_limited",b"F":"guest_failed",
                 b"C":"renderer_failed",b"A":"guest_started",b"S":"renderer_ready"}
EVENTS = frozenset(BROKER_EVENTS.values()) | {
    "session_started","session_stopped","session_failed","forecast_unavailable",
    "exception_enabled","exception_disabled","exception_started","exception_failed","windowserver_failed","application_crashed",
    "request_rejected","service_failed","service_timeout","invalid_reply","preferences_failed",
    "display_revert","display_revert_failed","invalid_media",
    "extension_installed","extension_removed","extension_started","extension_failed"
}


def report(code):
    if code not in BROKER_EVENTS:
        return
    try:
        fd=os.open("/run/forecast/events", os.O_WRONLY | os.O_NONBLOCK | os.O_NOFOLLOW)
        try:
            os.write(fd,code)
        finally:
            os.close(fd)
    except OSError:
        pass


def state_directory(home):
    flags=os.O_RDONLY | os.O_DIRECTORY | os.O_CLOEXEC | os.O_NOFOLLOW
    directory=os.open(home,flags)
    try:
        for component in (".local","state","pacific-native"):
            try:
                os.mkdir(component,0o700,dir_fd=directory)
            except FileExistsError:
                pass
            child=os.open(component,flags,dir_fd=directory)
            os.close(directory)
            directory=child
            st=os.fstat(directory)
            if st.st_uid!=os.getuid() or st.st_mode & (0o077 if component=="pacific-native" else 0o022):
                raise PermissionError
        return directory
    except BaseException:
        os.close(directory)
        raise


class EventLog:
    # One private database, at most 64 pages of 4096 bytes and 512 minute buckets.
    CAP=262144
    def __init__(self,home):
        import threading
        self.home=home
        self.lock=threading.Lock()
        self.last={}
        self.pending={}
        self.totals={}

    def record(self,event):
        if event not in EVENTS:
            return
        with self.lock:
            now=time.monotonic()
            self.totals[event]=min(2**31-1,self.totals.get(event,0)+1)
            self.pending[event]=min(self.pending.get(event,0)+1,2**31-1)
            if now-self.last.get(event,-60)>=5:
                self.last[event]=now
                self._flush()

    def flush(self):
        with self.lock:
            self._flush()

    def _flush(self):
        if not self.pending:
            return
        import sqlite3
        try:
            directory=state_directory(self.home)
            try:
                self._write(directory,sqlite3)
            finally:
                os.close(directory)
            self.pending.clear()
        except (OSError,sqlite3.Error):
            # Bad storage must not turn input into stderr or stall the session.
            pass

    def _write(self,directory,sqlite3):
        name="events.sqlite3"
        for suffix in ("","-journal","-wal","-shm"):
            flags=os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK|os.O_CLOEXEC
            try:
                fd=os.open(name+suffix,flags if suffix else flags|os.O_CREAT,0o600,dir_fd=directory)
            except FileNotFoundError:
                continue
            try:
                st=os.fstat(fd)
                if (not stat.S_ISREG(st.st_mode) or st.st_uid!=os.getuid() or
                    st.st_mode & 0o077 or st.st_nlink!=1 or st.st_size>self.CAP):
                    raise PermissionError
            finally:
                os.close(fd)
        db=sqlite3.connect(f"/proc/self/fd/{directory}/{name}",timeout=0.05)
        try:
            db.setlimit(sqlite3.SQLITE_LIMIT_LENGTH,self.CAP)
            db.set_progress_handler(lambda: 1,250000)
            db.execute("PRAGMA trusted_schema=OFF")
            db.execute("PRAGMA temp_store=MEMORY")
            db.execute("PRAGMA page_size=4096")
            if db.execute("PRAGMA page_size").fetchone()[0]!=4096:
                return
            db.execute("PRAGMA max_page_count=64")
            db.execute("PRAGMA journal_mode=DELETE")
            if db.execute("SELECT 1 FROM sqlite_master WHERE type IN ('view','trigger') LIMIT 1").fetchone():
                raise PermissionError
            with db:
                db.execute("CREATE TABLE IF NOT EXISTS events (minute INTEGER, kind TEXT, count INTEGER, "
                           "PRIMARY KEY(minute,kind)) WITHOUT ROWID")
                db.executemany("INSERT INTO events VALUES (?,?,?) ON CONFLICT(minute,kind) "
                               "DO UPDATE SET count=min(2147483647,count+excluded.count)",
                               [(int(time.time())//60,event,n) for event,n in self.pending.items()])
                db.execute("DELETE FROM events WHERE (minute,kind) IN "
                           "(SELECT minute,kind FROM events ORDER BY minute DESC,kind LIMIT -1 OFFSET 512)")
        finally:
            db.close()


_log=None


FAULTS = frozenset(("service_failed","service_timeout","invalid_reply","extension_failed","session_failed","display_revert_failed","preferences_failed"))


def places(error):
    """Where in Pacific's own files something went wrong: file, function and line, and the kind of fault. Never a message
    or a value, because those can hold what the person typed."""
    here, rows = Path(__file__).resolve().parents[2], []
    step = error.__traceback__
    while step:
        code = step.tb_frame.f_code
        if Path(code.co_filename).is_relative_to(here):
            rows.append([Path(code.co_filename).name, code.co_name, step.tb_lineno])
        step = step.tb_next
    return {"kind": type(error).__name__, "places": rows[-6:]}


def note_fault(event, error, home=None):
    """Counts the same fault at the same place in Faults.plist, for updates/heal.py. At most 40 different ones."""
    import plistlib
    try:
        found = places(error)
        if not found["places"]:
            return
        folder = state_directory(home or Path.home())
        try:
            def opener(name, flags):
                return os.open(name, flags | os.O_NOFOLLOW | os.O_CLOEXEC, 0o600, dir_fd=folder)
            try:
                with open("Faults.plist", "rb", opener=opener) as file:
                    known = plistlib.loads(file.read(65536))
            except (OSError, ValueError):
                known = {}
            try:
                info = plistlib.loads((Path(__file__).resolve().parents[2]/"Info.plist").read_bytes())
                version = info["CFBundleShortVersionString"]+"-"+info["CFBundleVersion"]
            except (OSError, ValueError, KeyError):
                version = ""
            now = int(time.time())
            name = found["kind"]+" "+" ".join(f"{a}:{b}" for a, b, _ in found["places"])
            old = known.get(name) or {"first": now, "count": 0}
            if old.get("version") != version:
                old = {"first": now, "count": 0}
            known[name] = {**old, **found, "event": event, "version": version, "count": min(9999, old["count"]+1), "last": now}
            kept = dict(sorted(known.items(), key=lambda row: row[1]["last"])[-40:])
            with open("Faults.new", "wb", opener=opener) as file:
                plistlib.dump(kept, file, fmt=plistlib.FMT_BINARY)
            os.replace("Faults.new", "Faults.plist", src_dir_fd=folder, dst_dir_fd=folder)
        finally:
            os.close(folder)
    except Exception:
        pass            # a note about a fault must never become one


def testing():
    """Tests cause faults on purpose. Those don't belong into the person's own log."""
    import pwd
    return "unittest" in sys.modules and Path.home() == Path(pwd.getpwuid(os.getuid()).pw_dir)


def audit(event):
    global _log
    if testing():
        return
    if event in FAULTS and (error := sys.exception()):
        note_fault(event, error)
    if _log is None:
        _log=EventLog(Path.home())
    _log.record(event)


def finish():
    if _log is not None:
        _log.flush()


def recent_failures(home=None):
    """Query a bounded, read-only snapshot. Only known codes and validated numbers leave the host."""
    import sqlite3
    path = (home or Path.home())/".local/state/pacific-native/events.sqlite3"
    try:
        data = bounded_file(path, EventLog.CAP)
        db = sqlite3.connect(":memory:")
        try:
            db.deserialize(data)
            db.setlimit(sqlite3.SQLITE_LIMIT_LENGTH, EventLog.CAP)
            db.set_progress_handler(lambda: 1, 100000)
            db.execute("PRAGMA trusted_schema=OFF")
            db.execute("PRAGMA temp_store=MEMORY")
            db.execute("PRAGMA query_only=ON")
            if not db.execute("SELECT 1 FROM sqlite_master WHERE name='events' AND type='table'").fetchone():
                return None
            codes = FAULTS | {"renderer_failed","guest_failed","exception_failed","windowserver_failed","application_crashed"}
            now = int(time.time())//60
            return [(minute,kind,count) for minute,kind,count in db.execute(
                "SELECT minute,kind,count FROM events ORDER BY minute DESC,kind LIMIT 512")
                if kind in codes and type(minute)==type(count)==int and 0<minute<=now and 0<count<2**31][:24]
        finally:
            db.close()
    except FileNotFoundError:
        return []
    except (OSError, ValueError, sqlite3.Error):
        return None


def diagnostic_counts():
    """Report aggregate counts from the current run. Never disclose untrusted DB fields."""
    if _log is not None:
        with _log.lock:
            return sorted(_log.totals.items())
    return []

def review_directory(home):
    """Only the public-to-Native report is visible through this read-only mount."""
    parent=state_directory(home)
    try:
        name="patch-review"
        try:
            os.mkdir(name,0o700,dir_fd=parent)
        except FileExistsError:
            pass
        info=os.stat(name,dir_fd=parent,follow_symlinks=False)
        if not stat.S_ISDIR(info.st_mode) or info.st_uid!=os.getuid() or info.st_mode & 0o077:
            raise PermissionError
        return home/".local"/"state"/"pacific-native"/name
    finally:
        os.close(parent)
