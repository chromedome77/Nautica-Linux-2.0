"""The walls around one extension. Nothing in a .pax has any influence on them.

An extension is a process of its own: a systemd scope with limits, in it a bubblewrap sandbox with nothing but Python and the
extension's files, and in that a list of system calls that are refused. Its only way out is one open socket to Pacific.
If any layer can't be set up, the extension doesn't start."""
import ctypes
import glob
import os
from pathlib import Path
import re
import signal
import socket
import subprocess
import time

from app_service import interpreter, trusted
from registry import REGISTRY, executable

HERE = Path(__file__).resolve().parent
MEMORY, TASKS = 128, 32                 # megabytes, processes and threads
SHARE, RESERVE = 0.25, 1.0              # part of one processor core, and the seconds of work that can be saved up
LIMITS = {"MemoryMax": f"{MEMORY}M", "MemorySwapMax": "0", "TasksMax": str(TASKS), "CPUWeight": "20", "OOMPolicy": "kill"}
ALLOW, REFUSE = 0x7fff0000, 0x00050000
EPERM, ENOSYS, EAFNOSUPPORT = 1, 38, 97
I386 = 0x40000003
NAMESPACES = ("unshare", "setns", "mount", "umount2", "pivot_root", "chroot", "move_mount", "open_tree", "fsopen", "fsconfig", "fsmount", "fspick", "mount_setattr")
REFUSED = """acct add_key adjtimex bpf chroot clock_adjtime clock_settime delete_module fanotify_init finit_module fsconfig fsmount
 fsopen fspick init_module io_uring_enter io_uring_register io_uring_setup ioperm iopl ioprio_set kcmp kexec_file_load kexec_load
 keyctl lookup_dcookie mbind migrate_pages modify_ldt mount mount_setattr move_mount move_pages name_to_handle_at
 open_by_handle_at open_tree perf_event_open personality pidfd_getfd pivot_root process_vm_readv process_vm_writev ptrace
 quotactl quotactl_fd reboot request_key sched_setaffinity sched_setattr sched_setscheduler set_mempolicy setdomainname
 sethostname setns settimeofday swapoff swapon sysinfo syslog umount2 unshare uselib userfaultfd vhangup""".split()
START = ("import sys,runpy; sys.path[:0]=['/pacific','/extension']; sys.argv=['/extension/'+sys.argv[1]]; "
         "runpy.run_path(sys.argv[0],run_name='__main__')")


def build(refused, *, namespaces=False, both=False):
    """The filter as an open file for bubblewrap: calls with the error that each gives. Calls of other architectures end the process, which
    is libseccomp's default. “both” also takes programs for 32 bits, and “namespaces” lets a browser build its own inner sandbox."""
    lib = ctypes.CDLL("libseccomp.so.2", use_errno=True)
    class Test(ctypes.Structure):
        _fields_ = [("arg", ctypes.c_uint), ("op", ctypes.c_int), ("a", ctypes.c_uint64), ("b", ctypes.c_uint64)]
    lib.seccomp_init.restype, lib.seccomp_init.argtypes = ctypes.c_void_p, [ctypes.c_uint32]
    lib.seccomp_rule_add_array.argtypes = [ctypes.c_void_p, ctypes.c_uint32, ctypes.c_int, ctypes.c_uint, ctypes.POINTER(Test)]
    lib.seccomp_export_bpf.argtypes, lib.seccomp_release.argtypes = [ctypes.c_void_p, ctypes.c_int], [ctypes.c_void_p]
    made = lib.seccomp_init(ALLOW)
    if not made:
        raise OSError("No system call filter")
    def rule(name, error, *tests):
        number = lib.seccomp_syscall_resolve_name(name.encode())
        if number == -1:
            return                      # this kernel interface doesn't exist here
        if lib.seccomp_rule_add_array(made, REFUSE|error, number, len(tests), (Test*len(tests))(*tests) if tests else None) < 0:
            raise OSError("No system call filter: "+name)
    try:
        if both and os.uname().machine == "x86_64" and lib.seccomp_arch_add(ctypes.c_void_p(made), ctypes.c_uint32(I386)) < 0:
            raise OSError("No system call filter for 32 bits")
        if not namespaces:
            refused = dict.fromkeys(NAMESPACES, EPERM) | dict(refused)
        for name, error in dict(refused).items():
            rule(name, error)
        if not namespaces:
            rule("clone3", ENOSYS)      # its flags can't be read here, so programs fall back to the older call
            for flag in (0x80, 0x20000, 0x2000000, 0x4000000, 0x8000000, 0x10000000, 0x20000000, 0x40000000):
                rule("clone", EPERM, Test(0, 7, flag, flag))        # no new namespaces
        for request in (0x5412, 0x541C):
            rule("ioctl", EPERM, Test(1, 7, 0xffffffff, request))       # typing into a terminal
        out = os.memfd_create("extension-filter", os.MFD_CLOEXEC)
        if lib.seccomp_export_bpf(made, out) < 0:
            os.close(out)
            raise OSError("No system call filter")
        os.lseek(out, 0, 0)
        return out
    finally:
        lib.seccomp_release(made)


