from pathlib import Path
import sys, unittest
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import naut
from host.desktop import lock_service


class IdleDelay(unittest.TestCase):
    def test_three_hours_preserves_sleep_and_manual_lock(self):
        start = Mock(side_effect=lambda *a, **kw: Mock())
        controller = lock_service.Controller(start)
        controller.watch()
        old = controller.process
        controller.handle(b"after 180;", lambda: False)
        args = start.call_args.args[0]
        self.assertEqual(args[args.index("timeout")+1], "10800")
        lock = args[args.index("timeout")+2]
        self.assertEqual(args[-4:], ["before-sleep", lock, "lock", lock])
        old.terminate.assert_called_once()
        controller.handle(b"after 180;after 1441;after 0;", lambda: False)
        self.assertEqual(start.call_count, 2)
        with patch.object(lock_service, "lock", return_value=True) as now:
            controller.handle(b"now;", lambda: False)
            now.assert_called_once()
        controller.handle(b"after 60;", lambda: False)
        self.assertEqual(controller.minutes, 60)

    def test_custom_minutes_validate_before_replacing_the_watcher(self):
        start = Mock(side_effect=lambda *a, **kw: Mock())
        controller = lock_service.Controller(start)
        controller.watch()
        for minutes in (1, 37, 123, 1440):
            old = controller.process
            controller.handle(f"after {minutes};".encode(), lambda: False)
            self.assertEqual(controller.minutes, minutes)
            self.assertEqual(start.call_args.args[0][5], str(minutes*60))
            old.terminate.assert_called_once()
        for invalid in (b"0", b"1441", b"3.5", b"+10", b"-2", b" 20", b"9"*3000, b"1\n", b"009"):
            controller.handle(b"after "+invalid+b";", lambda: False)
        self.assertEqual(start.call_count, 5)
        controller.process.terminate.assert_not_called()
