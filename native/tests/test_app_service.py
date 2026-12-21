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
import processes
from broker import resolve
from registry import authorize_guest


class Exceptions(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.controller = service.Controller()
        self.controller.home = self.root
        self.controller.policy = service.Policy(self.root)
        self.addCleanup(self.controller.close)
        for mock in [patch.object(service,"audit"),patch.object(service,"display",return_value="/private/wayland"),
                     patch.object(service,"trusted",side_effect=str),patch.dict(os.environ,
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
                    authorize_guest(key)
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

    def test_process_rows_have_no_arguments(self):
        raw = b"21 (na)me\t\nbad) S "+b" ".join(str(i).encode() for i in range(4,26))
        self.assertEqual(processes.process(raw),("na)me??bad",22,29,24*processes.PAGE,20))
        controller=processes.Controller()
        data = controller.handle(b"sample",lambda:False)
        self.assertLess(len(data),1024*1024)
        self.assertTrue(all(len(row.split("\t"))==6 for row in data.splitlines()[1:]))
        self.assertEqual(controller.handle(b"kill 123",lambda:False),"error\n")
        self.assertEqual(controller.handle(b"sample",lambda:False),data)
