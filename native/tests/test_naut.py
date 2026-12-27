"""The interpreter: loading, starting, and the names from before the layers."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class Interpreter(unittest.TestCase):
    def setUp(self):
        self.folder = Path(self.enterContext(tempfile.TemporaryDirectory())).resolve()
        shutil.copy(ROOT/"naut.py", self.folder)
        for name, text in (("core/low", "VALUE = 7\n"),
                           ("apps/high", "import sys\nfrom host.core import low\nif __name__ == '__main__':\n    print(low.VALUE, sys.argv[1:], __file__.rsplit('/', 1)[1])\n    sys.exit(3)\n")):
            path = self.folder/"host"/(name+{"core": ".ncore", "apps": ".napp"}[name.split("/")[0]])
            path.parent.mkdir(parents=True)
            path.write_text(text)
            (self.folder/(path.stem+".py")).symlink_to("naut.py")

    def run_it(self, *args):
        done = subprocess.run([sys.executable, "-I", *args], capture_output=True, text=True, cwd="/", timeout=20)
        return done.returncode, done.stdout.strip(), done.stderr

    def test_a_program_gets_its_arguments_and_gives_its_result(self):
        answer = self.run_it(str(self.folder/"naut.py"), str(self.folder/"host/apps/high.napp"), "a b", "--c")
        self.assertEqual(answer, (3, "7 ['a b', '--c'] high.napp", ""))

    def test_an_old_name_still_starts(self):
        self.assertEqual(self.run_it(str(self.folder/"high.py"), "x"), (3, "7 ['x'] high.napp", ""))

    def test_an_old_name_is_the_same_module(self):
        code = "import sys; sys.path.insert(0, sys.argv[1]); import low; from host.core import low as new; print(low is new, low.VALUE)"
        self.assertEqual(self.run_it("-c", code, str(self.folder)), (0, "True 7", ""))

    def test_only_modules_of_the_system_run(self):
        (self.folder/"other.txt").write_text("print('ran')")
        for args in ((), (str(self.folder/"other.txt"),), (str(self.folder/"none.napp"),)):
            code, out, err = self.run_it(str(self.folder/"naut.py"), *args)
            self.assertEqual((code, out), (1, ""))
            self.assertIn("Usage", err)

    def test_the_ending_counts_only_inside_the_layers(self):
        (self.folder/"stray.napp").write_text("")
        (self.folder/"host/apps/lost.ncore").write_text("")
        self.assertIn("lost", self.run_it("-c", "import sys; sys.path.insert(0, sys.argv[1]); import naut; from host.apps import lost", str(self.folder))[2])
        code, _, err = self.run_it("-c", "import sys; sys.path.insert(0, sys.argv[1]); import naut, stray", str(self.folder))
        self.assertEqual(code, 1)
        self.assertIn("No module named 'stray'", err)


if __name__ == "__main__":
    unittest.main()
