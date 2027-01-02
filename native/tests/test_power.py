"""Sleep, restart and shut down. logind is played here: nothing in this file can reach the real one."""
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import naut
from host.system import power_service as p


class Power(unittest.TestCase):
    def setUp(self):
        self.enterContext(mock.patch.object(p.subprocess, "run", side_effect=AssertionError("the real logind")))
        self.place = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.asked, self.answers = [], {}

    def controller(self, **env):
        def ask(*words):
            self.asked.append(words)
            return self.answers.get(words[0], 's "yes"' if words[0].startswith("Can") else "")
        with mock.patch.dict(os.environ, env):
            for name in {"PACIFIC_TEST", "PACIFIC_NATIVE_SEAT"}-set(env):
                os.environ.pop(name, None)
            made = p.Controller(ask)
        made.open(self.place)
        made.starting.join()
        self.asked.clear()
        return made

    def actions(self):
        return [w for w in self.asked if not w[0].startswith("Can")]

    def test_each_wish_once_and_without_a_password_box(self):
        c = self.controller(PACIFIC_NATIVE_SEAT="1")
        self.assertEqual((self.place/"status").read_text(), "power\tyes\tyes\tyes\t\n")
        for n, (wish, method) in enumerate((("sleep", "Suspend"), ("restart", "Reboot"), ("shutdown", "PowerOff"))):
            self.asked.clear()
            self.assertEqual(c.handle(f"{wish} {n}".encode(), lambda: False), f"power\tyes\tyes\tyes\t{wish} {n} done\n")
            self.assertEqual(self.actions(), [(method, "b", "false")])

    def test_a_no_stays_a_no(self):
        for answer in ('s "no"', 's "challenge"', 's "na"', None):
            self.answers = {"CanReboot": answer}
            c = self.controller(PACIFIC_NATIVE_SEAT="1")
            self.assertEqual(c.handle(b"restart 1", lambda: False), "power\tyes\tno\tyes\trestart 1 failed\n")
            self.assertEqual(self.actions(), [])

    def test_a_refusal_is_told(self):
        self.answers = {"PowerOff": None}
        self.assertTrue(self.controller(PACIFIC_NATIVE_SEAT="1").handle(b"shutdown 7", lambda: False).endswith("\tshutdown 7 failed\n"))

    def test_nothing_happens_in_a_window_or_a_test(self):
        c = self.controller()
        self.assertEqual(c.handle(b"restart 1", lambda: False), "power\tno\tno\tno\trestart 1 failed\n")
        c = self.controller(PACIFIC_TEST="1", PACIFIC_NATIVE_SEAT="1")
        self.assertTrue(c.handle(b"restart 1", lambda: False).endswith("done\n"))
        self.assertEqual(self.asked, [])

    def test_only_exact_wishes(self):
        c = self.controller(PACIFIC_NATIVE_SEAT="1")
        for packet in (b"", b"restart", b"restart x", b"halt 1", b"Reboot 1", b"restart 1 1", b"restart 1234567890", b"\xff 1"):
            self.assertRaises(ValueError, c.handle, packet, lambda: False)
        self.assertRaises(ValueError, c.handle, b"restart 1", lambda: True)
        self.assertEqual(self.actions(), [])

    def test_leaves_the_battery_its_folder(self):
        """isolation.battery_inputs puts files into /run/power, so no service may cover that folder."""
        source = (Path(p.__file__).parents[2]/"start.py").read_text()
        self.assertIn('("ending",power_service.Controller())', source)
        self.assertNotIn('("power",', source)


if __name__ == "__main__":
    unittest.main()
