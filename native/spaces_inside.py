"""The inner side of an app's space. spaces.py shows this file to the sandbox, which has no other code of Pacific to talk to.

    spaces_inside.py SOCKET FOLDER PROGRAM [ARGUMENT…]

It starts the app, and later whatever spaces.py sends through SOCKET: a link for a browser that is open already has to arrive in the
same space, because only there the browser finds itself. It ends with the last program."""
import ctypes as c
import json
import os
import select
import signal
import socket
import struct
import subprocess
import sys

SCOPES = 3          # abstract sockets, and signals. Numbers: Linux UAPI, landlock.h


def wall():
    """Landlock: the internet comes with the desktop's abstract sockets, such as those of its X servers. This closes them again.
    It rules nothing else, so a browser can still build the inner sandbox for its pages."""
    lib = c.CDLL(None, use_errno=True)
    lib.syscall.restype = c.c_long
    if lib.syscall(444, None, c.c_size_t(0), c.c_uint32(1)) < 6:        # scopes came with ABI 6
        return False
    rules = lib.syscall(444, struct.pack("QQQ", 0, 0, SCOPES), c.c_size_t(24), c.c_uint32(0))
    if rules < 0:
        return False
    try:
        return lib.prctl(38, 1, 0, 0, 0) == 0 and lib.syscall(446, rules, 0) == 0
    finally:
        os.close(rules)


def main(number, folder, *argv):
    orders = socket.socket(fileno=int(number))
    orders.setblocking(False)
    os.set_inheritable(orders.fileno(), False)
    if not wall():
        print("Landlock is missing: abstract sockets stay open", file=sys.stderr)
    c.CDLL(None).prctl(36, 1, 0, 0, 0)          # what the app leaves behind becomes ours
    awake, wake = os.pipe()
    os.set_blocking(wake, False)
    signal.signal(signal.SIGCHLD, lambda *_: None)
    signal.set_wakeup_fd(wake)
    first, result, open_, finished = subprocess.Popen(argv, cwd=folder).pid, 0, True, False
    while True:
        while True:
            try:
                pid, status = os.waitpid(-1, os.WNOHANG)
            except ChildProcessError:
                return min(abs(result), 125)
            if not pid:
                break
            if pid == first:
                result, finished = os.waitstatus_to_exitcode(status), True
        ready = select.select([awake, *([orders] if open_ else [])], [], [])[0]
        if awake in ready:
            os.read(awake, 4096)
        if orders in ready:
            packet = orders.recv(1 << 17)
            open_ = bool(packet)
            if packet in (b"end", b"all"):      # the app itself first, as a browser tidies up only while its helpers live
                target = first if packet == b"end" and not finished else -1
                for sign in (signal.SIGTERM, signal.SIGCONT):
                    try:
                        os.kill(target, sign)
                    except ProcessLookupError:
                        pass
            elif packet:
                try:
                    subprocess.Popen(json.loads(packet), cwd=folder)
                except (OSError, ValueError) as error:
                    print(error, file=sys.stderr)


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:]))
