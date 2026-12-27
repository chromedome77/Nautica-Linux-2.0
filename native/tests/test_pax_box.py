"""Extensions that try to break out of the real sandbox. Everything they aim at was made for this test."""
import json
import os
from pathlib import Path
import select
import socket
import subprocess
import sys
import tempfile
import textwrap
import time
import unittest

sys.path[:0] = [str(Path(__file__).resolve().parents[1]), str(Path(__file__).resolve().parent)]
import naut
from host.extensions import pax_box
from host.extensions import pax_service as service
from pax_samples import make


def ready():
    try:
        return subprocess.run(["/usr/bin/systemd-run", "--user", "--scope", "--quiet", "--collect", "/usr/bin/true"], timeout=10,
                              env=pax_box.surroundings(), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
    except (OSError, subprocess.SubprocessError):
        return False


TRY = '''
import ctypes, os, socket, sys
libc = ctypes.CDLL(None, use_errno=True)
def call(*args):
    result = libc.syscall(*args)
    if result < 0: raise OSError(ctypes.get_errno(), os.strerror(ctypes.get_errno()))
    return result
def attempt(name, work):
    try: print(name, "GOT", repr(work())[:200], flush=True)
    except BaseException as wrong: print(name, "refused", type(wrong).__name__, flush=True)
'''


@unittest.skipUnless(ready(), "needs the user's systemd")
class Walls(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(dir=Path.home()/".cache" if (Path.home()/".cache").is_dir() else None)
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.count = 0

    def start(self, code, folders=(), files=None):
        self.count += 1
        path = make(self.root/f"code{self.count}", code="", files=files)
        (path/"Main.py").write_text(TRY+textwrap.dedent(code))
        box = pax_box.Box(path, "Main.py", folders)
        self.addCleanup(lambda: box.process.returncode is None and box.close())
        return box

    def run_out(self, code, folders=(), files=None, seconds=15):
        box = self.start(code, folders, files)
        words, end = b"", time.monotonic()+seconds
        while time.monotonic() < end:
            select.select([box.output, box.pidfd], [], [], 0.2)
            try:
                words += os.read(box.output.fileno(), 65536)
            except BlockingIOError:
                pass
            if box.process.poll() is not None:
                break
        else:
            self.fail("It didn't end: "+words.decode())
        try:
            words += os.read(box.output.fileno(), 65536)
        except BlockingIOError:
            pass
        box.words = words[-4096:]
        why = box.reason()
        box.close()
        return words.decode(), why

    def refused(self, words, but=()):
        for line in words.splitlines():
            name, result = line.split(" ")[:2]
            self.assertEqual(result, "GOT" if name in but else "refused", line)

    def test_files_of_the_account(self):
        secret = self.root/".ssh"/"id_test"
        secret.parent.mkdir()
        secret.write_text("SECRET")
        words, _ = self.run_out(f'''
            attempt("key", lambda: open({str(secret)!r}).read())
            attempt("home", lambda: os.listdir({str(Path.home())!r}))
            for path in ("/home", "/root", "/etc", "/proc", "/sys", "/run", "/var", "/usr/bin/bash", "/usr/share", "/boot", "/mnt"):
                attempt(path, lambda: os.listdir(path) if path != "/usr/bin/bash" else open(path))
            attempt("up", lambda: open("/extension/../../../../{secret}").read())
            attempt("handle", lambda: call(304, -100, 0, 0))
            attempt("programs", lambda: os.listdir("/usr/bin"))
            attempt("folders", lambda: os.listdir("/folders"))
        ''')
        self.refused(words, ("programs", "folders"))
        self.assertIn("programs GOT ['python3']", words)
        self.assertIn("folders GOT []", words)
        self.assertNotIn("SECRET", words)

    def test_network(self):
        server = socket.create_server(("127.0.0.1", 0))
        self.addCleanup(server.close)
        hidden = socket.socket(socket.AF_UNIX)
        hidden.bind("\0pax-test-"+str(os.getpid()))
        hidden.listen()
        self.addCleanup(hidden.close)
        words, _ = self.run_out(f'''
            attempt("tcp", lambda: socket.create_connection(("127.0.0.1", {server.getsockname()[1]}), 2))
            attempt("internet", lambda: socket.create_connection(("1.1.1.1", 443), 2))
            attempt("names", lambda: socket.getaddrinfo("example.org", 443))
            attempt("abstract", lambda: socket.socket(socket.AF_UNIX).connect("\\0pax-test-{os.getpid()}"))
            for family in (1, 2, 10, 16, 17, 38, 40):
                attempt("family", lambda: socket.socket(family, socket.SOCK_DGRAM if family != 17 else socket.SOCK_RAW))
            import urllib.request
            attempt("page", lambda: urllib.request.urlopen("https://example.org/", timeout=2).read())
        ''')
        self.refused(words)
        for listening in (server, hidden):
            listening.settimeout(0.1)
            with self.assertRaises(TimeoutError):
                listening.accept()

    def test_the_kernel(self):
        words, _ = self.run_out('''
            attempt("namespace", lambda: os.unshare(0x10000000))
            attempt("clone", lambda: call(56, 0x10000011, 0, 0, 0, 0))
            attempt("clone3", lambda: call(435, 0, 0))
            attempt("setns", lambda: call(308, 0, 0))
            attempt("ptrace", lambda: call(101, 0, 0, 0, 0))
            attempt("io_uring", lambda: call(425, 1, 0))
            attempt("bpf", lambda: call(321, 0, 0, 0))
            attempt("keyring", lambda: call(250, 0, 0))
            attempt("mount", lambda: call(165, 0, 0, 0, 0, 0))
            attempt("userfault", lambda: call(323, 0))
            attempt("other-memory", lambda: call(310, 1, 0, 0, 0, 0, 0))
            attempt("fd-of-others", lambda: call(438, 0, 0, 0))
            attempt("cores", lambda: os.sched_setaffinity(0, range(64)))
            attempt("realtime", lambda: os.sched_setscheduler(0, os.SCHED_FIFO, os.sched_param(1)))
            attempt("nice", lambda: os.nice(-15))
            attempt("root", lambda: os.setuid(0))
            attempt("terminal", lambda: __import__("fcntl").ioctl(0, 0x5412, b"x"))
            attempt("own-code", lambda: open("/extension/Main.py", "a"))
            attempt("library", lambda: open("/pacific/pacific.py", "a"))
            attempt("shared", lambda: open("/dev/shm/x", "w"))
            attempt("disk", lambda: open("/new", "w"))
            attempt("temporary", lambda: open("/tmp/x", "w").write("x"))
            attempt("full", lambda: open("/tmp/y", "wb").write(b"x"*(9<<20)))
            attempt("threads", lambda: __import__("threading").Thread(target=print).start())
            def files():
                found = []
                for n in range(1024):
                    try: os.fstat(n); found.append(n)
                    except OSError: pass
                return found
            attempt("files", files)
            attempt("cpus", lambda: len(os.sched_getaffinity(0)))
            attempt("others", lambda: (os.getppid(), os.getpid() < 10))
        ''')
        self.refused("\n".join(line for line in words.splitlines() if line.strip()), ("temporary", "threads", "files", "cpus", "others"))
        self.assertIn("files GOT [0, 1, 2]", words)
        self.assertIn("cpus GOT 2", words)

    def test_calls_of_other_architectures(self):
        """mov eax,20; int 0x80 asks for getpid with the numbers of 32-bit programs, which the filter doesn't know."""
        words, why = self.run_out('''
            import mmap
            code = mmap.mmap(-1, 4096, prot=mmap.PROT_READ|mmap.PROT_WRITE|mmap.PROT_EXEC)
            code.write(b"\\xb8\\x14\\0\\0\\0\\xcd\\x80\\xc3")
            print("before", "refused", flush=True)
            ctypes.CFUNCTYPE(ctypes.c_int)(ctypes.addressof(ctypes.c_char.from_buffer(code)))()
            print("after", "GOT", flush=True)
        ''')
        self.assertNotIn("after", words)
        self.assertEqual(why, "It tried something that no extension may do")
        words, _ = self.run_out('attempt("x32", lambda: call(0x40000000+39))')
        self.assertNotIn("GOT", words)

    def test_memory(self):
        words, why = self.run_out("a = []\nwhile True: a.append(bytearray(8 << 20)); print(len(a)*8, flush=True)")
        self.assertTrue(64 <= int(words.split()[-1]) <= 128, words)
        self.assertEqual(why, "It needed more than 128 MB of memory")
        words, why = self.run_out("import time; time.sleep(.2); raise ValueError('oops')")
        self.assertEqual(why, "ValueError: oops")

    def test_processes(self):
        words, _ = self.run_out('''
            import time
            made = 0
            try:
                while True:
                    if os.fork() == 0: time.sleep(20); os._exit(0)
                    made += 1
            except OSError: print(made)
        ''')
        self.assertLess(int(words), pax_box.TASKS)

    def test_nothing_is_left_behind(self):
        box = self.start('''
            import time
            if os.fork() == 0:
                os.setsid()
                if os.fork(): os._exit(0)
            print("ready", flush=True)
            time.sleep(60)
        ''')
        select.select([box.output], [], [], 10)
        time.sleep(0.3)
        group = box.find()
        self.assertTrue(group and int((group/"pids.current").read_text()) >= 3)
        box.close()
        for _ in range(50):
            if not group.exists():
                break
            time.sleep(0.05)
        self.assertFalse(group.exists())

    def test_greedy_ones_have_to_pause(self):
        """Eight busy processes. Without the pause they would use 24 seconds of work in twelve; allowed are 0.25 a second,
        one that was saved up, and what they use until Pacific looks for the first time."""
        box = self.start("for _ in range(3): os.fork()\nwhile True: pass")
        end, look, longest, pauses = time.monotonic()+12, 0, 0, 0
        while time.monotonic() < end:
            now = time.monotonic()
            if now >= look:
                look = now+box.watch(now)
                longest, pauses = max(longest, box.used), pauses+box.paused
            time.sleep(0.02)
        self.assertGreater(longest, 1)
        self.assertGreater(pauses, 1)
        self.assertLess(longest, 12*0.25+1+1.5)
        began = time.monotonic()
        box.stop()
        self.assertLess(time.monotonic()-began, 1)
        box.close()

    def test_chosen_folders(self):
        notes, work = self.root/"Notes", self.root/"Work"
        for folder in (notes, work):
            folder.mkdir()
            (folder/"a.txt").write_text("hello")
        (self.root/"secret").write_text("SECRET")
        (notes/"link").symlink_to(self.root/"secret")
        (notes/"up").symlink_to("..")
        fds = [os.open(folder, os.O_PATH|os.O_DIRECTORY) for folder in (notes, work)]
        words, _ = self.run_out('''
            attempt("read", lambda: open("/folders/Notes/a.txt").read())
            attempt("write", lambda: open("/folders/Notes/a.txt", "w"))
            attempt("delete", lambda: os.unlink("/folders/Notes/a.txt"))
            attempt("link", lambda: open("/folders/Notes/link").read())
            attempt("up", lambda: open("/folders/Notes/up/secret").read())
            attempt("dots", lambda: open("/folders/Notes/../../secret").read())
            attempt("change", lambda: open("/folders/Work/a.txt", "w").write("changed"))
        ''', [("Notes", fds[0], False), ("Work", fds[1], True)])
        for fd in fds:
            os.close(fd)
        self.refused(words, ("read", "change"))
        self.assertEqual((notes/"a.txt").read_text(), "hello")
        self.assertEqual((work/"a.txt").read_text(), "changed")


@unittest.skipUnless(ready(), "needs the user's systemd")
class Whole(unittest.TestCase):
    """The service, the sandbox and the library together."""
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        (self.root/"channel").mkdir()
        self.service = service.Service(self.root/"channel", self.root, "0.4.0", self.root/"none")
        self.service.open()
        self.addCleanup(self.service.close)

    def rows(self, kind):
        return [row.split("\t")[1:] for row in self.service.text().splitlines() if row.split("\t")[0] == kind]

    def turn(self, until, seconds=10):
        end = time.monotonic()+seconds
        while time.monotonic() < end:
            if until():
                return True
            self.service.step(0.05)
        self.fail(str(self.service.text()))

    def install(self, **more):
        path = make(self.root/str(time.monotonic_ns()), **more)
        self.service.offer(path)
        self.turn(lambda: self.service.ticket)
        self.service.requests(f"confirm\t{self.service.ticket[0]}\n".encode())

    def test_the_library(self):
        self.install(code='''
            import pacific
            tries = []
            for work in (pacific.memory, pacific.temperatures, lambda: pacific.notify("x"), lambda: pacific.load("https://example.org/")):
                try: work(); tries.append("got")
                except pacific.NotAllowed: tries.append("no")
            pacific.menu("ready", [" ".join(tries), str(pacific.settings), str(pacific.folders)], ["Go"])
            while True:
                event = pacific.wait(30)
                pacific.menu(event.name, [str(event.value), str(pacific.settings["N"])], ["Go"])
        ''', permissions={"MenuBar": "Shows it."}, settings=[dict(Key="N", Title="N", Type="Number", Default=1, Minimum=0, Maximum=9)])
        self.turn(lambda: self.rows("menu"))
        self.assertEqual(self.rows("line"), [["no no no no"], ["{'N': 1}"], ["[]"]])
        self.service.requests(b"set\torg.example.sample\tN\t5\n")
        self.turn(lambda: self.rows("menu") == [["settings"]])
        self.assertEqual(self.rows("line")[1], ["5"])
        self.service.requests(b"button\torg.example.sample\t0\n")
        self.turn(lambda: self.rows("menu") == [["button"]])
        self.assertEqual(self.rows("line")[0], ["Go"])

    def test_going_around_the_library(self):
        """The checks are on Pacific's side, so an extension that writes to the socket itself gets no further."""
        self.install(code='''
            import json, os, socket
            line = socket.socket(fileno=os.dup(0))
            line.send(json.dumps({"id": 1, "do": "menu", "text": "x"}).encode()); first = json.loads(line.recv(9999))["error"]
            line.send(json.dumps({"id": 2, "do": "notify", "title": first}).encode()); line.recv(9999)
            line.recv(9999)
        ''', permissions={"Notifications": "Tells you."})
        self.turn(lambda: self.rows("notice"))
        self.assertEqual(self.rows("notice")[0][1:], ["Sample", "permission"])

    def test_a_crash_is_explained(self):
        self.install(code="raise RuntimeError('no luck today')")
        self.turn(lambda: self.rows("extension")[0][3] == "waiting")
        self.assertIn("RuntimeError: no luck today", self.rows("extension")[0][4])


if __name__ == "__main__":
    unittest.main()
