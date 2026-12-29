"""The rules of the self-repair. No model, no network and no installation."""
import os
from pathlib import Path
import pwd
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT/"updates"), str(ROOT)]
import heal
import naut
from host.core import safety


def row(**extra):
    return {"time": int(time.time()), "state": "installed", "severity": "small", "title": "T", "detail": "", "version": "0.4.0-16.1", "before": "0.4.0-16", "fault": "F", **extra}


class Heal(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.now = int(time.time())

    def test_a_fault_is_noted_without_its_message(self):
        try:
            safety.bounded_file("/secret/never", 10)
        except OSError as error:
            for _ in range(3):
                safety.note_fault("service_failed", error, self.home)
        found = heal.faults(self.home)
        self.assertEqual([v["count"] for v in found.values()], [3])
        self.assertNotIn(b"secret", (self.home/".local/state/pacific-native/Faults.plist").read_bytes())

    def test_tests_dont_count_as_faults(self):
        account=Path(pwd.getpwuid(os.getuid()).pw_dir)
        with patch.object(Path, "home", return_value=account):
            self.assertTrue(safety.testing())
        with patch.object(Path, "home", return_value=self.home):
            self.assertFalse(safety.testing())

    def test_choice(self):
        def fault(count, version="0.4.0-16", last=self.now):
            return {"count": count, "version": version, "last": last, "places": []}
        found = {"seldom": fault(2), "often": fault(9), "older": fault(50, "0.4.0-15"), "past": fault(50, last=self.now-9*heal.DAY)}
        self.assertEqual(heal.choose(found, [], "0.4.0-16", self.now), "often")
        self.assertIsNone(heal.choose(found, [row(fault="often")], "0.4.0-16", self.now))

    def test_versions(self):
        self.assertEqual(heal.following("0.4.0-16"), "0.4.0-16.1")
        self.assertEqual(heal.following("0.4.0-16.1"), "0.4.0-16.2")

    def repo(self):
        folder = self.home/"source"
        (folder/"native/tests").mkdir(parents=True)
        for name in ("host/desktop/front_service.ndesk", "host/core/access.py", "host/network/dns_shield.py", "tests/test_a.py"):
            (folder/"native"/name).parent.mkdir(parents=True, exist_ok=True)
            (folder/"native"/name).write_text("a = 1\nb = 2\n")
        heal.git(self.home, "init", "-q", str(folder))
        for key in ("user.name", "user.email"):
            heal.git(folder, "config", key, "t")
        heal.git(folder, "add", "-A")
        heal.git(folder, "commit", "-qm", "x")
        return folder

    def test_what_a_patch_may_change(self):
        for name, text, good in (("host/desktop/front_service.ndesk", "a = 3\nb = 2\n", True), ("Swift/Shell/Dock/Dock.swift", "let a = 3\n", True),
                                 ("host/core/access.py", "a = 3\n", False), ("host/network/dns_shield.py", "a = 3\nb = 2\n", False), ("tests/test_a.py", "a = 1\nb = 2\nc = 3\n", True),
                                 ("tests/test_a.py", "a = 1\n", False), ("host/desktop/front_service.ndesk", "x\n"*400, False), ("updates/heal.py", "x\n", False), ("../setup.sh", "x\n", False)):
            with self.subTest(name=name, good=good):
                folder = self.repo()
                (folder/"native"/name).parent.mkdir(parents=True, exist_ok=True)
                (folder/"native"/name).write_text(text)
                if good:
                    self.assertIn("diff", heal.measured(folder))
                else:
                    self.assertRaises(heal.Stopped, heal.measured, folder)
                subprocess.run(["rm", "-r", str(folder)], check=True)

    def test_links_are_refused(self):
        folder = self.repo()
        (folder/"native/new_file.py").symlink_to("/etc/passwd")
        self.assertRaises(heal.Stopped, heal.measured, folder)

    def test_limits_and_switch(self):
        log = heal.Log(self.home)
        with patch.object(heal, "installed", return_value="0.4.0-16"), patch.object(heal, "updates"), patch.object(heal, "repair") as repair, \
             patch.object(heal, "faults", return_value={"f": {"count": 5, "version": "0.4.0-16", "last": self.now, "places": []}}), patch.object(heal, "wanted", return_value=True) as wanted:
            heal.round_(self.home)
            repair.assert_called_once()
            wanted.return_value = False
            heal.round_(self.home)
            wanted.return_value = True
            log.write([row(state="refused", fault="x"), row(state="refused", fault="y")])
            heal.round_(self.home)
            repair.assert_called_once()

    def test_a_patch_that_made_it_worse_is_taken_back(self):
        heal.Log(self.home).write([row()])
        with patch.object(heal, "installed", return_value="0.4.0-16.1"), patch.object(heal, "updates"), patch.object(heal, "undo") as undo, \
             patch.object(heal, "faults", return_value={"new": {"count": 4, "version": "0.4.0-16.1", "last": self.now, "places": []}}):
            heal.round_(self.home)
        undo.assert_called_once()

    def test_the_switch_of_native(self):
        import plistlib
        folder = self.home/".local/share/pacific-native/Preferences"
        folder.mkdir(parents=True)
        self.assertTrue(heal.wanted(self.home))
        path = folder/"org.pacific.services.plist"
        path.write_bytes(plistlib.dumps({"noSelfRepair": True}))
        path.chmod(0o600)
        self.assertFalse(heal.wanted(self.home))

        path.write_bytes(plistlib.dumps({"version":1, "values":{"noSelfRepair": True}}))
        self.assertFalse(heal.wanted(self.home))
        path.write_bytes(plistlib.dumps({"version":1, "values":{"noSelfRepair": False}}))
        self.assertTrue(heal.wanted(self.home))
        (folder/"org.pacific.finder.plist").write_bytes(plistlib.dumps({"noSelfRepair": True}))
        self.assertTrue(heal.wanted(self.home))

    def test_keep_eight_recent_updates_and_repair_evidence(self):
        path = self.home/"log"
        path.write_text("".join(f"2026-12-25 10:00:{i:02} 'p.zst' installed 0.5.0-{i}.2\n" for i in reversed(range(12)))+
                        "2026-12-25 11:00:00 'p.zst' not installed 0.5.0-99\n2026-13-25 11:00:00 'p.zst' installed 0.5.0-100\n")
        log = heal.Log(self.home)
        repair = row(time=1)
        log.write([repair])
        heal.updates(log, path)
        self.assertEqual(log.read()[0], repair)
        self.assertEqual([r["version"] for r in log.read()[1:]], [f"0.5.0-{i}.2" for i in range(4,12)])
        with patch.object(log, "write") as write:
            heal.updates(log, path)
            write.assert_not_called()
        with patch.object(log, "read", return_value=[row(time=i,state="update") for i in range(20)]):
            heal.updates(log, self.home/"missing")
        self.assertEqual([r["time"] for r in log.read()], list(range(12,20)))

    def test_ordinary_versions_stand_in_the_log(self):
        path = self.home/"log"
        path.write_text("2026-12-25 09:46:46 'p.zst' installed 0.4.0-15\n2026-12-25 09:47:00 'p.zst' not installed: no\n")
        log = heal.Log(self.home)
        for _ in range(2):
            heal.updates(log, path)
        self.assertEqual([(r["version"], r["state"]) for r in log.read()], [("0.4.0-15", "update")])
