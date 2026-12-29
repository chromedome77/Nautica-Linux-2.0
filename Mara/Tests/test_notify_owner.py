from pathlib import Path
import os
import stat
import subprocess
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Guard import notify_owner


class NotifyOwner(unittest.TestCase):
    def setUp(self):
        self.run = self.enterContext(patch.object(notify_owner.subprocess, "run"))
        self.enterContext(patch.dict(os.environ, {"PRIVATE_TOKEN": "private-test"}))
        self.enterContext(patch('Guard.sender.configured',return_value=False))
        self.folders = []

    def inspect(self, argv, **options):
        folder = Path(options["cwd"])
        self.folders.append(folder)
        attachment = folder / "Mara-alert.txt"
        self.assertEqual(list(folder.iterdir()), [attachment])
        self.assertEqual(stat.S_IMODE(folder.stat().st_mode), 0o700)
        self.assertEqual(stat.S_IMODE(attachment.stat().st_mode), 0o600)
        body = attachment.read_text()
        self.assertEqual(body, argv[argv.index("-m") + 1])
        self.assertEqual(argv[-2:], ["--", attachment.name])
        self.assertEqual(argv[0], "/usr/local/bin/emailme")
        self.assertNotIn("--to", argv)
        self.assertNotIn("@", " ".join(argv))
        self.assertNotIn("PRIVATE_TOKEN", set(options["env"]))
        self.assertNotIn(str(folder), " ".join(argv))
        for key in ("stdin", "stdout", "stderr"):
            self.assertEqual(options[key], subprocess.DEVNULL)
        self.assertTrue(0 < options["timeout"] <= 30)
        self.assertFalse(options.get("shell"))
        return subprocess.CompletedProcess(argv, 0)

    def test_fixed_templates_and_cleanup(self):
        self.run.side_effect = self.inspect
        for kind, phrase in (("signin", "accepted remote sign-in"), ("policy", "update policy")):
            for dry in (False, True):
                with self.subTest(kind=kind, dry=dry):
                    self.assertTrue(notify_owner.send(kind, dry_run=dry))
                    argv, = self.run.call_args.args
                    subject, body = notify_owner._ALERTS[kind]
                    self.assertEqual(argv[1:-1], (["--dry-run"] if dry else []) +
                                     ["-s", subject, "-m", body, "--"])
                    self.assertIn(phrase, body)
                    self.assertFalse(self.folders[-1].exists())

    def test_invalid_kind_or_mode_never_starts_mailer(self):
        for kind in ("", "--to", "signin\nprivate-test", "notes", None, {}):
            self.assertFalse(notify_owner.send(kind))
        self.assertFalse(notify_owner.send("policy", dry_run=None))
        self.run.assert_not_called()

    def test_timeout_missing_program_and_failure_clean_up(self):
        for outcome in (FileNotFoundError(), subprocess.TimeoutExpired("emailme", 20),
                        subprocess.CompletedProcess([], 1)):
            self.run.side_effect = [outcome]
            self.assertFalse(notify_owner.send("policy"))
            self.assertFalse(Path(self.run.call_args.kwargs["cwd"]).exists())
