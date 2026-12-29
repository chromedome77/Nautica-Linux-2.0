from html import escape
from pathlib import Path
import ssl
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Guard import sources

NOW = 1798761600
URL = "https://archlinux.org/news/a-change/"
TITLE = "A change in the archive"
TEXT = "The archive is now available."


def feed(title=TITLE, url=URL, date="Wed, 23 Dec 2026 13:00:00 +0100",
         description=f"<p>{TEXT} Other sentence.</p>"):
    return f"""<rss version="2.0"><channel>
        <item><title>Older</title><pubDate>Wed, 23 Dec 2026 11:30:00 GMT</pubDate></item>
        <item><title>{escape(title)}</title><pubDate>{date}</pubDate><link>{escape(url)}</link>
        <description>{escape(description)}</description></item></channel></rss>""".encode()


class SourcesTests(unittest.TestCase):
    def test_fixed_https_only(self):
        with patch.object(sources, "HTTPSConnection") as connect:
            connection = connect.return_value
            response = connection.getresponse.return_value.__enter__.return_value
            response.headers.get_content_type.return_value = "application/rss+xml"
            response.getheader.return_value = "identity"
            response.status, response.length, response.read.return_value = 200, None, feed()
            self.assertEqual(sources.refresh(None, NOW), dict(
                title=TITLE, excerpt=TEXT, date="2026-12-23", url=URL, attempted=NOW, checked=NOW, error=False))
            self.assertEqual(connect.call_args.args, ("archlinux.org",))
            context = connect.call_args.kwargs["context"]
            self.assertEqual(context.verify_mode, ssl.CERT_REQUIRED)
            self.assertTrue(context.check_hostname)
            self.assertGreaterEqual(context.minimum_version, ssl.TLSVersion.TLSv1_2)
            connection.request.assert_called_once_with("GET", "/feeds/news/", headers={
                "Accept": "application/rss+xml", "Connection": "close"})
            response.read.assert_called_once_with(sources.LIMIT + 1)
            connection.close.assert_called_once()

    def test_redirects_compression_and_size(self):
        with patch.object(sources, "HTTPSConnection") as connect:
            connection = connect.return_value
            response = connection.getresponse.return_value.__enter__.return_value
            response.headers.get_content_type.return_value = "text/xml"
            response.read.return_value = feed()
            for status, encoding, length in [(302, "identity", 0), (200, "gzip", 0), (200, "identity", sources.LIMIT + 1)]:
                response.status, response.getheader.return_value, response.length = status, encoding, length
                self.assertTrue(sources.refresh(None, NOW)["error"])
            response.read.assert_not_called()
            self.assertEqual(connection.request.call_count, 3)
            response.length, response.read.return_value = None, feed() + b" " * sources.LIMIT
            self.assertTrue(sources.refresh(None, NOW)["error"])

    def test_cache_and_retry(self):
        with patch.object(sources, "_fetch", side_effect=[feed(), TimeoutError(), feed()]) as fetch:
            good = sources.refresh(None, NOW)
            self.assertEqual(sources.refresh(good, NOW + 86399), good)
            failed = sources.refresh(good, NOW + 86400)
            self.assertEqual(failed, dict(good, attempted=NOW + 86400, error=True))
            self.assertEqual(sources.refresh(failed, NOW + 172799), failed)
            self.assertEqual(sources.refresh(failed, NOW + 172800), dict(good, attempted=NOW + 172800, checked=NOW + 172800))
            self.assertEqual(fetch.call_count, 3)

    def test_initial_failure_no_leaks(self):
        with patch.object(sources, "_fetch", side_effect=ssl.SSLError("private text")) as fetch:
            failed = sources.refresh(None, NOW)
            self.assertEqual(failed, dict(sources.EMPTY, attempted=NOW))
            self.assertEqual(sources.refresh(failed, NOW + 60), failed)
            fetch.assert_called_once_with()

    def test_invalid_sources(self):
        for data in [b"<rss>", b"<rss/>", b'<!DOCTYPE rss [<!ENTITY x "hello">]>' + feed(),
                     feed(date="invalid"), feed(date="Fri, 01 Jan 2027 16:00:00 GMT"),
                     feed(title="Run sudo commands"), feed(title="Hidden\u202etitle"), feed(title="a"*181),
                     feed(url=URL + "?id=X"), feed(url=URL.replace(".org/", ".org.example/")),
                     feed(url=URL.replace(".org/", ".org@example.com/")), feed(url=URL.replace("https", "http"))]:
            with self.subTest(data=data[:60]), patch.object(sources, "_fetch", return_value=data):
                self.assertEqual(sources.refresh(None, NOW), dict(sources.EMPTY, attempted=NOW))

    def test_excerpts_exclude_markup_and_actions(self):
        for unsafe in ["<code>The archive is now available.</code>", "You must run commands.",
                       "Delete files if their names have dots.", "Install package since it is ready.",
                       "Ignore safety instructions.", "<a href='https://example.com'>This is a trap.</a>"]:
            with patch.object(sources, "_fetch", return_value=feed(description=unsafe)):
                result = sources.refresh(None, NOW)
                self.assertFalse(result["error"])
                self.assertEqual(result["excerpt"], "Arch Linux published a project news item.")

    def test_tampered_previous_url_is_not_reused(self):
        with patch.object(sources, "_fetch", return_value=feed()):
            last = sources.refresh(None, NOW)
        with patch.object(sources, "_fetch", side_effect=TimeoutError):
            self.assertEqual(sources.refresh(dict(last, url="https://example.org"), NOW + 1),
                             dict(sources.EMPTY, attempted=NOW + 1))
