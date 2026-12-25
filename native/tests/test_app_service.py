"""All launches are simulated. No host app, account or service is modified."""
import os
from pathlib import Path
import plistlib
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
        self.controller.policy = service.Policy(self.root)
        self.addCleanup(self.controller.close)
        self.fill_screen = service.fill_screen
        for mock in [patch.object(service,"audit"),patch.object(service,"fill_screen"),patch.object(service,"display",return_value="/private/wayland"),
                     patch.object(service,"trusted",side_effect=lambda path,program=True:str(path)),patch.dict(os.environ,
                         XDG_RUNTIME_DIR=tmp.name,PACIFIC_TEST="0",LD_PRELOAD="untrusted",DISPLAY=":99")]:
            mock.start()
            self.addCleanup(mock.stop)

    def ask(self, packet):
        return self.controller.handle(packet.encode(),lambda:False).splitlines()[0].split("\t")

    def approve(self, action, key="steam"):
        kind,nonce = self.ask(f"{action} {key}")
        self.assertEqual(kind,action)
        self.assertEqual(len(nonce),32)
        return self.ask(f"confirm {key} {nonce}")[0]

    def test_no_ambient_authority(self):
        with patch.object(service.subprocess,"Popen") as spawn:
            for bad in ("open steam","allow steam -silent","allow /usr/bin/steam","allow foot","allow dbus",
                        "allow mpv;id","allow python","allow sshd","open networkmanager","confirm steam fake",
                        "allow steam\n","autostart steam","allow ../steam","allow mpv file"):
                self.assertEqual(self.ask(bad)[0],"denied")
            self.assertFalse(self.controller.policy.path.exists())
            for key in service.PROFILES:
                with self.assertRaises(PermissionError):
                    resolve("portal "+key)
            spawn.assert_not_called()

    def test_persistence_revoke_expiry_replay(self):
        nonce = self.ask("allow steam")[1]
        self.assertEqual(self.ask("confirm blender "+nonce)[0],"denied")
        self.assertEqual(self.ask("confirm steam "+nonce)[0],"denied")
        nonce = self.ask("allow steam")[1]
        with patch.object(service.time,"monotonic",return_value=10**12):
            self.assertEqual(self.ask("confirm steam "+nonce)[0],"denied")
        self.assertEqual(self.approve("allow"),"allowed")
        self.assertEqual(service.Policy(self.root).read(),{"steam":"/usr/bin/steam"})
        self.assertEqual(self.controller.policy.path.stat().st_mode & 0o777,0o600)
        nonce = self.ask("open steam")[1]
        service.Policy(self.root).set("steam",None)
        self.assertEqual(self.ask("confirm steam "+nonce)[0],"denied")
        self.assertEqual(self.ask("open steam")[0],"denied")

    def test_only_fixed_commands_and_private_compositor(self):
        with patch.object(service.subprocess,"Popen") as spawn:
            self.assertEqual(self.approve("allow"),"allowed")
            spawn.assert_not_called()
            spawn.return_value.poll.return_value=None
            self.assertEqual(self.approve("open"),"started")
            args = spawn.call_args.args[0]
            self.assertEqual(args[0],"/usr/bin/labwc")
            self.assertTrue(args[-1].endswith(" -- /usr/bin/steam"))
            self.assertNotIn("shell",spawn.call_args.kwargs)
            env = spawn.call_args.kwargs["env"]
            self.assertFalse(set(env)&{"LD_PRELOAD","DISPLAY","DBUS_SESSION_BUS_ADDRESS","WAYLAND_SOCKET"})
            self.assertEqual(env["WLR_XWAYLAND"],"/usr/bin/Xwayland")
            self.assertNotEqual(env["XDG_RUNTIME_DIR"],str(self.root))
            self.assertEqual(self.ask("revoke steam")[0],"revoked")
            self.assertEqual(self.ask("open steam")[0],"denied")
            spawn.return_value.terminate.assert_not_called()
            spawn.return_value.poll.return_value=0
            spawn.assert_called_once()

    def test_running_apps_and_the_second_try(self):
        with patch.object(service.subprocess,"Popen") as spawn, patch.object(service,"raise_window") as front, patch.object(service,"stop"):
            spawn.return_value.poll.return_value=None
            self.assertEqual(self.ask("show mpv")[0],"refresh")
            front.assert_not_called()
            self.assertEqual(self.approve("allow","mpv"),"allowed")
            self.assertEqual(self.approve("open","mpv"),"started")
            rows={r.split("\t")[0]:r.split("\t") for r in self.controller.handle(b"show mpv",lambda:False).splitlines()[1:]}
            self.assertEqual((rows["mpv"][4],rows["blender"][4]),("1","0"))
            self.assertEqual((rows["hybrid-disks"][5],rows["mpv"][5]),("1","0"))
            self.assertIn("mpv",front.call_args.args[0])
            self.assertIsNone(self.controller.handle(b"timeout",lambda:False))
            # It fails at once: once more, now with X11 around it. A second failure ends it.
            spawn.return_value.poll.return_value=spawn.return_value.returncode=1
            self.assertIsNone(self.controller.handle(b"timeout",lambda:False))
            self.assertEqual(spawn.call_count,2)
            self.assertEqual(spawn.call_args.args[0][0],"/usr/bin/labwc")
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

    def test_invalid_plist_paths_and_bundle_change(self):
        root=self.root/"Applications"
        binary=root/service.PROFILES["citrix"].program
        binary.parent.mkdir(parents=True)
        binary.write_bytes(b"first")
        binary.chmod(0o700)
        with patch.object(service.subprocess,"Popen") as spawn:
            self.assertEqual(self.approve("allow","citrix"),"allowed")
            binary.write_bytes(b"changed")
            self.assertEqual(self.approve("open","citrix"),"changed")
            binary.with_name("link").symlink_to(binary)
            with self.assertRaises(PermissionError):
                service.bundle(self.root)
            path=self.controller.policy.path
            path.write_bytes(plistlib.dumps({"Version":1,"Allowed":{"steam":"/bin/sh"}},fmt=plistlib.FMT_BINARY))
            self.assertEqual(self.ask("open steam")[0],"error")
            path.unlink()
            path.symlink_to(binary)
            self.assertEqual(self.ask("allow steam")[0],"error")
            spawn.assert_not_called()

    def test_pacific_apps_keep_fixed_arguments(self):
        with patch.object(service.subprocess,"Popen") as spawn:
            spawn.return_value.poll.return_value=None
            for key in ("hybrid-disks","hybrid-keychain"):
                self.assertEqual(self.approve("allow",key),"allowed")
                self.controller.next_launch=0
                self.assertEqual(self.approve("open",key),"started")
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
        # Consent for one app never opens another that shares its program.
        self.assertEqual(self.ask("open hybrid-console")[0],"denied")
        self.assertEqual(len({p.grant for p in service.PROFILES.values()}),len(service.PROFILES))
        self.assertEqual([k for k,p in service.PROFILES.items() if p.bus],["hybrid-imagecapture","hybrid-keychain"])
        path=self.controller.policy.path
        path.write_bytes(plistlib.dumps({"Version":1,"Allowed":{"hybrid-disks":service.PROFILES["hybrid-console"].grant}},
                                        fmt=plistlib.FMT_BINARY))
        self.assertEqual(self.ask("open hybrid-disks")[0],"error")

    def test_replaced_app_does_not_block_the_others(self):
        path=self.controller.policy.path
        self.approve("allow","hybrid-disks")
        saved=plistlib.loads(path.read_bytes())["Allowed"]
        path.write_bytes(plistlib.dumps({"Version":1,"Allowed":{**saved,"hybrid-photoedit":"anything"}},fmt=plistlib.FMT_BINARY))
        self.assertEqual(self.controller.policy.read(),saved)

    def test_missing_module_is_unavailable(self):
        def absent(path,program=True):
            if str(path).endswith("imagecapture.py"):
                raise FileNotFoundError
            return str(path)
        with patch.object(service,"trusted",side_effect=absent):
            rows=self.controller.handle(b"list",lambda:False).splitlines()[1:]
        states={row.split("\t")[0]:row.split("\t")[2:] for row in rows}
        self.assertEqual(states["hybrid-imagecapture"][:2],["missing","Pacific"])
        self.assertEqual(states["hybrid-photos"][:2],["no","Pacific"])
