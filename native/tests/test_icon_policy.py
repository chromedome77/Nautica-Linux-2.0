import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.core import access
from host.system import hardware_service as hardware

class IconPolicy(unittest.TestCase):
    def test_separate_destinations_and_safe_default(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(access,"ICON_POLICY",Path(tmp)/"icons"), patch.object(access,"POLICY",Path(tmp)/"auth"):
            access.write_policy("High")
            for bad in ("../evil","icons-/usr/share","icons-Off","icons-WHITE","icons-WhiteSur\n"):
                with self.assertRaises(ValueError):
                    access.write_policy(bad)
            self.assertFalse(access.ICON_POLICY.exists())
            for pack in access.THEMES:
                access.write_policy("icons-"+pack)
                with patch.object(access,"trusted",return_value=True):
                    self.assertEqual(access.icon_theme(),pack)
                if os.getuid()!=0:
                    self.assertEqual(access.icon_theme(),"WhiteSur")
            self.assertEqual(access.POLICY.read_text(),"High\n")
            access.ICON_POLICY.unlink()
            access.ICON_POLICY.symlink_to(access.POLICY)
            self.assertEqual(access.icon_theme(),"WhiteSur")

    def test_native_seat_uses_a_fixed_host_approval_window(self):
        with patch.dict(os.environ,{"PACIFIC_TEST":"0","PACIFIC_NATIVE_SEAT":"1","LD_PRELOAD":"unused"}), \
             patch.object(access,"admin",return_value=True),patch.object(access,"available",return_value=True), \
             patch.object(access.subprocess,"run") as run:
            self.assertFalse(access._request("../program"))
            run.assert_not_called()
            run.return_value.returncode=126
            self.assertFalse(access.change_icons("Tela-circle"))
            self.assertEqual(run.call_args.args[0],["/usr/bin/foot","--config=/dev/null",
                "--title=Pacific Administrator Approval","/usr/bin/pkexec",str(access.HELPER),"icons-Tela-circle"])
            self.assertNotIn("LD_PRELOAD",run.call_args.kwargs["env"])

    def test_denied_role_stale_requests_and_cancel(self):
        with patch.object(access,"admin",return_value=False) as admin, patch.object(access,"available",return_value=True), \
             patch.object(access.subprocess,"run") as run, patch.dict(os.environ,{"PACIFIC_TEST":"0"}):
            controller=hardware.Controller()
            controller.handle(b"refresh\ticons")
            request=lambda choice: f"{controller.token}\ticons\t0\t{choice}".encode()
            old=request("Tela-circle")
            self.assertFalse(access.change_icons("Tela-circle"))
            controller.handle(old)
            admin.return_value=True
            controller.handle(old)
            for invalid in ("Off","../danger"):
                controller.handle(b"refresh\ticons")
                controller.handle(request(invalid))
            run.assert_not_called()
            controller.handle(b"refresh\ticons")
            run.return_value.returncode=126
            answer=controller.handle(request("Tela-circle"))
            self.assertIn("Couldn’t apply",answer)
            run.assert_called_once()
            self.assertEqual(run.call_args.args[0],["/usr/bin/pkexec","--disable-internal-agent",str(access.HELPER),"icons-Tela-circle"])
