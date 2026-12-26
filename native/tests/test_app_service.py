"""All launches are simulated. No host app, account or service is modified."""
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import app_service as service
from broker import resolve


class Exceptions(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.controller = service.Controller()
        self.controller.home = self.root
        self.addCleanup(self.controller.close)
        self.fill_screen = service.fill_screen
        for mock in [patch.object(service,"audit"),patch.object(service,"fill_screen"),patch.object(service,"display",return_value="/private/wayland"),
                     patch.object(service,"trusted",side_effect=lambda path,program=True:str(path)),patch.dict(os.environ,
                         XDG_RUNTIME_DIR=tmp.name,PACIFIC_TEST="0",LD_PRELOAD="untrusted",DISPLAY=":99")]:
            mock.start()
            self.addCleanup(mock.stop)

    def ask(self, packet):
        return self.controller.handle(packet.encode(),lambda:False).splitlines()[0].split("\t")

    def test_no_ambient_authority(self):
        with patch.object(service.subprocess,"Popen") as spawn:
            for bad in ("open steam -silent","open /usr/bin/steam","open foot","open dbus","open mpv;id","open python","open sshd",
                        "open networkmanager","allow steam","confirm steam fake","open steam\n","autostart steam","open ../steam",
                        "open mpv file","open","steam","open shared-0000000000000000"):
                self.assertEqual(self.ask(bad)[0],"denied",bad)
            for key in service.PROFILES:
                with self.assertRaises(PermissionError):
                    resolve("portal "+key)
            with patch.dict(os.environ,PACIFIC_TEST="1"):
                self.assertEqual(self.ask("open steam")[0],"denied")
            spawn.assert_not_called()

    def test_only_fixed_commands_and_a_private_x_server(self):
        with patch.object(service.subprocess,"Popen") as spawn:
            spawn.return_value.poll.return_value=None
            self.assertEqual(self.ask("open steam")[0],"started")
            args = spawn.call_args.args[0]
            self.assertEqual(args[1:4],["-I",str(service.HERE/"x11_app.py"),str(service.HERE/"labwc")])
            self.assertEqual(args[-2:],["--","/usr/bin/steam"])
            self.assertNotIn("shell",spawn.call_args.kwargs)
            env = spawn.call_args.kwargs["env"]
            self.assertFalse(set(env)&{"LD_PRELOAD","DISPLAY","DBUS_SESSION_BUS_ADDRESS","WAYLAND_SOCKET"})
            self.assertEqual(env["WLR_XWAYLAND"],"/usr/bin/Xwayland")
            self.assertNotEqual(env["XDG_RUNTIME_DIR"],str(self.root))
            spawn.return_value.terminate.assert_not_called()
            spawn.return_value.poll.return_value=0
            spawn.assert_called_once()

    def test_running_apps_and_the_second_try(self):
        with patch.object(service.subprocess,"Popen") as spawn, patch.object(service,"raise_window") as front, patch.object(service,"stop"):
            spawn.return_value.poll.return_value=None
            self.assertEqual(self.ask("show mpv")[0],"refresh")
            front.assert_not_called()
            self.assertEqual(self.ask("open mpv")[0],"started")
            rows={r.split("\t")[0]:r.split("\t") for r in self.controller.handle(b"show mpv",lambda:False).splitlines()[1:]}
            self.assertEqual((rows["mpv"][4],rows["blender"][4]),("1","0"))
            self.assertEqual((rows["hybrid-disks"][5],rows["mpv"][5]),("1","0"))
            self.assertIn("mpv",front.call_args.args[0])
            self.assertIsNone(self.controller.handle(b"timeout",lambda:False))
            # It fails at once: once more, now with X11 around it. A second failure ends it.
            spawn.return_value.poll.return_value=spawn.return_value.returncode=1
            self.assertIsNone(self.controller.handle(b"timeout",lambda:False))
            self.assertEqual(spawn.call_count,2)
            self.assertIn(str(service.HERE/"x11_app.py"),spawn.call_args.args[0])
            self.assertTrue(self.controller.handle(b"timeout",lambda:False).startswith("refresh"))
            self.assertEqual((spawn.call_count,self.controller.children),(2,{}))

    def test_only_steam_fills_the_screen(self):
        env = service.command("steam","/usr/bin/steam",self.root,self.root)[1]
        with patch.object(service.threading,"Thread") as thread, patch.object(service.subprocess,"run") as run:
            self.assertFalse(self.fill_screen(service.PROFILES["mpv"],env))
            with patch.dict(os.environ,PACIFIC_NATIVE_SEAT="1"):
                self.assertFalse(self.fill_screen(service.PROFILES["steam"],env))
            thread.assert_not_called()
            self.assertTrue(self.fill_screen(service.PROFILES["steam"],env))
            thread.call_args.kwargs["target"]()
            self.assertEqual(run.call_args.args[0][-1],"Pacific Exception · Steam")
            self.assertFalse(set(run.call_args.kwargs["env"])&{"LD_PRELOAD","DISPLAY","DBUS_SESSION_BUS_ADDRESS"})
        with patch.object(service,"trusted",side_effect=PermissionError):
            self.assertFalse(self.fill_screen(service.PROFILES["steam"],env))

    def test_citrix_runs_from_a_private_copy(self):
        binary=self.root/"Applications"/service.PROFILES["citrix"].program
        binary.parent.mkdir(parents=True)
        binary.write_bytes(b"first")
        binary.chmod(0o700)
        with patch.object(service.subprocess,"Popen") as spawn, patch.object(service,"stop"):
            spawn.return_value.poll.return_value=None
            self.assertEqual(self.ask("open citrix")[0],"started")
            copy=Path(self.controller.children["citrix"][1].name)/service.PROFILES["citrix"].program
            self.assertEqual((copy.read_bytes(),copy.stat().st_mode&0o777),(b"first",0o700))
            self.controller.close()
            self.controller.next_launch=0
            spawn.reset_mock()
            # Not with a file that points elsewhere, and not one that others may change.
            link=binary.with_name("link")
            link.symlink_to(binary)
            self.assertEqual(self.ask("open citrix")[0],"denied")
            link.unlink()
            binary.chmod(0o777)
            self.assertEqual(self.ask("open citrix")[0],"denied")
            spawn.assert_not_called()

    def test_pacific_apps_keep_fixed_arguments(self):
        with patch.object(service.subprocess,"Popen") as spawn:
            spawn.return_value.poll.return_value=None
            for key in ("hybrid-disks","hybrid-keychain"):
                self.controller.next_launch=0
                self.assertEqual(self.ask("open "+key)[0],"started")
            # They open directly: no window server, and so no black window, around them.
            self.assertFalse(any("labwc" in word for call in spawn.call_args_list for word in call.args[0]))
            photo,keys=(" ".join(call.args[0]) for call in spawn.call_args_list)
            self.assertTrue(photo.endswith(" -I /usr/lib/pacific-shell/run.py disks"))
            self.assertIn("--config-file=",photo)
            self.assertTrue(keys.endswith(" -I /usr/lib/pacific-shell/run.py keychain"))
            self.assertIn(f"/run/user/{os.getuid()}/bus",keys)
            for call in spawn.call_args_list:
                self.assertNotIn("DBUS_SESSION_BUS_ADDRESS",call.kwargs["env"])
                self.assertEqual(call.kwargs["env"]["WAYLAND_DISPLAY"],"/private/wayland")
        self.assertEqual([k for k,p in service.PROFILES.items() if p.bus],["hybrid-imagecapture","hybrid-keychain"])

    def test_files_open_only_from_natives_folders_and_never_run(self):
        with tempfile.TemporaryDirectory() as home, patch.dict(os.environ,{"XDG_RUNTIME_DIR":home,"PACIFIC_TEST":"0"}):
            root=Path(home).resolve()/".local/share/pacific-native/Documents";root.mkdir(parents=True)
            (root/"My note.pdf").write_bytes(b"%PDF");(root/"a.zip").write_bytes(b"PK\x05\x06"+bytes(18));(root/"a.xyzzy").write_bytes(b"\0\1");(root/"run.sh").write_text("#!/bin/sh\n");(root/"a.py").write_text("x");(root/"a.exe").write_bytes(b"MZ\0\0");(root/"a.desktop").write_text("[Desktop Entry]\nType=Application\n");(root/"link.pdf").symlink_to(root/"a.zip");(Path(home)/"out.pdf").write_bytes(b"%PDF")
            c=service.Controller();c.home=Path(home).resolve()
            with patch.object(service,"display",return_value="wayland-9"),patch.object(c,"spawn") as spawn:
                for name in ("Documents","Documents/link.pdf","../../../out.pdf","/etc/x.pdf","Documents/none.pdf"):
                    c.next_launch=0;self.assertTrue(c.handle(("file "+name).encode(),lambda:False).startswith("unopened"),name)
                real,handler=service.subprocess.run,{}
                def run(args,**options):
                    if args[1]!="mime":
                        return real(args,**options)
                    app=handler.get(args[2])
                    return service.subprocess.CompletedProcess(args,0,f"Default application for “{args[2]}”: {app}\n" if app else f"No default applications for “{args[2]}”\n")
                with patch.object(service.subprocess,"run",side_effect=run):
                    def ask(name):
                        c.next_launch=0;return c.handle(("file Documents/"+name).encode(),lambda:False).split("\n")[0]
                    for name in ("run.sh","a.py","a.exe","a.desktop"):
                        self.assertEqual(ask(name),"program",name)
                    self.assertEqual((ask("a.zip"),ask("a.xyzzy")),("unknown","unknown"))
                    handler["application/zip"]="local.pacific.RunScript.desktop"
                    self.assertEqual(ask("a.zip"),"program")
                    spawn.assert_not_called()
                    handler.update({"application/zip":"zip.desktop","application/pdf":"pdf.desktop"})
                    for name in ("a.zip","My note.pdf"):
                        self.assertEqual(ask(name),"refresh")
                        self.assertEqual(spawn.call_args.args[0],["/usr/bin/gio","open",str(root/name)])

    def test_missing_module_is_unavailable(self):
        def absent(path,program=True):
            if str(path).endswith("imagecapture.py"):
                raise FileNotFoundError
            return str(path)
        with patch.object(service,"trusted",side_effect=absent):
            rows=self.controller.handle(b"list",lambda:False).splitlines()[1:]
        states={row.split("\t")[0]:row.split("\t")[2:] for row in rows}
        self.assertEqual(states["hybrid-imagecapture"][:2],["missing","Pacific"])
        self.assertEqual(states["hybrid-photos"][:2],["yes","Pacific"])
