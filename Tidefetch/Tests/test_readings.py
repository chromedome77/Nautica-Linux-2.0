import os
from pathlib import Path
import platform
import runpy
import subprocess
from unittest import TestCase
from unittest.mock import patch

import readings
from identity import THEMES

COMMAND = Path(readings.__file__).parent/"tidefetch"


class ReadingsTests(TestCase):
    def test_partial_data(self):
        with patch.object(readings, "probe", return_value={}):
            info = readings.snapshot()
        self.assertIn(platform.release(), info.system[1].value)
        self.assertIn("CPU", [row.name for row in info.hardware])
        self.assertEqual([r.name for r in info.usage], ["Memory", "Disk (/)"])

    def test_several_gpus_and_screens(self):
        data = {"GPU": [{"vendor":"NVIDIA","name":"RTX"}, {"vendor":"Intel","name":"Intel Arc"}],
                "Display": [{"output":{"width":1920,"height":1080,"refreshRate":59.9}},
                            {"output":{"width":2560,"height":1440,"refreshRate":0}}]}
        with patch.object(readings, "probe", return_value=data):
            info = readings.snapshot()
        result = {r.name:r.value for group in info.groups for r in group}
        self.assertEqual(result["GPU 1"], "NVIDIA RTX")
        self.assertEqual(result["GPU 2"], "Intel Arc")
        self.assertEqual(result["Display 1"], "1920 × 1080 @ 60 Hz")
        self.assertEqual(result["Display 2"], "2560 × 1440")

    def test_counters(self):
        with patch.object(readings, "read", return_value="90061.99 99999.9"):
            self.assertEqual(readings.uptime(), "1d 1h 1m 1s")
        row = readings.capacity("Memory", 8 * 2**30, 32 * 2**30)
        self.assertEqual(readings.row_text(row), "8.0 / 32.0 GiB (25%)")
        self.assertEqual(readings.capacity("Disk", 0, 0).value, "Unavailable")
        original = readings.snapshot()
        with patch.object(readings, "uptime", return_value="2d 0h 0m 2s"):
            self.assertEqual(readings.update(original).system[2].value, "2d 0h 0m 2s")

    def test_plain_output(self):
        plain = subprocess.check_output([COMMAND, "--plain"], text=True)
        self.assertTrue(plain.splitlines()[0].endswith("@" + platform.node()))
        self.assertNotIn("\x1b", plain)
        self.assertIn("Memory:", plain)
        self.assertNotIn("/++", plain)

    def test_terminal_background(self):
        dark_terminal = runpy.run_path(str(COMMAND))["dark_terminal"]
        with patch.dict(os.environ, {"TERM_PROGRAM": "Pacific_Terminal"}):
            for setting in ("prefer-dark", "prefer-light"):
                with patch("subprocess.check_output", return_value=setting):
                    self.assertEqual(dark_terminal(), setting == "prefer-dark")

    def test_width_and_color(self):
        render = runpy.run_path(str(COMMAND))["render"]
        info = readings.snapshot()
        self.assertNotIn("/++", render(info, 40, "Ocean", False, False))
        for width in (70, 80, 100):
            report = render(info, width, "Ocean", False, False)
            self.assertLessEqual(max(map(len, report.splitlines())), width)
        for theme in THEMES:
            report = render(info, 100, theme, True, False)
            self.assertIn("\x1b[38;2;", report)
            self.assertIn("\x1b[48;2;", report)
            self.assertIn("/++", report)
