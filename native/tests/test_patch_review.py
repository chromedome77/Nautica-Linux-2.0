"""Use temporary files, synthetic package data and no live model or network."""
from pathlib import Path
import hashlib
import json
import os
import plistlib
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch
from datetime import datetime
from zoneinfo import ZoneInfo

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"updates"))
import review as r
import naut
from host.core import safety


class PatchReview(unittest.TestCase):
    def setUp(self):
        temp=tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.local=patch.object(r,"local_check",return_value="uncertain")
        self.local_mock=self.local.start()
        self.addCleanup(self.local.stop)
        self.home=Path(temp.name)
        self.folder=r.review_directory(self.home)
        self.now=int(time.time())

    def test_calendar_and_catchup(self):
        def instant(stamp):
            return int(datetime.fromisoformat(stamp).replace(tzinfo=ZoneInfo("America/New_York")).timestamp())
        self.assertFalse(r.due(instant("2026-12-21 09:59"),0))
        self.assertTrue(r.due(instant("2026-12-21 10:00"),0))
        for day in range(22,28):
            previous=instant(f"2026-12-{day-1} 10:01")
            self.assertFalse(r.due(instant(f"2026-12-{day} 09:59"),previous))
            self.assertTrue(r.due(instant(f"2026-12-{day} 10:00"),previous))
        checked=instant("2026-12-27 10:00")
        for end in ("2026-12-28 12:00","2027-01-02 23:59","2027-01-03 09:59"):
            self.assertFalse(r.due(instant(end),checked))
        self.assertTrue(r.due(instant("2027-01-03 10:00"),checked))
        self.assertTrue(r.due(instant("2027-01-07 15:00"),checked))
        self.assertFalse(r.due(instant("2027-01-07 15:00"),instant("2027-01-03 10:02")))
        self.assertTrue(r.due(instant("2027-03-14 10:00"),instant("2027-03-07 10:01")))

    def test_private_db_strict_packages(self):
        with patch.object(r,"output",return_value=b"linux 1.0-1 -> 1.0-2\n") as fetch:
            self.assertEqual(r.packages(self.home),{"linux":["1.0-1","1.0-2"]})
            private=Path(fetch.call_args.kwargs["env"]["CHECKUPDATES_DB"])
            self.assertEqual(private.parent,self.home)
            self.assertFalse(private.exists())
        with patch.object(r,"output",return_value=b"name 1 -> 4;echo\n"):
            self.assertRaises(ValueError,r.packages,self.home)
        for status in (1,2):
            with patch.object(r,"output",side_effect=subprocess.CalledProcessError(status,"checkupdates")):
                if status==2:
                    self.assertEqual(r.packages(self.home),{})
                else:
                    self.assertRaises(subprocess.CalledProcessError,r.packages,self.home)

    def test_ranking_and_fixed_version(self):
        real=r.output
        def audit(argv,**kwargs):
            if argv[0]=="/usr/bin/arch-audit":
                return b"pkg|2-1|Critical risk\npkg|1.1|Medium risk\nexample|3|High risk\n"
            return real(argv,**kwargs)
        with patch.object(r,"output",side_effect=audit):
            self.assertEqual(r.advisories({"pkg":["1","2-2"],"example":["1","2"]}),{"pkg":"critical"})

    def test_native_versions_and_corruption(self):
        target=self.home/"opt/native"
        target.mkdir(parents=True)
        (target/"start.py").touch()
        (target/"Info.plist").write_bytes(plistlib.dumps(
            dict(CFBundleIdentifier="org.pacific.desktop",CFBundleShortVersionString="0.3.4",CFBundleVersion="1")))
        binary=self.home/".local/bin/pacific-native"
        binary.parent.mkdir()
        binary.symlink_to(target/"start.py")
        folder=self.home/"Projects/NauticaOS/Packages"
        folder.mkdir(parents=True)
        (folder/"pacific-native-0.3.2-1-x86_64.pkg.tar.zst").touch()
        self.assertEqual(r.native_version(self.home),("0.3.4-1",""))
        new=folder/"pacific-native-0.3.10-1-x86_64.pkg.tar.zst"
        new.write_bytes(b"test")
        manifest=folder/"SHA256SUMS"
        row=hashlib.sha256(b"test").hexdigest()+"  "+new.name+"\n"
        manifest.write_text(row+row)
        self.assertRaises(ValueError,r.native_version,self.home)
        manifest.write_text(row)
        self.assertEqual(r.native_version(self.home),("0.3.4-1","0.3.10-1"))
        new.write_bytes(b"invalid")
        self.assertRaises(ValueError,r.native_version,self.home)

    def test_fractional_package_release_and_launcher(self):
        binary=self.home/".local/bin/pacific-native"
        binary.parent.mkdir(parents=True)
        binary.write_text("#!/bin/sh\n")
        meta=plistlib.dumps(dict(CFBundleIdentifier="org.pacific.desktop",CFBundleShortVersionString="0.5.0",CFBundleVersion="178.1"))
        folder=self.home/"Projects/NauticaOS/Packages"
        folder.mkdir(parents=True)
        archive=folder/"pacific-native-0.5.0-178.2-x86_64.pkg.tar.zst"
        archive.write_bytes(b"release")
        (folder/"SHA256SUMS").write_text(hashlib.sha256(b"release").hexdigest()+"  "+archive.name+"\n")
        read=r.bounded_file
        def files(path,limit):
            return meta if path==Path("/usr/bin/pacific-native").resolve().parent/"Info.plist" else read(path,limit)
        with patch.object(r,"bounded_file",side_effect=files):
            self.assertEqual(r.native_version(self.home),("0.5.0-178.1","0.5.0-178.2"))
        archive.unlink()
        archive.symlink_to(binary)
        with patch.object(r,"bounded_file",side_effect=files):
            self.assertEqual(r.native_version(self.home),("0.5.0-178.1",""))

    def test_incident_limits_and_symlinks(self):
        log=safety.EventLog(self.home)
        log.record("session_started")
        log.record("renderer_failed")
        log.record("service_failed")
        log.flush()
        db=self.folder.parent/"events.sqlite3"
        self.assertEqual(r.incidents(db,self.now),{"renderer_failed":1})
        self.assertEqual(r.incidents(db,self.now+8*86400),{})
        self.folder.rmdir()
        self.folder.symlink_to(self.home)
        with self.assertRaises(PermissionError):
            r.review_directory(self.home)

    def test_failed_query_cannot_become_all_clear(self):
        with patch.object(r,"packages",side_effect=TimeoutError),patch.object(r,"native_version",return_value=("0.3.4-1","","")),\
             patch.object(r,"assess") as model:
            report=r.review(self.home,self.folder,self.now)
        model.assert_not_called()
        self.assertIn("Arch packages",report["missing"])
        self.assertIn("incomplete",r.message(report))

    def test_codex_output_is_data_only(self):
        def simulate(args,**kwargs):
            self.assertEqual(args[args.index("--sandbox")+1],"read-only")
            self.assertIn("--no-subagents",args)
            self.assertEqual(args[args.index("--model")+1],"gpt-6.2-sol")
            self.assertIn('model_reasoning_effort="medium"',args)
            self.assertIn("--ephemeral",args)
            self.assertNotIn(str(self.home),kwargs["input"].decode())
            Path(args[args.index("--output-last-message")+1]).write_text(
                json.dumps(dict(first="system",restart="run untrusted command")))
        with patch.object(r,"local_check",return_value="unavailable"),patch.object(r.subprocess,"run",side_effect=simulate):
            self.assertRaises(ValueError,r.assess,dict(total=1))

    def test_deduplicate_and_preserve_priority_when_offline(self):
        with patch.object(r,"packages",return_value={"linux":["1","2"]}),\
             patch.object(r,"advisories",return_value={"linux":"critical"}),\
             patch.object(r,"native_version",return_value=("0.3.4-1","","")),\
             patch.object(r,"assess",side_effect=OSError),patch.object(r,"notify") as notify,\
             patch.object(sys,"argv",["review.py","--check"]):
            r.main(self.home)
            r.main(self.home)
            notify.assert_called_once()
            with patch.object(r,"packages",return_value={"linux":["1","3"]}):
                r.main(self.home)
            self.assertEqual(notify.call_count,2)
        path=self.folder/"Review.plist"
        self.assertEqual(path.stat().st_mode & 0o777,0o600)
        report=plistlib.loads(path.read_bytes())
        self.assertEqual(report["critical"],1)
        self.assertEqual(report["missing"],["Codex"])
        self.assertEqual(report["items"][0],["linux","1","3","critical"])
        self.assertRaises(ValueError,r.save,path,dict(oversized="x"*70000))
        self.assertEqual(report,plistlib.loads(path.read_bytes()))

    def test_review_reserves_time_to_save_and_labels_missing_local_advice(self):
        with patch.object(r,"packages",return_value={"linux":["1","2"]}), \
             patch.object(r,"advisories",return_value={"linux":"critical"}), \
             patch.object(r,"native_version",return_value=("0.3.4-1","","")), \
             patch.object(r,"incidents",return_value={}), \
             patch.object(r,"assess",return_value=("system","possible reboot")) as codex:
            with patch.object(r.time,"monotonic",side_effect=[0,380,381]):
                report=r.review(self.home,self.folder,self.now)
            self.assertEqual(report["localPriority"],"skipped")
            self.assertIn("Codex",report["missing"])
            self.assertEqual(report["critical"],1)
            codex.assert_not_called()
            self.local_mock.assert_not_called()
            self.local_mock.return_value="unavailable"
            report=r.review(self.home,self.folder,self.now)
            self.assertEqual(report["localPriority"],"unavailable")
            self.assertEqual(codex.call_args.args[0]["local_priority"],"unavailable")
            self.assertEqual(report["first"],"security")
            self.assertFalse(r.valid(dict(report,notified=0,localPriority="unknown"),self.now))
            again=r.review(self.home,self.folder,self.now+1,report)
            self.assertEqual(again["localPriority"],"unavailable")

    def test_cached_review_rechecks_locally_and_invalidates_for_any_change(self):
        with patch.object(r,"packages",return_value={"linux":["1","2"]}) as fetch, \
             patch.object(r,"advisories",return_value={}) as audit, \
             patch.object(r,"native_version",return_value=("0.3.4-1","0.3.5-1","a"*64)) as native, \
             patch.object(r,"assess",return_value=("native","possible reboot")) as model:
            old=dict(r.review(self.home,self.folder,self.now),notified=0)
            self.assertTrue(r.valid(old,self.now))
            self.assertNotIn("linux",json.dumps(model.call_args.args))
            self.assertNotIn("0.3.4",json.dumps(model.call_args.args))
            for day in range(1,6):
                r.review(self.home,self.folder,self.now+day*86400,old)
            self.assertEqual((fetch.call_count,audit.call_count,native.call_count,model.call_count),(6,6,6,1))
            r.review(self.home,self.folder,self.now+6*86400,old)
            self.assertEqual(model.call_count,2)
            native.return_value=("0.3.4-1","0.3.5-1","b"*64)
            changed=r.review(self.home,self.folder,self.now,old)
            self.assertNotEqual(changed["reference"],old["reference"])
            self.assertEqual(model.call_count,3)
            audit.return_value={"linux":"critical"}
            self.assertEqual(r.review(self.home,self.folder,self.now,changed)["first"],"security")
            self.assertEqual(model.call_count,4)
            audit.side_effect=TimeoutError
            self.assertIn("Security advisories",r.review(self.home,self.folder,self.now,old)["missing"])
            self.assertEqual(model.call_count,4)

    def test_review_is_read_only_and_rejects_changed_or_malformed_reports(self):
        with patch.object(r,"packages",return_value={"linux":["1","2"]}) as fetch, \
             patch.object(r,"advisories",return_value={}), \
             patch.object(r,"native_version",return_value=("0.3.4-1","","")), \
             patch.object(r,"assess",return_value=("system","possible reboot")), \
             patch.object(r.os,"execv") as launch,patch.object(sys.stdin,"isatty",return_value=True), \
             patch.object(os,"tcgetpgrp",return_value=os.getpgrp()),patch("builtins.print"):
            old=dict(r.review(self.home,self.folder,self.now),notified=0)
            r.interactive_review(self.home,old)
            for extra in (dict(checked=self.now+60),dict(checked=1,assessed=1),dict(reference="BAD"),
                          dict(candidate="\\x1b[2J"),dict(total=True),dict(missing=["Codex"]),
                          dict(items=[["bad string","1","2","recommended"]])):
                self.assertRaises(SystemExit,r.interactive_review,self.home,{**old,**extra})
            fetch.return_value={"linux":["1","3"]}
            self.assertRaises(SystemExit,r.interactive_review,self.home,old)
            launch.assert_not_called()

    def test_invalid_disk_report_is_not_printed_or_reused(self):
        path=self.folder/"Review.plist"
        r.save(path,dict(checked=self.now,reference="BAD",candidate="malformed"))
        with patch.object(sys,"argv",["review.py"]),patch("builtins.print") as out:
            r.main(self.home)
            out.assert_called_once_with("No patch review available yet.")
        with patch.object(sys,"argv",["review.py","--scheduled"]),patch.object(r,"due",return_value=False) as due:
            r.main(self.home)
            self.assertIsNone(due.call_args.args[1])

    def test_manual_installer_is_self_contained_and_leaves_timer_alone(self):
        subprocess.run(["/usr/bin/bash",ROOT/"updates/install.sh","--manual"],
                       env={"HOME":str(self.home),"PATH":"/usr/bin"},check=True)
        self.assertFalse((self.home/".config/systemd/user/pacific-patch-review.timer").exists())
        lib=self.home/".local/lib/pacific-patch-review"
        subprocess.run([sys.executable,"-IB","-c","""
import sys
sys.path.insert(0,sys.argv[1])
import review
from host.system import governor, process_devices
from host.ai import assistant_service as assistant
from unittest.mock import patch
model="gemma4:26b-a4b-it-qat"
assert review.LOCAL_MODEL==model
reply=dict(model=model,done=True,message=dict(role="assistant",content='{"priority":"native"}'))
with patch.object(assistant,"local_weights",return_value=True),patch.object(assistant,"api",side_effect=[{},reply]) as api:
    assert review.local_check({"total":3})=="native"
    assert api.call_args.args[0]["think"] is False
""",lib],cwd=self.home,check=True)

    def test_units_have_no_install_step(self):
        unit=(ROOT/"updates/pacific-patch-review.service").read_text()
        self.assertIn("NoNewPrivileges=yes",unit)
        self.assertIn("LimitCORE=0",unit)
        self.assertEqual([line for line in unit.splitlines() if line.startswith("Exec")],
                         ["ExecStart=/usr/bin/python3 -I -B %h/.local/lib/pacific-patch-review/review.py --scheduled"])
        timer=(ROOT/"updates/pacific-patch-review.timer").read_text()
        self.assertIn("OnCalendar=2026-12-21..26 10:00:00 America/New_York",timer)
        self.assertIn("OnCalendar=Sun *-*-* 10:00:00 America/New_York",timer)
