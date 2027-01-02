"""No desktop or external network required. Use temporary homes and test PTYs."""
import json
import os
from pathlib import Path
import select
import socket
import subprocess
import sys
import tempfile
import termios
import time
import unittest
import unittest.mock
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import naut
from host.core.isolation import guest_command
from host.apps.terminal_service import SHELLS, Sessions, account_env, folder_of, profile_folder, spawn_pty
from host.apps import toolchain
from host.apps import gnome_desktop


class Terminal(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.root = toolchain.prefix(self.home).with_name("test-runtime")
        self.root.mkdir(mode=0o700, parents=True)
        (self.root/"bin").mkdir()
        (self.root/"bin/bash").symlink_to("/usr/bin/bash")
        toolchain.prefix(self.home).symlink_to(self.root.name)
        (self.root/"manifest.json").write_text(json.dumps({"glibc": os.confstr("CS_GNU_LIBC_VERSION")}))

    def test_runtime_is_local_to_the_pty(self):
        with patch.dict(os.environ, {"UNRELATED_SECRET":"sample", "LD_PRELOAD":"sample"}):
            env = account_env(self.home)
        self.assertEqual(env["PATH"].split(":")[0], str(self.root/"bin"))
        self.assertEqual(env["LD_LIBRARY_PATH"], str(self.root/"lib"))
        self.assertEqual(env["SSL_CERT_FILE"], str(self.root/"etc/ca-bundle.crt"))
        self.assertFalse(set(env) & {"DISPLAY","WAYLAND_DISPLAY","DBUS_SESSION_BUS_ADDRESS",
                                     "LD_PRELOAD","UNRELATED_SECRET","CODEX_HOME"})
        guest = guest_command("/private/display", ["/usr/bin/true"])
        self.assertNotIn("/run/console",guest)
        self.assertNotIn(str(self.root),guest)
        self.assertIn("--unshare-net",guest)
        self.assertEqual(gnome_desktop.FAVORITES, ["firefox.desktop", "org.gnome.Terminal.desktop",
                                                 "org.gnome.Nautilus.desktop"])

    def test_model_menu_is_local_bounded_and_fresh(self):
        session=Sessions()
        def read(reply):
            left,right=socket.socketpair(type=socket.SOCK_SEQPACKET)
            with left,patch("host.ai.assistant_service.api",side_effect=[reply]),patch.dict(os.environ,HOME=str(self.home)):
                left.settimeout(2)
                with right:
                    left.send(b"models")
                    session.handle(right)
                session.catalog.join(2)
                return left.recv(32768)
        entries=[{"name":s} for s in ("demo:1","demo:1","org/model:1.2-beta","+x","a b","a'b","a\nb","--help","a;id","x"*193)]
        entries+=[{"name":"hosted","remote_host":"elsewhere"},{"name":"cloud","remote_model":"test"}]
        self.assertEqual(read({"models":entries}),b"models\ndemo:1\norg/model:1.2-beta")
        self.assertEqual(read({"models":[]}),b"models")
        self.assertEqual(read(ConnectionRefusedError()),b"")
        self.assertEqual(len(read({"models":[{"name":f"local:{i}"} for i in range(200)]}).splitlines()),129)

    def test_ollama_service_and_stale_model(self):
        for name,body in {
            "systemctl":'case $1 in is-active) test -f active;; start) test ! -f denied && touch active;; esac',
            "ollama":'case $1 in list) echo demo:1;; show) test "$2" = demo:1;; esac'
        }.items():
            path=self.root/"bin"/name
            path.write_text('#!/bin/bash\necho "${0##*/} $*" >> calls\n'+body+'\n')
            path.chmod(0o700)
        child,fd=spawn_pty(self.home)
        self.addCleanup(child.wait)
        self.addCleanup(child.kill)
        self.addCleanup(os.close,fd)
        os.write(fd,b"touch denied; nautica-ollama || echo refused; rm denied; nautica-ollama; nautica-ollama; nautica-ollama gone; nautica-ollama demo:1; exit\n")
        child.wait(timeout=4)
        self.assertEqual((self.home/"calls").read_text().splitlines(),
            ["systemctl is-active --quiet ollama.service","systemctl start ollama.service"]*2+
            ["ollama list","systemctl is-active --quiet ollama.service","ollama list",
             "ollama show gone","ollama show demo:1","ollama run demo:1"])

    def test_no_command_strings(self):
        session = Sessions()
        with patch.dict(os.environ, HOME=str(self.home)), patch("host.apps.terminal_service.subprocess.Popen") as launch:
            for packet in (b"bash", b"shell -i", b"gnome\0", b"codex", b"gnome;ls", b"shell\n"):
                left,right=socket.socketpair(type=socket.SOCK_SEQPACKET)
                with left,right,self.assertRaises(PermissionError):
                    left.send(packet)
                    session.handle(right)
            launch.assert_not_called()

    def test_independent_ttys_and_resize(self):
        for r,c in ((24,109),(34,132)):
            child,fd=spawn_pty(self.home)
            try:
                termios.tcsetwinsize(fd,(r,c))
                os.write(fd,b"test -t 0 && test -t 1 && stty size; echo ok-$TERM_PROGRAM; exit\n")
                output=b""
                until=time.monotonic()+5
                while time.monotonic()<until and select.select([fd],[],[],1)[0]:
                    try:
                        chunk=os.read(fd,4096)
                    except OSError:
                        break
                    if not chunk: break
                    output+=chunk
                self.assertEqual(child.wait(timeout=2),0)
                self.assertIn(f"{r} {c}".encode(),output)
                self.assertIn(b"ok-Pacific-Native",output)
                self.assertNotIn(b"no job control",output)
            finally:
                os.close(fd)
                if child.poll() is None:
                    child.kill()
                    child.wait()

    def test_prompt_tells_what_runs(self):
        """The window's title and the question before closing go by these marks."""
        child,fd=spawn_pty(self.home)
        try:
            output=b""
            for line,end in ((b"/usr/bin/true  'a b'; :\n",b"133;C;true\x07"),(b"cd /usr\n",b"]2;usr\x07"),(b"exit\n",b"133;C;exit\x07")):
                os.write(fd,line)
                until=time.monotonic()+5
                while end not in output and time.monotonic()<until and select.select([fd],[],[],1)[0]:
                    output+=os.read(fd,4096)
                self.assertIn(end,output)
            self.assertIn(b"]133;A\x07",output)
        finally:
            os.close(fd)
            child.kill()
            child.wait()

    def test_prompt_tracks_branch_and_status_without_changing_output(self):
        (self.root/"bin/git").symlink_to("/usr/bin/git")
        project=self.home/"Test folder"
        subprocess.run(["git","init","-q","-b","$(touch${IFS}oops)",project],check=True)
        child,fd=spawn_pty(self.home)
        def prompt(line="",color=36):
            if line: os.write(fd,line.encode()+b"\n")
            end=f"\033[0;19;{color}m>\033[0m ".encode()
            output=b""
            until=time.monotonic()+4
            # SIGWINCH can repaint the old prompt before the command runs.
            mark=b"\033]133;C;" if line else b"\033]133;A"
            while time.monotonic()<until and select.select([fd],[],[],1)[0]:
                output+=os.read(fd,4096)
                if end in output.partition(mark)[2]: return output.partition(mark)[2].decode()
            self.fail(output)
        try:
            self.assertIn("\033[0;19;34m📁",prompt())
            prompt("ls > names")
            self.assertEqual((self.home/"names").read_text(),"Test folder\nnames\n")
            result=prompt("cd 'Test folder'")
            self.assertIn("~/Test folder",result)
            self.assertIn("🌿 \033[10m$(touch${IFS}oops)",result)
            self.assertFalse((project/"oops").exists())
            prompt("false",31)
            self.assertIn("status=1\r\n",prompt("echo status=$?"))
            termios.tcsetwinsize(fd,(24,45))
            self.assertNotIn("🌿",prompt("true"))
        finally:
            os.close(fd)
            child.kill()
            child.wait()

    def test_completion_guide_history_and_paste(self):
        (self.home/"Two words").touch()
        (self.home/".bashrc").write_text("touch unexpected")
        child,fd=spawn_pty(self.home)
        self.addCleanup(child.wait)
        self.addCleanup(child.kill)
        self.addCleanup(os.close,fd)
        def send(keys,mark,after=None):
            if keys:os.write(fd,keys)
            data=b""
            limit=time.monotonic()+3
            while mark not in (data.partition(after)[2] if after else data) and time.monotonic()<limit and select.select([fd],[],[],1)[0]:
                data+=os.read(fd,8192)
            self.assertIn(mark,data.partition(after)[2] if after else data)
            return data
        prompt=b">\033[0m "
        self.assertIn(b"completes names",send(b"",prompt))
        # Readline records the completed buffer without executing it.
        send(b"bind -x '\"\\C-g\":echo \"$READLINE_LINE\" > captured; READLINE_LINE=; echo captured-ok'\n",prompt)
        def buffer(keys,value):
            send(keys+b"\x07",b"captured-ok")
            self.assertEqual((self.home/"captured").read_text(),value+"\n")
        buffer(b"nautica-he\t","nautica-help ")
        buffer(b"git stat\t","git status ")
        buffer(b"pacman -Qk\t","pacman -Qkk ")
        buffer(b"pacific-native ter\t","pacific-native terminal ")
        buffer(b"git sta\033[Z","git status ")
        buffer(b"echo two\033[1;5Done ","echo one two")
        buffer(b"ls Tw\t",r"ls Two\ words ")
        buffer(b"git add Tw\t",r"git add Two\ words ")
        self.assertIn(b"stash",send(b"git st\t",b"status"))
        send(b"\x07",b"captured-ok")
        send(b"echo kept\033OP",b"Show this guide")
        self.assertIn(b"kept\r\n",send(b"\n",prompt,b"133;C;").split(b"133;C;")[-1])
        send(b"true\n",prompt)
        buffer(b"echo k\033[A","echo kept")
        send(b"\033[200~touch unexpected\n\033[201~",b"unexpected")
        send(b"\x07",b"captured-ok")
        self.assertEqual((self.home/"captured").read_text(),"touch unexpected\n\n")
        self.assertFalse((self.home/"unexpected").exists())

    def test_every_window_gets_a_shell(self):
        session=Sessions()
        made=[]
        def shell(home):
            child=unittest.mock.Mock(poll=lambda:None)
            made.append(child)
            return child,os.open("/dev/null",os.O_RDONLY)
        def ask():
            left,right=socket.socketpair(type=socket.SOCK_SEQPACKET)
            with left,right:
                left.send(b"shell")
                session.handle(right)
                data,fds,_,_=socket.recv_fds(left,4096,1)
                for fd in fds: os.close(fd)
                return data
        with patch.dict(os.environ,HOME=str(self.home)),patch("host.apps.terminal_service.spawn_pty",shell):
            pty=b"pty\0"+os.fsencode(self.home/".local/share/pacific-native")
            self.assertEqual({ask() for _ in range(SHELLS)},{pty})
            self.assertEqual(ask(),b"full")
            made[4].poll=lambda:0
            self.assertEqual(ask(),pty)
        self.assertEqual((len(made),len(session.shells)),(SHELLS+1,SHELLS))

    def test_profile_starts_sh_in_a_literal_folder(self):
        path=self.home/"Work with spaces; literal"
        path.mkdir()
        self.assertEqual(profile_folder(self.home,str(path)),path)
        native=self.home/".local/share/pacific-native/Pictures"
        native.mkdir(parents=True)
        self.assertEqual(profile_folder(self.home,"/run/native-data/Pictures"),native)
        child,fd=spawn_pty(self.home,profile_folder(self.home,"~/"+path.name),"sh")
        try:
            os.write(fd,b'printf "SHELL=%s FOLDER=%s\\n" "$0" "$PWD"; exit\n')
            output=b""
            until=time.monotonic()+5
            while time.monotonic()<until and select.select([fd],[],[],1)[0]:
                try:chunk=os.read(fd,4096)
                except OSError:break
                if not chunk:break
                output+=chunk
            self.assertEqual(child.wait(timeout=2),0)
            self.assertIn(b"SHELL=sh FOLDER="+os.fsencode(path),output)
            self.assertNotIn(b"nautica-help",output)
        finally:
            os.close(fd)
            if child.poll() is None:child.kill();child.wait()

    def test_profile_rejects_commands_and_invalid_folders(self):
        (self.home/"outside").symlink_to("/etc")
        (self.home/"file").touch()
        for value in ("~/outside","/etc","~/missing","~/file","relative","~/..","~\nls"):
            with self.assertRaises((ValueError,OSError)):profile_folder(self.home,value)
        with patch.dict(os.environ,HOME=str(self.home)),patch("host.apps.terminal_service.subprocess.Popen") as launch:
            for packet in (b"profile\nbash -c pwd\n~",b"profile\n/usr/bin/sh\n~",b"profile\nbash"):
                left,right=socket.socketpair(type=socket.SOCK_SEQPACKET)
                with left,right,self.assertRaises(PermissionError):
                    left.send(packet)
                    Sessions().handle(right)
            left,right=socket.socketpair(type=socket.SOCK_SEQPACKET)
            with left,right:
                left.send(b"profile\nbash\n~/outside")
                Sessions().handle(right)
                self.assertEqual(left.recv(80),b"folder")
            launch.assert_not_called()

    def test_a_folder_from_finder(self):
        root = self.home/".local/share/pacific-native"
        (root/"Documents/My Work").mkdir(parents=True)
        (root/"Documents/file.txt").write_text("x")
        (root/"out").symlink_to("/etc")
        self.assertEqual(folder_of(self.home, b"Documents/My Work"), (root/"Documents/My Work").resolve())
        for wrong in (b"../..", b"/etc", b"out", b"Documents/file.txt", b"missing"):
            with self.assertRaises((OSError, ValueError)):
                folder_of(self.home, wrong)

    def test_shared_finder_folder_starts_inside_checked_directory(self):
        from host.files import variants_service as v
        folder=self.home/"Documents/Review notes"
        folder.mkdir(parents=True)
        (self.home/"Documents/Alias").symlink_to(folder)
        sharing=v.Controller(self.home,there=True)
        sessions=Sessions(sharing)
        request=b"Pacific-Hybrid/Documents/Review notes"
        for mode in ("off","read"):
            sharing.mode=mode
            with self.assertRaises(PermissionError):sessions.shell(self.home,request)
        sharing.mode="write"
        for suffix in (b"",b"Documents/../Documents",b"Documents/Alias",b"Applications",b"Documents/.private"):
            with self.assertRaises((OSError,v.Problem)):
                sessions.shell(self.home,b"Pacific-Hybrid/"+suffix)
        child,master=sessions.shell(self.home,request)
        try:
            self.assertTrue(Path(f"/proc/{child.pid}/cwd").samefile(folder))
        finally:
            os.close(master)
            child.kill()
            child.wait()

    def test_different_libc_requires_refresh(self):
        (self.root/"manifest.json").write_text('{"glibc":"other"}')
        with self.assertRaises(OSError):
            account_env(self.home)
