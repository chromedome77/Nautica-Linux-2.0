"""Exercise size and denial policies in temporary folders without crashes or privilege changes."""
from pathlib import Path
from contextlib import closing
import os
import sqlite3
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.core import safety
from broker import LaunchBudget
from host.core import shell_session
from host.core.shell_session import Revival


class Safeguards(unittest.TestCase):
    def setUp(self):
        temp=tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home=Path(temp.name)
        self.events=safety.EventLog(self.home)
        self.db=self.home/".local/state/pacific-native/events.sqlite3"

    def test_bound_and_suppress(self):
        self.events.record("unknown\tprivate data")
        self.assertFalse(self.db.exists())
        for i in range(2000):
            self.events.record("launch_denied")
        self.events.flush()
        with closing(sqlite3.connect(self.db)) as db:
            self.assertEqual(db.execute("select count from events").fetchone()[0],2000)
        with patch.object(safety.time,"time") as now:
            for i in range(530):
                now.return_value=i*60
                self.events.record("guest_failed")
                self.events.flush()
        self.assertEqual(self.db.stat().st_mode&0o777,0o600)
        self.assertLessEqual(self.db.stat().st_size,safety.EventLog.CAP)
        self.assertNotIn(b"private data",self.db.read_bytes())
        with closing(sqlite3.connect(self.db)) as db:
            self.assertEqual(db.execute("select count(*) from events").fetchone()[0],512)
            self.assertEqual(db.execute("pragma quick_check").fetchone()[0],"ok")

    def test_bad_paths_and_oversize(self):
        self.db.parent.mkdir(mode=0o700,parents=True)
        other=self.home/"untouched"
        other.write_text("private")
        other.chmod(0o600)
        self.db.symlink_to(other)
        self.events.record("guest_failed")
        self.assertEqual(other.read_text(),"private")
        self.db.unlink()
        self.db.hardlink_to(other)
        self.events.flush()
        self.assertEqual(other.read_text(),"private")
        self.db.unlink()
        self.db.write_bytes(b"x"*(safety.EventLog.CAP+1))
        self.db.chmod(0o600)
        self.events.flush()
        self.assertEqual(self.db.stat().st_size,safety.EventLog.CAP+1)
        with self.assertRaises(ValueError):
            safety.bounded_file(self.db,4096)

    def test_small_control_messages(self):
        args=[sys.executable,"-I","-c"]
        self.assertEqual(safety.output(args+["print('ok')"],timeout=2),b"ok\n")
        with self.assertRaises(OSError):
            safety.output(args+["print('x'*16384)"],timeout=2,limit=100)
        with self.assertRaises(subprocess.TimeoutExpired):
            safety.output(args+["import time;time.sleep(1)"],timeout=.05)
        budget=LaunchBudget()
        for i in range(5):
            self.assertTrue(budget.allow(1))
        self.assertFalse(budget.allow(10))
        self.assertTrue(budget.allow(11))

    def test_a_crash_starts_the_program_again(self):
        revival=Revival()
        self.assertFalse(revival.allow(0,2),"it never came up: the login tries safe graphics")
        revival=Revival()
        self.assertTrue(revival.allow(100,95))
        self.assertTrue(revival.allow(101,1),"a second crash right away")
        self.assertTrue(revival.allow(102,1))
        self.assertFalse(revival.allow(103,1),"it keeps crashing")
        self.assertTrue(revival.allow(170,60))

    def run_program(self,script,settled):
        import pathlib,tempfile
        with tempfile.TemporaryDirectory() as folder:
            program=pathlib.Path(folder)/"PacificNative"
            program.write_text("#!/bin/sh\ncd "+folder+"\necho \"$PACIFIC_RESTARTED.\" >> runs\n"+script)
            program.chmod(0o700)
            with patch.object(shell_session,"HERE",pathlib.Path(folder)),patch.object(shell_session,"no_dumps"),patch.object(shell_session,"report") as report, \
                 patch.object(shell_session,"native_views",return_value=[]),patch.object(Revival,"SETTLED",settled):
                status=shell_session.run(LaunchBudget().authorize)
            return status,(pathlib.Path(folder)/"runs").read_text().split(),[c.args[0] for c in report.call_args_list]

    def test_the_session_goes_on_after_a_crash(self):
        # A fatal signal exercises the restart path without logging a synthetic core dump.
        crash="[ $(wc -l < runs) -gt 1 ] || kill -KILL $$\n"
        self.assertEqual(self.run_program(crash+"exit 0\n",0),(0,[".","1."],[b"S",b"C",b"S"]))
        self.assertEqual(self.run_program("kill -KILL $$\n",0),(1,[".","1.","1.","1."],[b"S",b"C"]*4))
        self.assertEqual(self.run_program("exit 1\n",10),(1,["."],[b"S",b"C"]))
        self.assertEqual(self.run_program("exit 0\n",10),(0,["."],[b"S"]))

    def test_guest_outlives_a_shell_crash(self):
        with patch.object(shell_session,"Workspace") as guest:
            guest.return_value.poll.return_value=None
            command='if [ $(wc -l < runs) -eq 1 ]; then echo terminal; sleep .1; kill -KILL $$; fi\n'
            status,runs,events=self.run_program(command+"echo terminal; sleep .1; exit 0\n",0)
            self.assertEqual((status,runs,events),(0,[".","1."],[b"S",b"A",b"C",b"S"]))
            guest.assert_called_once()
            guest.return_value.close.assert_called_once()

    def test_core_policy_in_subprocess_only(self):
        script="""import sys,ctypes,resource
sys.path.insert(0,sys.argv[1])
import naut
from host.core import safety
safety.no_dumps()
assert resource.getrlimit(resource.RLIMIT_CORE)==(0,0)
assert ctypes.CDLL(None).prctl(3,0,0,0,0)==0
"""
        subprocess.run([sys.executable,"-I","-c",script,Path(__file__).resolve().parents[1]],check=True)
