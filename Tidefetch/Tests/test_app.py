"""End-to-end Pacific window tests."""
import platform
import subprocess
import time
from pacifickit.testing import AppTest


class WindowTests(AppTest):
    def test_summary_and_live_readout(self):
        self.app.text(platform.node()).wait()
        self.app.text(f"Linux {platform.release()}").wait()
        for name in ("OS", "Uptime", "Shell", "Desktop", "CPU", "Memory", "Disk (/)"):
            self.app.text(name).wait()
        first = self.app.widgets()
        time.sleep(5.3)
        self.assertNotEqual(first, self.app.widgets())

    def test_clipboard_and_shortcut(self):
        self.app.text("CPU").wait()
        self.app.button("Copy").click()
        self.app.button("Copied").wait()
        report = subprocess.check_output(["wl-paste", "-n"], env=self.app.stage.desk.env,
                                         text=True, timeout=3)
        self.assertIn("@" + platform.node(), report)
        self.assertIn("Kernel: Linux " + platform.release(), report)
        self.assertIn("Memory:", report)
        self.assertIn("Disk (/):", report)
        self.assertNotIn("\x1b", report)
        self.app.button("Copy").wait()
        self.app.key("super+shift+c")
        self.app.button("Copied").wait()

    def test_reload(self):
        self.app.text("CPU").wait()
        self.app.button("Refresh").click()
        self.app.button("Refreshed").wait()
        self.app.button("Refresh").wait()
        self.app.key("super+r")
        self.app.button("Refreshed").wait()

    def test_theme_is_saved(self):
        self.app.text("OS").wait()
        self.app.button("Color theme").click()
        self.app.key("Down", times=2)
        self.app.key("Return")
        self.app.stage.desk("wait")
        self.assertEqual(self.app.preferences.get("theme"), "Sunset")
        self.app.relaunch()
        self.app.text("OS").wait()
        self.assertEqual(self.app.preferences.get("theme"), "Sunset")
