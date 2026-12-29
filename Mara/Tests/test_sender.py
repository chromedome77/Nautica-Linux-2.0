from contextlib import redirect_stderr, redirect_stdout
import io
import json
from pathlib import Path
import ssl
import sys
import tempfile
import unittest
from unittest.mock import patch
import warnings

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Guard import sender

OWNER = "owner.name+tag@googlemail.com"
SECOND = "second.test@gmail.com"
PASSWORD = "abcdefghijklmnop"


class Sender(unittest.TestCase):
    def setUp(self):
        self.home = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.marker = self.home / ".local/state/mara-watch/secondary"
        self.enterContext(patch.object(Path, "home", return_value=self.home))
        self.enterContext(patch.object(sender.receivemail, "_credentials", return_value=(OWNER, "owner-secret")))
        self.enterContext(patch("socket.socket", side_effect=AssertionError("network")))
        self.run = self.enterContext(patch.object(sender.subprocess, "run"))
        self.run.return_value.returncode = 0
        self.run.return_value.stdout = json.dumps([SECOND, PASSWORD]).encode()
        self.imap = self.enterContext(patch.object(sender.imaplib, "IMAP4_SSL"))
        self.smtp = self.enterContext(patch.object(sender.smtplib, "SMTP_SSL"))
        self.imap.return_value.__enter__.return_value.login.return_value = ("OK", [])
        self.smtp.return_value.__enter__.return_value.login.return_value = (235, b"")
        self.prompt = self.enterContext(patch.object(sender.getpass, "getpass", side_effect=[SECOND, PASSWORD]))

    def setup_cli(self, tty=True):
        out = io.StringIO()
        with redirect_stderr(out), redirect_stdout(out), patch.object(sys.stdin, "isatty", return_value=tty), \
                patch.object(out, "isatty", return_value=tty):
            code = sender.setup()
        for value in (OWNER, SECOND, PASSWORD, "owner-secret"):
            self.assertNotIn(value, out.getvalue())
        return code

    def test_default_does_not_alter_existing_account(self):
        self.assertFalse(sender.configured())
        self.assertEqual(sender.accounts(), (OWNER, OWNER, "owner-secret"))
        self.run.assert_not_called()
        self.assertFalse(self.marker.exists())

    def test_tls_keyring_and_empty_marker(self):
        self.assertEqual(self.setup_cli(), 0)
        self.assertTrue(sender.configured())
        self.assertEqual(self.marker.read_bytes(), b"")
        self.assertEqual(self.marker.stat().st_mode & 0o077, 0)
        for client, endpoint, key in [(self.imap, ("imap.gmail.com", 993), "ssl_context"),
                                      (self.smtp, ("smtp.gmail.com", 465), "context")]:
            self.assertEqual(client.call_args.args, endpoint)
            ctx = client.call_args.kwargs[key]
            self.assertTrue(ctx.check_hostname)
            self.assertEqual(ctx.verify_mode, ssl.CERT_REQUIRED)
            client.return_value.__enter__.return_value.login.assert_called_once_with(SECOND, PASSWORD)
        self.run.assert_called_once()
        call = self.run.call_args
        self.assertEqual(call.args[0][:2], ["/usr/bin/secret-tool", "store"])
        self.assertEqual(call.args[0][-4:], ["application", "local.app.Mara", "service", "gmail-sender"])
        self.assertEqual(json.loads(call.kwargs["input"]), [SECOND, PASSWORD])
        for value in (SECOND, PASSWORD):
            self.assertNotIn(value, str(call.args) + str(call.kwargs["env"]))
        self.assertEqual(sender.accounts(), (OWNER, SECOND, PASSWORD))
        self.assertEqual(self.run.call_args.args[0][1], "lookup")

    def test_no_tty_or_echo_fallback(self):
        self.assertEqual(self.setup_cli(False), 1)
        self.prompt.assert_not_called()
        self.prompt.side_effect = lambda _: warnings.warn(PASSWORD, sender.getpass.GetPassWarning)
        self.assertEqual(self.setup_cli(), 1)
        self.imap.assert_not_called()
        self.run.assert_not_called()

    def test_owner_alias_rejected(self):
        self.prompt.side_effect = ["OwnerName@gmail.com", PASSWORD]
        self.assertEqual(self.setup_cli(), 1)
        self.imap.assert_not_called()
        self.run.assert_not_called()

    def test_failed_logins_never_store(self):
        self.imap.return_value.__enter__.return_value.login.return_value = ("NO", [])
        self.assertEqual(self.setup_cli(), 1)
        self.prompt.side_effect = [SECOND, PASSWORD]
        self.imap.return_value.__enter__.return_value.login.return_value = ("OK", [])
        self.smtp.return_value.__enter__.return_value.login.side_effect = RuntimeError(PASSWORD)
        self.assertEqual(self.setup_cli(), 1)
        self.run.assert_not_called()
        self.assertFalse(sender.configured())

    def test_keyring_failure_and_tampered_marker_fail_closed(self):
        self.run.return_value.returncode = 1
        self.assertEqual(self.setup_cli(), 1)
        self.assertFalse(sender.configured())
        sender._marker(create=True)
        with self.assertRaises(sender.SenderError):
            sender.accounts()
        self.marker.unlink()
        self.marker.symlink_to("missing")
        with self.assertRaises(sender.SenderError):
            sender.accounts()
