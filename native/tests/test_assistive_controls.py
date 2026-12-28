from pathlib import Path
import os
import socket
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.desktop import accessibility as bridge


class AssistiveControls(unittest.TestCase):
    def setUp(self):
        directory=tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.setting=Path(directory.name)/".config/pacific-native/atspi"
        self.setting.parent.mkdir(parents=True)
        env=patch.dict(os.environ,HOME=directory.name,PACIFIC_TEST="0",PACIFIC_TEST_ATSPI="actions")
        env.start()
        self.addCleanup(env.stop)

    def test_default_invalid_and_link_are_off(self):
        self.assertIsNone(bridge.mode())
        for raw in (b"1",b"true",b"ACTIONS",b"actions on",b"actions"+b" "*14):
            self.setting.write_bytes(raw)
            self.assertIsNone(bridge.mode())
        self.setting.unlink()
        other=self.setting.with_name("other")
        other.write_bytes(b"actions")
        self.setting.symlink_to(other)
        self.assertIsNone(bridge.mode())
        command=["--"]
        with bridge.channel(command):
            self.assertEqual(command,["--"])

    def test_private_session_ignores_user_setting(self):
        self.setting.write_bytes(b"actions")
        os.environ["PACIFIC_TEST"]="1"
        for flag,expected in [("",None),("on",None),("1","on"),("actions","actions")]:
            os.environ["PACIFIC_TEST_ATSPI"]=flag
            self.assertEqual(bridge.mode(),expected)

    def test_only_explicit_action_mode_accepts_a_connection(self):
        for value,kind in [("on",socket.SOCK_DGRAM),("actions",socket.SOCK_SEQPACKET)]:
            self.setting.write_text(value+"\n")
            command=["--","renderer"]
            with patch.object(bridge.subprocess,"Popen") as launch,bridge.channel(command):
                endpoint=launch.call_args.kwargs["stdin"]
                self.assertEqual(endpoint.type,kind)
                self.assertEqual(endpoint.getsockopt(socket.SOL_SOCKET,socket.SO_ACCEPTCONN),int(value=="actions"))
                self.assertEqual(command[-5:],["--setenv","PACIFIC_ATSPI",value,"--","renderer"])
                address=Path(command[1])
                self.assertTrue(address.is_socket())
            self.assertFalse(address.exists())

    def test_adapter_start_failure_keeps_the_desktop_available(self):
        self.setting.write_text("actions")
        command=["--","renderer"]
        with patch.object(bridge.subprocess,"Popen",side_effect=OSError),bridge.channel(command):
            self.assertEqual(command,["--","renderer"])
