"""The check before a backup, with planted things. All of them are made up here."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

TOOL = Path(__file__).resolve().parents[2]/"tools"
sys.path.insert(0, str(TOOL))
sys.dont_write_bytecode = True
import private_check as check

TERMS = {"your e-mail address": {b"someone@mail.invalid"}, "this computer's name": {b"blue-desk"}, "the name of your Wi-Fi": set()}


class PrivateCheck(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.git("init", "-q", "-b", "main")
        self.put("a.txt", "hello\n")

    def git(self, *command):
        return subprocess.run(["git", "-C", str(self.root), "-c", "user.name=x", "-c", "user.email=x@example.org", *command], check=True,
                              capture_output=True, text=True, env={"PATH": "/usr/bin", "HOME": str(self.root)}).stdout.strip()

    def put(self, name, text, message="x"):
        path = self.root/name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        self.git("add", "-A")
        self.git("commit", "-q", "-m", message)

    def found(self):
        return check.check(str(self.root), ["HEAD"], TERMS)[0]

    def test_clean(self):
        self.put("b.py", 'password = input()\nPASSWORD = "sample-value"\ntoken="123456789"\nurl = "http://user:secret@example.org/"\nblue = "desk"\n')
        self.put("de.strings", '"Password" = "Kenn'+'wort";\n')
        self.assertFalse(self.found())

    def test_each_kind(self):
        planted = {"a private key": "-----BEGIN OPENSSH "+"PRIVATE KEY-----\n", "an access key": "x = ghp_"+"a1B2"*9, "a password's fingerprint": "root:$6$abcdefgh$"+"Q9z/"*20,
                   "a password": 'password = "'+"Tr0ub4dor"+'&3"', "a password in a settings file": "psk="+"Tr0ub4dorAnd3\n", "a sign-in within an address": "https://me:"+"Tr0ub4dor@host.invalid/",
                   "your e-mail address": "Write to Someone@Mail.invalid.", "this computer's name": "on blue-desk:"}
        for kind, text in planted.items():
            self.put("n/"+kind.replace(" ", "")[:9]+".txt", text)
        self.assertEqual(set(self.found()), set(planted))

    def test_longer_names_and_settings_files(self):
        for text in ('DB_PASSWORD = '+'"Tr0ub4dor&3"', 'OPENAI_API_KEY='+'"abcdEFGH99887766"', '"client_secret": '+'"abcdEFGH9988"', "export DB_PASSWORD=Tr0ub4dor"+"And3"):
            self.put("one.txt", text)
            self.assertTrue(self.found(), text[:12])
            self.git("commit", "-q", "--amend", "--allow-empty", "-m", "x")
            self.git("reset", "-q", "--hard", "HEAD~1")
        self.put("two.py", "password=getpass.getpass()\npassword=read_one()\napi_key=None\n")
        self.assertFalse(self.found())

    def test_keys_in_notes(self):
        self.put("b.txt", "x", "the key is ghp_"+"a1B2"*9)
        self.assertEqual(set(self.found()), {"an access key"})
        self.git("reset", "-q", "--hard", "HEAD~1")
        self.assertFalse(self.found())
        self.git("tag", "-a", "v1", "-m", "for someone@mail.invalid")
        self.assertEqual(self.found(), {"your e-mail address": {"the notes of a commit"}})

    def test_what_was_deleted_counts(self):
        self.put("key.txt", "-----BEGIN RSA "+"PRIVATE KEY-----\n")
        self.git("rm", "-q", "key.txt")
        self.git("commit", "-q", "-m", "gone")
        self.assertEqual(self.found(), {"a private key": {"key.txt (an older version)"}})

    def test_names_and_notes(self):
        self.put(".env", "A=1")
        self.put("keys/id_ed25519", "x")
        self.assertEqual(self.found()["a file that usually holds secrets"], {".env", "keys/id_ed25519"})
        self.put("c.txt", "x", "mail someone@mail.invalid")
        self.assertIn("the notes of a commit", self.found()["your e-mail address"])

    def test_values_are_not_shown_and_trouble_stops(self):
        self.put("key.txt", 'api_key = "'+"Zx81"*4+'"')
        run = lambda *a: subprocess.run([sys.executable, "-I", str(TOOL/"private_check.py"), *a], capture_output=True, text=True, timeout=60)
        seen = run(str(self.root), "HEAD")
        self.assertEqual(seen.returncode, 1)
        self.assertIn("key.txt", seen.stdout)
        self.assertNotIn("Zx81", seen.stdout+seen.stderr)
        runner = run("--secrets-only", str(self.root), "HEAD")
        self.assertEqual(runner.returncode, 1)
        self.assertIn("key.txt", runner.stdout)
        self.assertNotIn("Zx81", runner.stdout+runner.stderr)
        for wrong in ((str(self.root), "nothing"), (str(self.root/"none"), "HEAD")):
            self.assertEqual(run(*wrong).returncode, 2)


if __name__ == "__main__":
    unittest.main()
