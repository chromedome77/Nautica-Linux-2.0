from pathlib import Path
import json
import os
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Guard import watch


def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    return path


def link(path, target):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.symlink_to(target)
    return path


class Watch(unittest.TestCase):
    def setUp(self):
        root = self.root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(patch.object(watch, "ROOT", root))
        self.home = root / "private-owner"
        self.config = write(root / "etc/pacman.conf", """[options]
Architecture = auto
SigLevel = Required DatabaseOptional
LocalFileSigLevel = Optional
[core]
Server = https://example.invalid/$repo
[extra]
Server = https://example.invalid/$repo
""")
        self.config.chmod(0o644)
        self.login = write(self.home / ".config/autostart/sample.desktop", "[Desktop Entry]\nExec=sample --private-test\n")
        self.vendor = write(root / "usr/lib/systemd/system/sample.service", "[Service]\nExecStart=sample")
        system = root / "etc/systemd/system"
        self.unit = link(system / "multi-user.target.wants/sample.service", self.vendor)
        state = self.home / ".local/state/pacific-autoupdate"
        self.settings = write(state / "settings.json", '{"automatic":false,"every":"evening"}')
        self.verdict = write(state / "verdict.json", '{"at":123,"decision":"off"}')
        self.gate = write(root / "usr/local/sbin/pacific-update-gate", "#!/bin/false")
        write(self.gate.with_name("wslg-auto-update"), "#!/bin/false")
        write(system / "wslg-auto-update.service", "[Service]\nExecStart=old")
        self.override = write(system / "wslg-auto-update.service.d/30-gate.conf",
                              f"[Service]\nExecStart=\nExecStart={self.gate} {self.verdict} {os.getuid()}")
        write(self.home / ".local/lib/pacific-autoupdate/pacific-autoupdate", "#!/bin/false")
        self.user = self.home / ".config/systemd/user"
        write(self.user / "pacific-autoupdate.service", "[Service]\nExecStart=%h/.local/lib/pacific-autoupdate/pacific-autoupdate check")
        timer = write(self.user / "pacific-autoupdate.timer", "[Timer]\nOnCalendar=*-*-* 20:00")
        self.timer = link(self.user / "timers.target.wants" / timer.name, timer)
        self.packages = {"-Qq":["core-app", "local"], "-Qm":["local 1-1"]}
        self.enterContext(patch.object(watch, "query", side_effect=self.packages.__getitem__))
        self.reference = watch.scan(self.home)["baseline"]

    def examine(self, key, expected, previous=None):
        report = watch.scan(self.home, self.reference if previous is None else previous)
        self.assertEqual(len(report["checks"]), 5)
        for row in report["checks"]:
            self.assertLessEqual(len(row["detail"]), 95)
            self.assertEqual(set(row), {"title", "status", "priority", "detail"})
            if row["status"] == "changed":
                self.assertIn(row["priority"], ("review", "urgent"))
            else:
                self.assertEqual(row["priority"], {"ok":"routine", "unknown":"unknown"}[row["status"]])
        self.assertEqual(report["checks"][key]["status"], expected, report["checks"])
        return report

    def test_clean_and_private(self):
        report = self.examine(0, "ok")
        self.assertTrue(all(c["status"]=="ok" for c in report["checks"]))
        self.assertEqual(self.reference, report["observed"])
        for private in ("private-owner", str(self.home), "example.invalid", "--private-test", "sample.desktop", "ExecStart"):
            self.assertNotIn(private, json.dumps(report))

    def test_new_mirror_requires_acknowledgment(self):
        self.config.write_text(self.config.read_text().replace("example.invalid","another.invalid"))
        r = self.examine(0, "changed")
        self.assertEqual(r["baseline"], self.reference)
        again = self.examine(0, "changed", r["baseline"])
        self.examine(0, "ok", again["observed"])

    def test_policy_cannot_be_acknowledged_away(self):
        source = self.config.read_text()
        for unsafe in (source.replace("https://", "http://"), source.replace("Required DatabaseOptional", "Never"),
                        source + "SigLevel = TrustAll\n", source.replace("[core]", "[auxiliary]")):
            self.config.write_text(unsafe)
            first = watch.scan(self.home)
            self.assertEqual(first["checks"][0]["priority"], "urgent")
            again = self.examine(0, "changed", first["observed"])
            self.assertEqual(again["checks"][0]["priority"], "urgent")

    def test_unsafe_source_permissions_remain_urgent(self):
        mirrorlist = write(self.root / "etc/pacman.d/mirrorlist", "Server = https://example.invalid/$repo\n")
        mirrorlist.chmod(0o644)
        for path, mode in ((self.config, 0o664), (mirrorlist, 0o646)):
            path.chmod(mode)
            report = self.examine(0, "changed")
            self.assertEqual(report["checks"][0]["priority"], "urgent")
            self.assertEqual(report["baseline"], self.reference)
            self.assertEqual(report["observed"], self.reference)
            path.chmod(0o644)
            self.examine(0, "ok")

    def test_priority_across_simultaneous_changes(self):
        self.config.write_text(self.config.read_text().replace("example.invalid", "another.invalid"))
        self.login.write_text("Exec=other")
        self.vendor.write_text("[Service]\nExecStart=other")
        self.gate.write_text("different")
        self.packages["-Qq"].append("new-app")
        before = json.loads(json.dumps(self.reference))
        report = self.examine(3, "changed")
        self.assertEqual([row["priority"] for row in report["checks"]],
                         ["review", "review", "review", "urgent", "review"])
        self.assertEqual(report["baseline"], before)
        self.assertEqual(self.examine(3, "changed", report["baseline"]), report)
        accepted = self.examine(3, "ok", report["observed"])
        self.assertTrue(all(row["priority"] == "routine" for row in accepted["checks"]))

    def test_unverified_checks_keep_references(self):
        self.config.unlink()
        self.login.unlink()
        os.mkfifo(self.login)
        self.vendor.unlink()
        self.settings.write_text("{")
        write(self.root / "var/lib/pacman/db.lck", "")
        report = self.examine(3, "unknown")
        self.assertTrue(all(row["priority"] == "unknown" for row in report["checks"]))
        self.assertEqual(report["baseline"], self.reference)
        self.assertEqual(report["observed"], self.reference)

    def test_read_only_queries_fail_independently(self):
        with patch.object(watch.subprocess,"run",side_effect=subprocess.TimeoutExpired("pacman-conf", 4)):
            result = self.examine(0, "unknown")
            self.assertEqual(result["baseline"], self.reference)
            self.assertEqual(result["observed"], self.reference)
            self.assertTrue(all(c["status"] == "ok" for c in result["checks"][1:]))

    def test_launch_changed_without_renaming(self):
        self.login.write_text("[Desktop Entry]\nExec=other")
        self.examine(1, "changed")
        self.login.unlink()
        self.examine(1, "changed")
        write(self.root / "etc/xdg/autostart/sample.desktop", "[Desktop Entry]\nExec=sample --private-test\n")
        self.examine(1, "changed")

    def test_outside_symlink_and_fifo_are_not_read(self):
        self.login.unlink()
        self.login.symlink_to(self.settings)
        self.examine(1, "unknown")
        self.login.unlink()
        os.mkfifo(self.login)
        self.examine(1, "unknown")

    def test_symlink_target_and_contents(self):
        twin = write(self.vendor.with_name("twin.service"), self.vendor.read_text())
        self.unit.unlink()
        link(self.unit,twin)
        self.examine(2,"changed")
        self.unit.unlink()
        link(self.unit,self.vendor)
        self.vendor.write_text("[Service]\nExecStart=other")
        self.examine(2,"changed")
        self.vendor.unlink()
        self.examine(2,"unknown")

    def test_new_user_service_and_override(self):
        service = write(self.user / "new.service", "[Service]\nExecStart=demo")
        r = self.examine(2, "changed")
        write(service.with_name("new.service.d") / "override.conf", "[Service]\nExecStart=other")
        self.examine(2, "changed", r["observed"])

    def test_new_decision_stamp_does_not_mask_enabled_updates(self):
        self.verdict.write_text('{"at":456,"decision":"off"}')
        self.examine(3,"ok")
        self.verdict.write_text('{"at":456,"decision":"install"}')
        result = self.examine(3,"changed")
        self.assertEqual(result["checks"][3]["priority"], "urgent")
        self.assertEqual(result["observed"], self.reference)
        self.examine(3,"changed",result["observed"])
        self.verdict.unlink()
        self.examine(3,"changed")

    def test_schedule_override_and_missing_timer(self):
        override = write(self.user / "pacific-autoupdate.timer.d/schedule.conf","[Timer]\nOnCalendar=\nOnCalendar=*-*-* 06:00")
        self.examine(3,"changed")
        override.unlink()
        self.timer.unlink()
        self.examine(3,"changed")

    def test_gate_override_and_program_changes(self):
        self.gate.write_text("changed")
        self.examine(3, "changed")
        self.override.unlink()
        report = self.examine(3, "changed", {})
        self.assertEqual(report["checks"][3]["priority"], "urgent")

    def test_pkg_add_remove_and_outside_index_change(self):
        self.packages["-Qq"].append("new-app")
        report = self.examine(4,"changed")
        self.assertIn("new-app",report["checks"][4]["detail"])
        self.assertNotIn("new-app", json.dumps(report["observed"]))
        self.packages["-Qq"].remove("core-app")
        self.assertIn("removed",self.examine(4, "changed")["checks"][4]["detail"])
        self.packages["-Qq"] = ["local", "core-app"]
        self.packages["-Qm"] = ["local 1-2"]
        self.assertIn("local",self.examine(4,"changed")["checks"][4]["detail"])
        self.packages["-Qm"] = []
        self.examine(4,"changed")
        write(self.root / "var/lib/pacman/db.lck", "")
        self.examine(4, "unknown")

    def test_label_safety(self):
        for name in ("private-owner", "person@example", "Name Surname", "abc9999", "alice.smith", "alpha", "beta", "gamma"):
            write(self.user / (name+".timer"),"")
        report = self.examine(2,"changed")
        self.assertEqual(report["checks"][2]["detail"],"8 added · alpha.timer, beta.timer")
        for term in ("private-owner","Name Surname","person@example","alice.smith","abc9999"):
            self.assertNotIn(term,json.dumps(report))
        self.login.write_text("Exec=sample-changed")
        self.assertIn("sample.desktop", self.examine(1,"changed")["checks"][1]["detail"])
