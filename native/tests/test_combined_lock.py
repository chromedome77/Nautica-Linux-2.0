"""A saved lock style and a custom timeout can arrive together at sign-in."""
from pathlib import Path
import sys, unittest
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import naut
from host.desktop import lock_service as lock


class CombinedLock(unittest.TestCase):
    def test_independent_style_and_timeout(self):
        start = Mock(side_effect=lambda *args, **kwargs: Mock())
        controller = lock.Controller(start)
        controller.watch()
        with patch.object(lock, "apply_look") as look:
            controller.handle(b"after 180;look 222;", lambda: False)
            look.assert_called_once_with(b"222")
            self.assertEqual(start.call_args.args[0][5], "10800")
            watcher = controller.process
            controller.handle(b"look 999;after 0;look 101;after 180;", lambda: False)
            self.assertEqual(look.call_count, 2)
            look.assert_called_with(b"101")
            self.assertIs(controller.process, watcher)
            watcher.terminate.assert_not_called()
