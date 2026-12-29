"""One public RSS request. Only bounded display text crosses into the journal."""
from datetime import datetime, timezone
from email.utils import parsedate_to_datetime
from html.parser import HTMLParser
from http.client import HTTPException, HTTPSConnection
import re
import ssl
from xml.etree import ElementTree as ET

DAY = 86400
LIMIT = 512 * 1024
ARTICLE = re.compile(r"https://archlinux\.org/news/[a-z0-9][a-z0-9_-]{0,199}/")
EMPTY = dict(title="", excerpt="", url="", date="", checked=0, attempted=0, error=True)


def _fetch():
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    context.minimum_version = ssl.TLSVersion.TLSv1_2
    context.load_verify_locations("/etc/ssl/cert.pem")
    conn = HTTPSConnection("archlinux.org", timeout=6, context=context)
    try:
        conn.request("GET", "/feeds/news/", headers={"Accept": "application/rss+xml", "Connection": "close"})
        with conn.getresponse() as response:
            if (response.status != 200 or response.getheader("Content-Encoding", "identity") != "identity"
                    or response.headers.get_content_type() not in ("application/rss+xml", "application/xml", "text/xml")
                    or response.length is not None and response.length > LIMIT):
                raise ValueError
            data = response.read(LIMIT + 1)
            if response.length or len(data) > LIMIT:
                raise ValueError
            return data
    finally:
        conn.close()


class _News(ET.TreeBuilder):
    def doctype(self, *args):
        raise ValueError


class _Paragraph(HTMLParser):
    def __init__(self):
        super().__init__()
        self.parts = []

    def handle_starttag(self, tag, attrs):
        if tag in ("p", "br", "li"):
            self.parts.append("\n")
        elif tag not in ("strong", "em", "b", "i"):
            self.parts.append("<")

    def handle_data(self, data):
        self.parts.append(data)


def _display(text, limit):
    return (isinstance(text, str) and 0 < len(text) <= limit
            and re.fullmatch(r"[\w .,:+%()\[\]'’‘“”–—-]+", text)
            and not re.search(r"--|\b(?:sudo|pacman -|curl|wget|bash|sh|systemctl|exec|ignore|run|execute|"
                              r"click|please|must|should|you|your|instructions?|https?|install|uninstall|"
                              r"remove|delete|enable|disable|send|download|upload|paste|open|visit|trust|"
                              r"enter|copy|launch|type|restart|reboot|use|follow)\b", text, re.I))


def _excerpt(html):
    paragraph = _Paragraph()
    paragraph.feed(html[:4096])
    paragraph.close()
    sentence = re.split(r"(?<=\.)\s|\n", "".join(paragraph.parts).strip(), maxsplit=1)[0]
    sentence = " ".join(sentence.split())
    if (_display(sentence, 220) and sentence.endswith(".")
            and re.match(r"(?:The|A|An|Arch Linux|This|Our|We|As of|On|Since)\b.+\b"
                         r"(?:is|are|was|were|has|have|will|had)\b", sentence, re.I)):
        return sentence
    return "Arch Linux published a project news item."


def _latest(data, now):
    rss = ET.fromstring(data, parser=ET.XMLParser(target=_News()))
    if rss.tag != "rss":
        raise ValueError
    dated = []
    for item in rss.findall("./channel/item"):
        published = parsedate_to_datetime(item.findtext("pubDate", ""))
        if not published.tzinfo or published.timestamp() > now:
            raise ValueError
        dated.append((published, item))
    date, item = max(dated, key=lambda pair: pair[0])
    title = " ".join(item.findtext("title", "").split())
    url = item.findtext("link", "").strip()
    if not _display(title, 180) or not ARTICLE.fullmatch(url):
        raise ValueError
    return dict(title=title, url=url, date=date.astimezone(timezone.utc).date().isoformat(),
                excerpt=_excerpt(item.findtext("description", "")), attempted=now, checked=now, error=False)


def _cached(previous, now):
    if not isinstance(previous, dict) or not previous.keys() >= EMPTY.keys():
        return EMPTY
    last = {key: previous[key] for key in EMPTY}
    if not all(type(last[key]) is type(value) for key, value in EMPTY.items()):
        return EMPTY
    if not 0 <= last["checked"] <= last["attempted"] <= now:
        return EMPTY
    if not last["checked"]:
        return dict(EMPTY, attempted=last["attempted"])
    if (ARTICLE.fullmatch(last["url"]) and _display(last["title"], 180)
            and _display(last["excerpt"], 220) and re.fullmatch(r"\d{4}-\d\d-\d\d", last["date"])):
        return last
    return EMPTY


def refresh(previous: dict | None, now: int) -> dict:
    last = _cached(previous, now)
    if last["attempted"] and now - last["attempted"] < DAY:
        return last
    try:
        return _latest(_fetch(), now)
    except (OSError, HTTPException, ET.ParseError, ValueError, LookupError, OverflowError):
        return dict(last, attempted=now, error=True)
