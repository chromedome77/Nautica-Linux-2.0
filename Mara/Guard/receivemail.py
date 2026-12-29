#!/usr/bin/python3 -IB
"""Read the existing mailme account over Gmail IMAP. Never alter the mailbox."""
from contextlib import redirect_stderr, redirect_stdout
from email import policy
from email.parser import BytesHeaderParser, BytesParser
import imaplib
import io
import os
from pathlib import Path
import re
import runpy
import ssl
import stat
import sys
import unicodedata

HELPER = Path("/usr/local/bin/mailme")
DEMO = "Mara · Watch demonstration — no action needed"
HEADER_LIMIT, MESSAGE_LIMIT = 8192, 65536


class MailError(Exception):
    pass


def _credentials():
    owner = os.stat("/usr/bin/python3").st_uid
    for path in (*HELPER.parents, HELPER):
        info = path.lstat()
        kind = stat.S_ISREG if path == HELPER else stat.S_ISDIR
        if not kind(info.st_mode) or info.st_uid != owner or info.st_mode & 0o022:
            raise MailError
    with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
        pair = runpy.run_path(str(HELPER))["account"]()
    if not isinstance(pair, tuple) or len(pair) != 2 or not all(isinstance(x, str) and x for x in pair):
        raise MailError
    return pair


def _text(value, limit):
    clean = "".join(" " if unicodedata.category(c).startswith("C") else c for c in str(value))
    return " ".join(clean.split())[:limit]


def _excerpt(part, depth=0):
    if depth > 8 or part.get_content_disposition() == "attachment" or part.get_filename() is not None:
        return ""
    if part.get_content_maintype() == "multipart":
        for child in part.iter_parts():
            text = _excerpt(child, depth + 1)
            if text:
                return text
    if part.get_content_type() == "text/plain" and not part.is_multipart():
        try:
            return _text(part.get_content(errors="replace"), 1200)
        except (LookupError, UnicodeError):
            return _text((part.get_payload(decode=True) or b"").decode("utf-8", "replace"), 1200)
    return ""


def _valid(uid):
    return isinstance(uid, str) and re.fullmatch(r"[1-9][0-9]{0,9}", uid) and int(uid) <= 4294967295


def _records(rows, uid):
    items = {}
    for i, row in enumerate(rows):
        if not isinstance(row, tuple):
            continue
        meta, raw = row
        if len(raw) > (MESSAGE_LIMIT if uid else HEADER_LIMIT):
            raise MailError
        # IMAP may put the UID after the literal, in a separate response fragment.
        if i+1 < len(rows) and isinstance(rows[i+1], bytes) and rows[i+1].startswith(b" "):
            meta += rows[i+1]
        number, = re.findall(rb"\bUID +([0-9]+)\b", meta, re.I)
        number = number.decode("ascii")
        if not _valid(number) or (uid and number != uid) or number in items or len(items) >= 10:
            raise MailError
        parser = BytesParser if uid else BytesHeaderParser
        message = parser(policy=policy.default).parsebytes(raw)
        items[number] = dict(uid=number, sender=_text(message.get("From", ""), 160),
                             subject=_text(message.get("Subject", ""), 240),
                             date=_text(message.get("Date", ""), 64),
                             body=_excerpt(message) if uid else "")
    return [items[n] for n in sorted(items, key=int, reverse=True)]


def _read(uid, check=False):
    try:
        if uid != "" and not _valid(uid):
            raise MailError
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        context.minimum_version = ssl.TLSVersion.TLSv1_2
        context.load_verify_locations("/etc/ssl/cert.pem")
        account = _credentials()
        with imaplib.IMAP4_SSL("imap.gmail.com", 993, ssl_context=context, timeout=12) as mail:
            status, _ = mail.login(*account)
            del account
            if status != "OK":
                raise MailError
            status, result = mail.select("INBOX", readonly=True)
            if status != "OK":
                raise MailError
            count = int(result[0])
            if check or count == 0:
                return []
            if uid:
                status, rows = mail.uid("FETCH", uid, f"(UID BODY.PEEK[]<0.{MESSAGE_LIMIT}>)")
            else:
                status, rows = mail.fetch(f"{max(1, count-9)}:{count}",
                    f"(UID BODY.PEEK[HEADER.FIELDS (FROM SUBJECT DATE)]<0.{HEADER_LIMIT}>)")
            if status != "OK":
                raise MailError
            return _records(rows, uid)
    except (Exception, SystemExit):
        raise MailError("Couldn’t read the inbox.") from None


def inbox(uid: str = "") -> list[dict]:
    return _read(uid)


def main(args):
    try:
        if args == ["--check"]:
            _read("", check=True)
            print("Inbox access confirmed.")
            return 0
        if args == ["--demo"]:
            found = any(row["subject"] == DEMO for row in inbox())
            print("Demonstration found." if found else "Demonstration not found.")
            return 0 if found else 1
        if args and not (len(args) == 2 and args[0] == "--uid" and _valid(args[1])):
            print("Usage  receivemail [--check | --demo | --uid NUMBER]", file=sys.stderr)
            return 2
        items = inbox(args[1] if args else "")
        if not items:
            print("No matching messages.")
        for item in items:
            print(item["uid"], item["date"], item["sender"], item["subject"], sep="    ")
            if args:
                print(item["body"] or "No plain text in the preview.")
        return 0
    except (Exception, KeyboardInterrupt):
        print("Couldn’t read the inbox.", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
