"""Desktop selection for the command-line browser check. Never connect to a real seat."""
import os
from pathlib import Path
import runpy
import sys
import unittest
from unittest.mock import Mock,patch

tool=Path(__file__).resolve().parents[2]/"tools/pacific-check-browser"

@unittest.skipUnless(Path("/usr/lib/pacific-shell/pacificpilot").is_dir(),"requires Pilot")
class BrowserCheck(unittest.TestCase):
    def test_current_display_is_explicit_and_scoped(self):
        with patch.object(sys,"path",list(sys.path)),patch.dict(os.environ,{},clear=True):
            current=runpy.run_path(str(tool))["current_display"]
            seat=Mock(return_value=Path("/test/display"))
            with patch.dict(current.__globals__,native_seat=seat,display=lambda:"/private/display"),patch.object(sys.stdin,"isatty",return_value=True):
                with self.assertRaises(RuntimeError):current()
                os.environ.update(TERM_PROGRAM="Pacific-Native",PACIFIC_TEST="1")
                with self.assertRaises(RuntimeError):current()
                os.environ["WAYLAND_DISPLAY"]="wayland-0"
                self.assertEqual(current(),"/private/display")
                del os.environ["WAYLAND_DISPLAY"],os.environ["PACIFIC_TEST"]
                with patch.object(sys.stdin,"isatty",return_value=False),self.assertRaises(RuntimeError):current()
                seat.assert_not_called()
                self.assertEqual(current(),"/test/display")
                seat.assert_called_once_with()
                seat.return_value=None
                with self.assertRaises(RuntimeError):current()
