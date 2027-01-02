"""python3 -IB native/tests/test_checks.py"""
import contextlib,io,sys,tempfile,time,unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.apps import checks

class Checks(unittest.TestCase):
    def setUp(self):
        place=tempfile.TemporaryDirectory();self.addCleanup(place.cleanup);self.top=Path(place.name);(self.top/"tests").mkdir()
    def write(self,name,body):(self.top/"tests"/f"test_{name}.py").write_text("import time,unittest\nclass T(unittest.TestCase):\n    def test_it(self):\n        "+body+"\n")
    def run_all(self,*more):
        out=io.StringIO()
        with contextlib.redirect_stdout(out):status=checks.main([str(self.top),*more])
        return status,out.getvalue()
    def test_side_by_side_and_only_failures_are_shown(self):
        for n in range(4):self.write(f"good{n}","time.sleep(.5)")
        began=time.monotonic();status,out=self.run_all("--jobs","4");took=time.monotonic()-began
        self.assertEqual(status,0);self.assertLess(took,1.9);self.assertTrue(out.startswith("4 passed, 0 failed"))
        self.write("bad","self.assertEqual(1,2)")
        status,out=self.run_all()
        self.assertEqual(status,1);self.assertIn("1 != 2",out);self.assertIn("4 passed, 1 failed",out);self.assertNotIn("good0",out)
    def test_one_that_hangs_ends(self):
        self.write("slow","time.sleep(60)")
        status,out=self.run_all("--limit","1")
        self.assertEqual(status,1);self.assertIn("no end after 1 s",out)
    def test_finds_by_project(self):
        self.assertEqual(self.run_all()[0],2)
        (self.top/"Cargo.toml").write_text("");(self.top/"package.json").write_text('{"scripts":{"test":"x"}}')
        self.assertEqual(self.run_all("--list"),(0,"cargo test\nnpm test\n"))
if __name__=="__main__":unittest.main()
