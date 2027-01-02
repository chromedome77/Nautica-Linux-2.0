from pathlib import Path
import os
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.system import folder_usage as usage


class Folders(unittest.TestCase):
    def setUp(self):
        root=tempfile.TemporaryDirectory()
        self.addCleanup(root.cleanup)
        self.home=Path(root.name)/"Home"
        self.home.mkdir()
        env=patch.dict(os.environ,HOME=str(self.home),PACIFIC_TEST="1")
        env.start()
        self.addCleanup(env.stop)
        self.ctrl=usage.Controller()
        self.addCleanup(self.ctrl.close)

    def scan(self):
        self.assertIsNone(self.ctrl.timeout())
        self.assertTrue(self.ctrl.handle(b"scan").startswith("progress"))
        while self.ctrl.process:
            reply=self.ctrl.handle(b"timeout")
        return reply.splitlines()

    def test_allocated_blocks_order_and_private_names(self):
        big=self.home/"Projects"
        work=big/"Builds"
        work.mkdir(parents=True)
        data=work/"private.data"
        data.write_bytes(b"x"*65536)
        os.link(data,big/"copy")
        small=self.home/".cache"
        small.mkdir()
        with (small/"sparse").open("wb") as f:f.truncate(1<<30)
        (self.home.parent/"Outside").mkdir()
        (self.home/"Link").symlink_to(self.home.parent)
        rows=self.scan()
        self.assertEqual(rows[0],"done\t0\t3")
        entries=[line.split("\t") for line in rows[1:]]
        self.assertEqual(entries[0],["0",str(sum(p.stat().st_blocks*512 for p in (big,work,data))),"~/Projects"])
        self.assertCountEqual([(p,name) for p,_,name in entries],[("0","~/Projects"),("1","Builds"),("0","~/.cache")])
        sizes=[int(r[1]) for r in entries]
        self.assertEqual(sizes,sorted(sizes,reverse=True))

    def test_empty_rejection_and_cleanup(self):
        self.assertEqual(self.scan(),["done\t0\t0"])
        self.assertIsNone(self.ctrl.handle(b"scan\t../"))
        self.assertIsNone(self.ctrl.process)
        self.assertEqual(self.ctrl.handle(b"scan\x1ecancel\x1e"),"cancelled\n")
        self.assertIsNone(self.ctrl.process)
        self.ctrl.handle(b"scan")
        self.ctrl.deadline=0
        self.assertEqual(self.ctrl.handle(b"timeout"),"timeout\n")
        self.assertIsNone(self.ctrl.process)
        self.ctrl.handle(b"scan")
        self.ctrl.handle(b"timeout",lambda:True)
        self.assertIsNone(self.ctrl.process)
        self.assertEqual(self.scan(),["done\t0\t0"])

    def test_bounded_parent_first_and_control_characters(self):
        scan=usage.Scan()
        with patch.object(usage,"LIMIT",3):
            for chunk in (b"1\t./small\x0040\t./dir/n",b"ew\nrow\tname\x0040\t./dir\x0060\t/var\x00101\t.\0"):
                scan.feed(chunk)
        self.assertEqual(scan.reply(True).splitlines(),["done\t1\t4","0\t60\t/var","0\t40\t~/dir","2\t40\tnew row name"])

    def test_fixed_roots_on_same_volume(self):
        with patch.dict(os.environ,PACIFIC_TEST="0"):
            roots=list(usage.roots(self.home))
            self.assertEqual(roots[0],".")
            for name in roots[1:]:
                self.assertIn(name,("/usr","/var","/opt"))
                self.assertEqual(self.home.stat().st_dev,Path(name).stat().st_dev)
