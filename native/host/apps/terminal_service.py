"""Pass a PTY, never a network socket or the account home, into the trusted UI."""
from contextlib import contextmanager
import os
from pathlib import Path
import pwd
import socket
import subprocess
import tempfile
import termios
import threading
import time
import sys

HERE = Path(__file__).resolve().parents[2]
if __name__=="__main__":
    import fcntl
    if sys.argv[1:] != ["--child"]:
        sys.exit(2)
    fcntl.ioctl(0, termios.TIOCSCTTY, 0)
    os.execve(os.environ["SHELL"], ["bash", "--noprofile", "--norc", "-i"], os.environ)

from host.apps.app_service import trusted
from host.apps.toolchain import environment, prefix, build


# Marks around every command, as shells tell terminals (OSC 133): the prompt begins (A), a command begins (C) with its
# program's name. The window's title and the question before closing go by them. OSC 2 is the title, the folder's name.
PROMPT = r"\[\e]133;A\a\e]2;\W\a\]\[\e[1;36m\]\w\[\e[0m\] \$ "
BEFORE = ("$(c=$(HISTTIMEFORMAT= builtin history 1); c=${c#*[0-9]  }; c=${c%%[[:space:]]*}; c=${c##*/}; "
          r"""printf '\033]133;C;%s\007' "${c//[^[:alnum:]._+-]/}")""")
SHELLS = 16


def account_env(home):
    user = pwd.getpwuid(os.getuid()).pw_name
    return dict(HOME=str(home), USER=user, LOGNAME=user, LANG="C.UTF-8", TERM="xterm-256color",
                COLORTERM="truecolor", TERM_PROGRAM="Pacific-Native",
                PS1=PROMPT, PS0=BEFORE, **environment(home))


def folder_of(home, words):
    """The folder that Finder asked for. Finder only knows what lies in Native's own, so nothing else is taken."""
    root = (home/".local/share/pacific-native").resolve()
    folder = (root/words.decode()).resolve(strict=True)
    if not folder.is_relative_to(root) or not folder.is_dir():
        raise ValueError
    return folder


def spawn_pty(home, folder=None):
    if not prefix(home).exists():
        build(home)
    master, slave = os.openpty()
    try:
        termios.tcsetwinsize(slave, (24, 80))
        env = account_env(home)
        # Claim the slave after setsid so job control and ^C work. Avoid
        # preexec_fn in the multithreaded desktop supervisor.
        child = subprocess.Popen(["/usr/bin/python3", "-I", str(HERE/"host/apps/terminal_service.py"), "--child"],
                                 stdin=slave, stdout=slave, stderr=slave, env=env,
                                 cwd=folder or home, start_new_session=True)
        return child, master
    except BaseException:
        os.close(master)
        raise
    finally:
        os.close(slave)


class Sessions:
    def __init__(self):
        self.shells, self.desktop = [], None

    def handle(self, client):
        client.settimeout(1)
        op, folder, words = client.recv(4096).partition(b"\n")
        if folder and (op != b"shell" or not words):
            raise PermissionError
        if os.geteuid()==0:
            raise PermissionError
        if os.getenv("PACIFIC_TEST")=="1" and Path.home()==Path(pwd.getpwuid(os.getuid()).pw_dir):
            raise PermissionError
        if op == b"gnome":
            if self.desktop and self.desktop.poll() is None:
                client.send(b"running")
                return
            from host.apps import gnome_desktop
            for binary in gnome_desktop.PROGRAMS:
                trusted(binary)
            self.desktop = subprocess.Popen(["/usr/bin/python3", "-I", str(HERE/"host/apps/gnome_desktop.py")],
                                            env={k:os.environ[k] for k in ("HOME","WAYLAND_DISPLAY","XDG_RUNTIME_DIR")},
                                            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                            stderr=subprocess.DEVNULL, start_new_session=True)
            client.send(b"started")
        elif op == b"shell":
            self.shells = [shell for shell in self.shells if shell.poll() is None]
            if len(self.shells) >= SHELLS:
                client.send(b"full")
                return
            shell, master = spawn_pty(Path.home(), *([folder_of(Path.home(), words)] if words else []))
            self.shells.append(shell)
            try:
                # A pasted image needs a literal path in the PTY's namespace.
                root = Path.home()/".local/share/pacific-native"
                socket.send_fds(client, [b"pty\0", os.fsencode(root)], [master])
            finally:
                os.close(master)
        else:
            raise PermissionError

    def serve(self, listener, stopped):
        while not stopped.is_set():
            for proc in (*self.shells, self.desktop):
                if proc:
                    proc.poll()
            try:
                client, _ = listener.accept()
            except socket.timeout:
                continue
            with client:
                try:
                    self.handle(client)
                except (OSError, ValueError, subprocess.SubprocessError, KeyError):
                    pass
        # The last master closes with Swift. GNOME is a separate desktop
        # window and may outlive the terminal that opened it.
        left = [shell for shell in self.shells if shell.poll() is None]
        for shell in left:
            shell.terminate()
        until = time.monotonic()+.5
        for shell in left:
            try:
                shell.wait(timeout=max(0, until-time.monotonic()))
            except subprocess.TimeoutExpired:
                shell.kill()
                shell.wait()


@contextmanager
def channel(command):
    with tempfile.TemporaryDirectory(prefix="pacific-console-") as name, \
            socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET) as listener:
        listener.bind(name+"/control")
        listener.listen(2)
        listener.settimeout(.25)
        index = command.index("--")
        command[index:index] = ["--ro-bind", name, "/run/console"]
        stopped = threading.Event()
        worker = threading.Thread(target=Sessions().serve, args=(listener, stopped), daemon=True)
        worker.start()
        try:
            yield
        finally:
            stopped.set()
            worker.join(1.5)
