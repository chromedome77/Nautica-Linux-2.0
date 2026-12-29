from pathlib import Path
import subprocess
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Guard import preflight


NAME = "sample-app_3.4+test"


def record(version, name=NAME):
    if not version:
        return subprocess.CompletedProcess([], 1, b"", f"error: package '{name}' was not found\n".encode())
    return subprocess.CompletedProcess([], 0, f"Name            : {name}\nVersion         : {version}\n".encode(), b"")


class Preflight(unittest.TestCase):
    def setUp(self):
        self.enterContext(patch("socket.socket", side_effect=AssertionError("unexpected network")))
        self.enterContext(patch("socket.getaddrinfo", side_effect=AssertionError("unexpected DNS")))
        self.command = self.enterContext(patch.object(preflight.subprocess, "run", side_effect=AssertionError("unexpected command")))

    def check(self, value, level, evidence):
        result = preflight.review(value)
        self.assertEqual(set(result), {"level", "title", "detail", "step"})
        self.assertEqual(result["level"], level)
        self.assertIn(evidence, str(result))
        for key in ("title", "detail", "step"):
            self.assertTrue(0 < len(result[key]) <= (75 if key == "title" else 165))
            self.assertNotRegex(result[key], r"[:;]|private|secret|sample-app|\.test|2\.7-1")

    def test_link_is_text_only(self):
        for url in ("https://private.test/secret.tar.zst", "HTTPS://private.test:443/secret-v2.7.exe",
                    "https://private.test/secret.pkg.tar.xz", "https://private.org.uk/secret"):
            self.check(url, "info", "text only")
        self.check("http://private.test/secret", "urgent", "plain HTTP")
        self.check("https://private.test:secret@another.test/secret", "urgent", "login field")
        self.check("https://private.test:8443/secret", "review", "nonstandard port")
        self.check("https://private/secret", "review", "single name")
        self.command.assert_not_called()

    def test_disguise_and_ambiguous_destinations(self):
        for path in ("secret.pdf.exe", "secret.png%252Edesktop", "secret.zip.AppImage", "secret.pdf%20.sh",
                     "d?filename=secret.docx%2Ecmd", "secret.jpg.SCR?token=secret"):
            self.check("https://private.test/" + path, "urgent", "disguise")
        for host in ("private.org.attacker.test", "private.com-secure.test", "private.org.attacker"):
            self.check("https://" + host, "review", "longer destination")
        for host in ("127.0.0.1", "[2001:db8::1]", "2130706433", "0x7f000001", "127.1"):
            self.check("https://" + host, "review", "numeric")
        for host in ("xn--e1afmkfd.test", "privаte.test"):
            self.check("https://" + host, "review", "international")
        for path in ("secret\u202eexe", "%E2%80%AEsecret", "secret%00"):
            self.check("https://private.test/" + path, "urgent", "hidden")
        self.check("https://private.test\\another.test", "urgent", "backslash")
        self.check("https://private.test%40another.test", "urgent", "encoded destination")
        self.command.assert_not_called()

    def test_malformed_input_does_not_reach_pacman(self):
        for value in ("", None, "file:///secret", "https://[invalid", "https:///secret", "https://private.test:99999",
                      "https://-private.test", "-Syu", "--help", "private.test/secret", "secret;true",
                      "secret@private.test", "secret test", "secret && exit", "x"*129, "https://"+"x"*4096):
            self.check(value, "review", "couldn’t read")
        self.command.assert_not_called()

    def test_limited_read_only_command(self):
        self.command.side_effect = [record("2.7-1"), record("2.7-1")]
        self.check(NAME, "info", "probably don’t need")
        self.assertEqual(self.command.call_count, 2)
        for flag, call in zip(("-Si", "-Qi"), self.command.call_args_list):
            self.assertEqual(call.args, (["/usr/bin/pacman", flag, "--", NAME],))
            self.assertFalse(call.kwargs.get("shell"))
            self.assertEqual(call.kwargs["env"], {"LC_ALL": "C", "PATH": "/usr/bin"})
            self.assertEqual(call.kwargs["stdin"], subprocess.DEVNULL)
            self.assertLessEqual(call.kwargs["timeout"], 5)

    def test_repository_and_installation_cases(self):
        for indexed, installed, level, evidence in [
                ("1.0", "2.7-1", "review", "differs"), ("2.7-1", None, "info", "separate download"),
                (None, "2.7-1", "review", "is installed"), (None, None, "review", "no installed copy")]:
            self.command.side_effect = [record(indexed), record(installed)]
            self.check(NAME, level, evidence)

    def test_inconclusive_is_not_absent(self):
        for bad in [record("1", "other"), subprocess.TimeoutExpired([], 4), FileNotFoundError(),
                    subprocess.CompletedProcess([], 1, b"", b"error: cannot open database"),
                    subprocess.CompletedProcess([], 0, b"name missing", b""),
                    subprocess.CompletedProcess([], 0, record("1").stdout*2, b"")]:
            self.command.side_effect = [bad]
            self.check(NAME, "review", "couldn’t complete")