def seccomp():
    """For an extension: also no sockets at all. The one to Pacific is open already."""
    return build(dict.fromkeys(REFUSED, EPERM) | {"socket": EAFNOSUPPORT})


_python = None


def python():
    """The system's Python: the program, its library and the shared libraries that both need."""
    global _python
    program = interpreter()
    stamp = os.stat(program).st_mtime_ns
    if not _python or _python[0] != stamp:
        library = subprocess.run([program, "-I", "-S", "-c", "import os;print(os.path.dirname(os.__file__))"],
                                 capture_output=True, text=True, check=True, timeout=10).stdout.strip()
        told = subprocess.run([trusted("/usr/bin/ldd"), program, *glob.glob(library+"/lib-dynload/*.so")],
                              capture_output=True, text=True, timeout=10).stdout
        needed = sorted({*re.findall(r"=> (/\S+) \(", told), *re.findall(r"^\s*(/lib64/ld\S+)", told, re.M)})
        # A library that is missing here only means that one of Python's modules can't be used, such as Tk.
        if not library.startswith("/usr/lib/") or not any("/libc.so" in path for path in needed):
            raise OSError("Python's files can't be found")
        _python = stamp, program, library, needed
    return _python[1:]


def cores():
    """Two processor cores at most, the last ones, so that a burst never touches more of the computer."""
    return ",".join(map(str, sorted(os.sched_getaffinity(0))[-2:]))


def command(code, entry, unit, filt, folders=()):
    program, library, needed = python()
    args = [trusted("/usr/bin/systemd-run"), "--user", "--scope", "--quiet", "--unit="+unit,
            *(x for key, value in LIMITS.items() for x in ("-p", f"{key}={value}")), "--",
            # Some logins may raise their own priority. An extension may not.
            trusted("/usr/bin/prlimit"), "--nice=0:0", "--rtprio=0:0",
            trusted("/usr/bin/nice"), "-n", "10", trusted("/usr/bin/taskset"), "-c", cores(),
            executable(REGISTRY["bwrap"]), "--unshare-all", "--unshare-user", "--disable-userns", "--new-session",
            "--die-with-parent", "--cap-drop", "ALL", "--clearenv", "--hostname", "pacific",
            "--setenv", "LANG", "C.UTF-8", "--setenv", "PATH", "/usr/bin",
            "--ro-bind", program, "/usr/bin/python3", "--ro-bind", library, library, "--tmpfs", library+"/site-packages",
            "--symlink", "usr/lib", "/lib64", "--symlink", "usr/lib", "/lib"]
    for path in needed:
        args += ["--ro-bind", os.path.realpath(path), "/usr/lib/"+os.path.basename(path)]
    args += ["--ro-bind", str(code), "/extension", "--ro-bind", str(HERE/"pax_client.py"), "/pacific/pacific.py", "--dir", "/folders"]
    for name, fd, write in folders:
        args += ["--bind-fd" if write else "--ro-bind-fd", str(fd), "/folders/"+name]
    return args+["--dev", "/dev", "--size", "8388608", "--tmpfs", "/tmp", "--remount-ro", library+"/site-packages",
                 "--remount-ro", "/dev", "--remount-ro", "/", "--chdir", "/extension", "--seccomp", str(filt),
                 "--", "/usr/bin/python3", "-I", "-S", "-B", "-u", "-c", START, entry]


def surroundings():
    """The account's own service manager, wherever this desktop keeps its runtime folder."""
    place = f"/run/user/{os.getuid()}"
    return {"PATH": "/usr/bin", "LANG": "C.UTF-8", "XDG_RUNTIME_DIR": place, "DBUS_SESSION_BUS_ADDRESS": f"unix:path={place}/bus"}


