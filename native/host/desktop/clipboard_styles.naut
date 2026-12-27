"""Bold, italic, underlined and struck out: between the HTML that apps exchange and Native's marks for plain text.

The plain text always decides what is pasted. HTML only adds marks to it, and only when it says the same words, so a page
can't slip in text that the plain form doesn't show. Marks travel as “LENGTH:MASK LENGTH:MASK …”, counted in code points."""
from html import escape
from html.parser import HTMLParser
from itertools import groupby
import re

BOLD, ITALIC, UNDER, STRIKE = 1, 2, 4, 8
TAGS = {"b": BOLD, "strong": BOLD, "th": BOLD, **{f"h{n}": BOLD for n in range(1, 7)}, "i": ITALIC, "em": ITALIC, "cite": ITALIC,
        "u": UNDER, "ins": UNDER, "s": STRIKE, "strike": STRIKE, "del": STRIKE}
VOID = {"area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"}
UNSEEN = {"head", "style", "script", "title", "template"}
MARKER = re.compile(r"^[ \t]*(?:[•◦▪‣·*–-]|\d{1,4}[.)]|[a-zA-Z][.)])[ \t]", re.M)
MOST = 4000                 # runs


def blank(c):
    """LibreOffice ends its HTML with a zero."""
    return c.isspace() or c in "\u200b\u2060\ufeff\x7f" or c < " "


class Reader(HTMLParser):
    """The visible signs, without spaces, each with its mark."""
    def __init__(self):
        super().__init__()
        self.found, self.stack = [], []

    def handle_starttag(self, tag, attrs):
        if len(self.stack)>=128:
            raise ValueError("HTML too deep")
        if tag in VOID:
            return
        mark, seen = self.stack[-1][1:] if self.stack else (0, True)
        mark |= TAGS.get(tag, 0)
        css = {k.strip(): v.strip() for k, _, v in (part.partition(":") for part in (dict(attrs).get("style") or "").lower().split(";"))}
        if weight := css.get("font-weight"):        # Google Docs wraps everything in <b style="font-weight:normal">
            heavy = weight.startswith("bold") or weight[:3].isdigit() and int(weight[:3]) >= 600
            mark = mark | BOLD if heavy else mark & ~BOLD
        if slant := css.get("font-style"):
            mark = mark | ITALIC if slant.startswith(("italic", "oblique")) else mark & ~ITALIC
        line = css.get("text-decoration", "")+" "+css.get("text-decoration-line", "")
        mark |= UNDER*("underline" in line) | STRIKE*("line-through" in line)
        self.stack.append((tag, mark, seen and tag not in UNSEEN and css.get("display") != "none"))

    def handle_endtag(self, tag):
        at = next((i for i in range(len(self.stack)-1, -1, -1) if self.stack[i][0] == tag), None)
        if at is not None:
            del self.stack[at:]

    def handle_data(self, data):
        mark, seen = self.stack[-1][1:] if self.stack else (0, True)
        if seen:
            if len(self.found)+len(data)>1<<20:
                raise ValueError("HTML too long")
            self.found += [(c, mark) for c in data if not blank(c)]


def runs(text, html):
    """The marks for a plain text, or "" when there are none or the HTML says something else."""
    reader = Reader()
    try:
        reader.feed(html.decode("utf-16" if html[:2] in (b"\xff\xfe", b"\xfe\xff") else "utf-8", "replace"))
        reader.close()
    except (ValueError, AssertionError):
        return ""
    if not any(mark for _, mark in reader.found):
        return ""
    signs = [c for c, _ in reader.found]
    # The plain form of a list has bullets or numbers that HTML only draws.
    markers = {i for m in MARKER.finditer(text) for i in range(*m.span())}
    for skipped in ((), markers):
        places = [i for i, c in enumerate(text) if not blank(c) and i not in skipped]
        if [text[i] for i in places] == signs:
            break
    else:
        return ""
    marks = [0]*len(text)
    before = 0
    for n, (i, (_, mark)) in enumerate(zip(places, reader.found)):
        if n:
            marks[before+1:i] = [mark & marks[before]]*(i-before-1)      # a space is underlined between underlined words
        marks[i], before = mark, i
    parts = [f"{len(list(group))}:{mark}" for mark, group in groupby(marks)]
    return " ".join(parts) if len(parts) <= MOST else ""


def html(text, runs):
    """A text with its marks for other apps."""
    at, result = 0, '<meta charset="utf-8"><span style="white-space:pre-wrap">'
    for run in runs.split(" "):
        length, mark = map(int, run.split(":"))
        if length < 1 or not 0 <= mark < 16:
            raise ValueError("no marks")
        piece = escape(text[at:at+length], quote=False).replace("\n", "<br>")
        at += length
        for bit, tag in ((BOLD, "b"), (ITALIC, "i"), (UNDER, "u"), (STRIKE, "s")):
            if mark & bit:
                piece = f"<{tag}>{piece}</{tag}>"
        result += piece
    if at != len(text):
        raise ValueError("no marks")
    return (result+"</span>").encode()
