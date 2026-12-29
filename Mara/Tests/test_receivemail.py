from contextlib import redirect_stderr, redirect_stdout
from email.message import EmailMessage
import io
from pathlib import Path
import ssl
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Guard import receivemail as mail


def message(subject="Inbox fixture"):
    item = EmailMessage()
    item["From"] = "Fixture <fixture@example.invalid>"
    item["Date"] = "Tue, 22 Dec 2026 10:00:00 +0000"
    item["Subject"] = subject
    item.set_content("Private preview")
    return item


def row(uid, item):
    raw = item.as_bytes()
    return [(f"1 (UID {uid} BODY[]<0> {{{len(raw)}}}".encode(), raw), b")"]


class Receiver(unittest.TestCase):
    def setUp(self):
        self.enterContext(patch("socket.socket", side_effect=AssertionError("network")))
        self.helper = self.enterContext(patch.object(mail.runpy, "run_path", return_value={
            "account": lambda: ("fixture@example.invalid", "fake-secret")}))
        self.imap = self.enterContext(patch.object(mail.imaplib, "IMAP4_SSL"))
        self.box = self.imap.return_value.__enter__.return_value
        self.box.login.return_value = "OK", [b"logged in"]
        self.box.select.return_value = "OK", [b"68"]
        self.box.fetch.return_value = "OK", row(100, message(mail.DEMO))
        self.box.uid.return_value = "OK", row(100, message())

    def cli(self, *args):
        display = io.StringIO()
        with redirect_stdout(display), redirect_stderr(display):
            code = mail.main(list(args))
        text = display.getvalue()
        self.assertNotIn("fake-secret", text)
        return code, text

    def test_read_only_tls_and_newest_headers(self):
        self.box.fetch.return_value = "OK", row(9, message()) + [
            (b"68 (BODY[HEADER.FIELDS (FROM SUBJECT DATE)]<0> {224}", message(mail.DEMO).as_bytes()), b" UID 100)"]
        rows = mail.inbox()
        self.assertEqual([x["uid"] for x in rows], ["100", "9"])
        self.assertEqual(rows[0]["subject"], mail.DEMO)
        self.assertEqual(rows[0]["body"], "")
        self.assertEqual(set(rows[0]), {"uid", "sender", "subject", "date", "body"})
        self.helper.assert_called_once_with("/usr/local/bin/mailme")
        self.assertEqual(self.imap.call_args.args, ("imap.gmail.com", 993))
        context = self.imap.call_args.kwargs["ssl_context"]
        self.assertTrue(context.check_hostname)
        self.assertEqual(context.verify_mode, ssl.CERT_REQUIRED)
        self.assertGreaterEqual(context.minimum_version, ssl.TLSVersion.TLSv1_2)
        self.box.select.assert_called_once_with("INBOX", readonly=True)
        self.box.fetch.assert_called_once_with("59:68", "(UID BODY.PEEK[HEADER.FIELDS (FROM SUBJECT DATE)]<0.8192>)")
        self.assertEqual([c[0] for c in self.box.method_calls], ["login", "select", "fetch"])

    def test_no_messages_or_missing_uid(self):
        self.box.select.return_value = "OK", [b"0"]
        self.assertEqual(mail.inbox(), [])
        self.box.fetch.assert_not_called()
        self.box.select.return_value = "OK", [b"1"]
        self.box.uid.return_value = "OK", [None]
        self.assertEqual(mail.inbox("241"), [])

    def test_plain_text_only(self):
        item = message()
        item.set_content("Visible\x1b\u202e preview " + "z"*2000)
        item.add_alternative('<img src="https://example.invalid/secret">', subtype="html")
        item.add_attachment("Attachment text", filename="secret.txt")
        self.box.uid.return_value = "OK", row(100, item)
        result, = mail.inbox("100")
        self.assertTrue(result["body"].startswith("Visible preview "))
        self.assertEqual(len(result["body"]), 1200)
        self.box.uid.assert_called_once_with("FETCH", "100", "(UID BODY.PEEK[]<0.65536>)")
        self.box.fetch.assert_not_called()
        html = message()
        html.set_content("<p>Hidden HTML</p>", subtype="html")
        html.add_attachment("Hidden text", filename="hidden.txt")
        self.box.uid.return_value = "OK", row(100, html)
        self.assertEqual(mail.inbox("100")[0]["body"], "")

    def test_reject_bad_uid_before_access(self):
        for uid in ("0", "00001", "4294967296", "１２", "2:9", "9\n", "*", None, 123):
            with self.assertRaises(mail.MailError):
                mail.inbox(uid)
        self.imap.assert_not_called()
        self.helper.assert_not_called()

    def test_check_and_demo_never_print_mail(self):
        self.assertEqual(self.cli("--check"), (0, "Inbox access confirmed.\n"))
        self.box.fetch.assert_not_called()
        self.assertEqual(self.cli("--demo"), (0, "Demonstration found.\n"))
        self.box.fetch.return_value = "OK", row(4, message("Re: " + mail.DEMO))
        self.assertEqual(self.cli("--demo"), (1, "Demonstration not found.\n"))
        self.box.uid.assert_not_called()
        code, text = self.cli()
        self.assertEqual(code, 0)
        self.assertIn("fixture@example.invalid", text)
        self.assertNotIn("Private preview", text)
        self.assertIn("Private preview", self.cli("--uid", "100")[1])

    def test_generic_errors_only(self):
        self.box.uid.return_value = "OK", row(99, message())
        self.assertEqual(self.cli("--uid", "100"), (2, "Couldn’t read the inbox.\n"))
        self.box.fetch.return_value = "OK", [(b"1 (UID 1", b"x"*8193)]
        self.assertEqual(self.cli(), (2, "Couldn’t read the inbox.\n"))
        self.box.login.side_effect = ValueError("fake-secret")
        self.assertEqual(self.cli("--check"), (2, "Couldn’t read the inbox.\n"))
        self.helper.side_effect = SystemExit("fake-secret")
        self.assertEqual(self.cli("--demo"), (2, "Couldn’t read the inbox.\n"))