class Box:
    """One running extension. It must be started by a thread that lives as long as the session, because its end is the signal
    that ends the sandbox too."""
    count = 0

    def __init__(self, code, entry, folders=(), output=None):
        Box.count += 1
        self.unit = f"pacific-extension-{os.getpid()}-{Box.count}.scope"
        self.socket, theirs = socket.socketpair(socket.AF_UNIX, socket.SOCK_SEQPACKET|socket.SOCK_CLOEXEC)
        self.socket.setblocking(False)
        filt = seccomp()
        self.group = self.output = None
        try:
            self.process = subprocess.Popen(command(code, entry, self.unit, filt, folders), stdin=theirs,
                                            stdout=subprocess.PIPE if output is None else output, stderr=subprocess.STDOUT,
                                            pass_fds=(filt, *(fd for _, fd, _ in folders)), env=surroundings(), cwd="/")
        except BaseException:
            self.socket.close()
            raise
        finally:
            theirs.close()
            os.close(filt)
        self.pidfd = os.pidfd_open(self.process.pid)
        self.output = self.process.stdout
        if self.output:
            os.set_blocking(self.output.fileno(), False)
        self.words = b""
        self.saved, self.used, self.seen, self.paused, self.load, self.memory = RESERVE, 0.0, time.monotonic(), False, 0.0, 0

    def find(self):
        """The scope's own folder among the control groups, once systemd has made it."""
        if self.group is None:
            try:
                path = Path(f"/proc/{self.process.pid}/cgroup").read_text().strip().partition("::")[2]
            except OSError:
                return None
            if path.endswith("/"+self.unit):
                self.group = Path("/sys/fs/cgroup"+path)
        return self.group

    def listen(self):
        """What it printed. The end is kept, because that is where Python says what went wrong."""
        if self.output:
            try:
                self.words = (self.words+(os.read(self.output.fileno(), 65536) or b""))[-4096:]
            except (BlockingIOError, OSError):
                pass
        return self.words.decode("utf-8", "replace")

    def watch(self, now):
        """The scheduler of this computer ignores CPUQuota, so the share is kept here: who used more has to pause.
        Gives the seconds until the next look."""
        group = self.find()
        if not group:
            return 0.5
        try:
            used = int(re.search(r"usage_usec (\d+)", (group/"cpu.stat").read_text())[1])/1e6
            self.memory = int((group/"memory.current").read_text())
        except (OSError, TypeError):
            return 0.5
        spent, passed = used-self.used, max(now-self.seen, 0.001)
        self.used, self.seen, self.load = used, now, spent/passed
        self.saved = min(RESERVE, self.saved+passed*SHARE-spent)
        pause = self.saved < 0
        if pause != self.paused:
            try:
                (group/"cgroup.freeze").write_text("1" if pause else "0")
                self.paused = pause
            except OSError:
                return 0.5
        return min(5.0, max(0.25, -self.saved/SHARE)) if pause else 0.5 if self.saved < RESERVE/2 else 2.0

    def stop(self):
        """Ends everything in it at once, also while it is paused."""
        group = self.find()
        try:
            (group/"cgroup.kill").write_text("1") if group else self.process.kill()
        except OSError:
            self.process.kill()
        try:
            self.process.wait(3)
        except subprocess.TimeoutExpired:
            self.process.kill()
            self.process.wait()

    def reason(self):
        """Why it ended: 0 is a proper end. The service manager knows whether it was the memory."""
        code = self.process.poll()
        if not code:
            return ""
        ask = [trusted("/usr/bin/systemctl"), "--user", "show", "-p", "Result,ActiveState", self.unit]
        killed = code in (-signal.SIGKILL, 128+signal.SIGKILL)
        try:
            for _ in range(10):                  # after a kill, the service manager may need a moment to notice why
                told = subprocess.run(ask, capture_output=True, text=True, timeout=2, env=surroundings()).stdout
                if not killed or "oom-kill" in told or "ActiveState=active" not in told:
                    break
                time.sleep(0.03)
            subprocess.run([trusted("/usr/bin/systemctl"), "--user", "reset-failed", self.unit], stdin=subprocess.DEVNULL,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=2, env=surroundings())
        except (OSError, subprocess.SubprocessError):
            told = ""
        if "Result=oom-kill" in told:
            return f"It needed more than {MEMORY} MB of memory"
        words = self.listen().strip().splitlines()
        if words and words[-1].startswith(("bwrap:", "Failed to")):
            return "The sandbox couldn't be set up, so it wasn't started"
        if code == 128+signal.SIGSYS or code == -signal.SIGSYS:
            return "It tried something that no extension may do"
        return words[-1] if words else "It ended without a word"

    def close(self):
        if self.process.poll() is None:
            self.stop()
        self.socket.close()
        os.close(self.pidfd)
        if self.output:
            self.output.close()
