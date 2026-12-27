"""No host privileges or real account changes during policy tests."""
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch
import os
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
import naut
from host.core import access
from host.system import hardware_service as hardware
from host.network import network_service as network
from host.network import firewall_service as firewall

class Access(unittest.TestCase):
    def test_roles_from_os_only(self):
        with patch.object(access.pwd,"getpwuid",return_value=SimpleNamespace(pw_name="example",pw_gid=100)), \
             patch.object(access.grp,"getgrnam",return_value=SimpleNamespace(gr_gid=99)), \
             patch.object(os,"getgrouplist",return_value=[100]) as groups:
            self.assertFalse(access.admin(1234))
            groups.return_value=[100,99]
            self.assertTrue(access.admin(1234))
            groups.side_effect=KeyError
            self.assertFalse(access.admin(1234))

    def test_no_user_policy_override(self):
        with tempfile.TemporaryDirectory() as tmp,patch.object(access,"POLICY",Path(tmp)/"rights"):
            self.assertEqual(access.level(),"High")
            fake=Path(tmp)/"fake"
            fake.write_text("Off\n")
            access.POLICY.symlink_to(fake)
            self.assertEqual(access.level(),"High")
            for value in access.LEVELS:
                access.write_policy(value)
                if os.getuid()!=0:
                    self.assertEqual(access.level(),"High")
                with patch.object(access,"trusted",return_value=True):
                    self.assertEqual(access.level(),value)
            self.assertEqual(fake.read_text(),"Off\n")

    def test_standard_cannot_mutate_host(self):
        with patch.object(access,"admin",return_value=False),patch.object(access,"available",return_value=True),\
             patch.object(access.subprocess,"run") as run:
            self.assertFalse(access.change("Off"))
            self.assertFalse(hardware.devices("privacy"))
            self.assertIn("Admin",firewall.authorize(["on"]))
            self.assertIn("Admin",network.apply(["connection","modify"]))
            self.assertIn("Admin",network.apply(["create"]))
            run.assert_not_called()

    def test_token_and_fresh_auth_required(self):
        with patch.object(access,"admin",return_value=True),patch.object(access,"available",return_value=True),\
             patch.object(access.subprocess,"run",return_value=SimpleNamespace(returncode=126)) as run,\
             patch.dict(os.environ,{"PACIFIC_TEST":"0"}):
            c=hardware.Controller()
            c.handle(b"refresh\tprivacy")
            c.handle(b"bad\tprivacy\t0\tOff")
            self.assertFalse(access.change("invalid"))
            run.assert_not_called()
            self.assertFalse(access.change("Off"))
            self.assertEqual(run.call_args.args[0],["/usr/bin/pkexec","--disable-internal-agent",str(access.HELPER),"Off"])
        actions=ET.parse(ROOT/"local.pacific.access.policy").findall("action")
        self.assertEqual(len(actions),6)
        self.assertEqual({next(a.text for a in item.findall("annotate") if a.get("key").endswith(".argv1")) for item in actions},
                         set(access.LEVELS+access.ICON_ACTIONS))
        for action in actions:
            self.assertEqual(action.findtext("defaults/allow_active"),"auth_admin")
            self.assertEqual(action.findtext("defaults/allow_inactive"),"no")
            self.assertEqual(action.findtext("defaults/allow_any"),"no")
