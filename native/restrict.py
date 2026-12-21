"""Last stage for an approved portal executable, inside the guest only.

Arch x86-64 uses Linux syscall numbers 444 through 446 for Landlock. Restrict
normal exec transitions to the selected ELF and its interpreter. The namespace,
not the interpreter rule, isolates the native session from arbitrary guest code.
"""
import ctypes as c
import os
import sys


class PathBeneath(c.Structure):
    _layout_ = "ms"
    _pack_ = 1
    _fields_ = [("allowed_access", c.c_uint64), ("parent_fd", c.c_int32)]


def restrict(program):
    if os.uname().machine != "x86_64":
        raise NotImplementedError("Landlock requires the packaged x86-64 ABI")
    lib = c.CDLL(None, use_errno=True)
    lib.syscall.restype = c.c_long

    def checked(result):
        if result < 0:
            error = c.get_errno()
            raise OSError(error, os.strerror(error))
        return result

    execute = c.c_uint64(1)  # LANDLOCK_ACCESS_FS_EXECUTE
    rules = checked(lib.syscall(444, c.byref(execute), c.sizeof(execute), 0))
    try:
        # Current Arch GTK image loaders use Glycin. The inner namespace
        # still rejects creation of additional user namespaces.
        helpers = ["/usr/bin/bwrap", "/usr/lib/glycin-loaders/2+/glycin-svg",
                   "/usr/lib/glycin-loaders/2+/glycin-image-rs"]
        for path in (program, "/usr/lib/ld-linux-x86-64.so.2", *helpers):
            if path in helpers and not os.path.isfile(path):
                continue
            fd = os.open(path, os.O_PATH | os.O_CLOEXEC)
            try:
                rule = PathBeneath(execute.value, fd)
                checked(lib.syscall(445, rules, 1, c.byref(rule), 0))
            finally:
                os.close(fd)
        checked(lib.prctl(38, 1, 0, 0, 0))  # PR_SET_NO_NEW_PRIVS
        checked(lib.syscall(446, rules, 0))
    finally:
        os.close(rules)


if __name__ == "__main__":
    program, = sys.argv[1:]
    restrict(program)
    os.execv(program, [program])
