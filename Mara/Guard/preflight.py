"""Read a link as text or compare one name in pacman's local databases."""
import ipaddress
import re
import subprocess
import unicodedata
from urllib.parse import unquote, urlsplit


PACKAGE = re.compile(r"[a-z0-9][a-z0-9._+-]{0,127}")
LABEL = re.compile(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?")
DISGUISE = re.compile(
    r"\.(?:pdf|docx?|xlsx?|pptx?|odt|rtf|txt|csv|jpe?g|png|gif|svg|webp|mp[34]|wav|mov|zip|rar|7z)"
    r"[. ]+(?:exe|com|msi|scr|cmd|bat|ps1|vbs|lnk|js|jar|desktop|appimage|run|bin|sh|py|apk|pkg|dmg)"
    r"(?=$|[ /?&#;])", re.I)


def _advice(level, title, detail, step):
    return dict(level=level, title=title, detail=detail, step=step)


def _version(flag, name):
    result = subprocess.run(["/usr/bin/pacman", flag, "--", name], stdin=subprocess.DEVNULL,
                            capture_output=True, timeout=4, env={"LC_ALL": "C", "PATH": "/usr/bin"})
    if (result.returncode == 1 and not result.stdout
            and result.stderr.strip() == f"error: package '{name}' was not found".encode()):
        return None
    if result.returncode or result.stderr or len(result.stdout) > 262144:
        raise ValueError
    output = result.stdout.decode()
    if re.findall(r"^Name[ \t]*:[ \t]*(\S+)[ \t]*$", output, re.M) != [name]:
        raise ValueError
    version, = re.findall(r"^Version[ \t]*:[ \t]*(\S+)[ \t]*$", output, re.M)
    return version


def _package(name):
    try:
        indexed = _version("-Si", name)
        installed = _version("-Qi", name)
    except (OSError, subprocess.SubprocessError, ValueError):
        return _advice("review", "I couldn’t complete the package check.",
                       "The local package manager did not return a clear name and version comparison.",
                       "Check the installed package and the repository listing in your package manager before downloading.")
    if not indexed:
        return _advice("review", "Check the publisher before you download.",
                       "This package is installed, but I found no match in the local repository indexes." if installed else
                       "I found no installed copy or matching name in the local repository indexes. Those indexes may be out of date.",
                       "Confirm the exact package name and source with the project. Check the release signature before installing.")
    if installed == indexed:
        return _advice("info", "You probably don’t need this download.",
                       "The installed name and version match the local repository listing. I haven’t checked the contents of any download.",
                       "Try the installed copy first. Check the package manager for updates if something is missing.")
    if installed:
        return _advice("review", "Check the version before replacing your copy.",
                       "You already have this package. Its version differs from the local repository listing.",
                       "Compare versions and the package source in your package manager before changing the installed copy.")
    return _advice("info", "You may be able to skip the separate download.",
                   "I found this name in a local repository index and no matching installed package.",
                   "Check the repository and dependencies in your package manager before installing.")


def _hidden(text):
    return any(unicodedata.category(c).startswith("C") for c in text)


def _link(value):
    if _hidden(value):
        return _advice("urgent", "Get a fresh link from the publisher.",
                       "This text contains hidden characters. They can change how a destination or file type appears.",
                       "Copy a clean link from a trusted source before continuing.")
    if any(c.isspace() for c in value):
        raise ValueError
    url = urlsplit(value)
    host = (url.hostname or "").removesuffix(".")
    if url.scheme not in ("http", "https") or not host or url.port == 0 or url.netloc.endswith(":"):
        raise ValueError
    if "@" in url.netloc:
        return _advice("urgent", "Hold off on this download.",
                       "The link includes a login field. Text before the at sign can look like the publisher while the destination follows it.",
                       "Find the project through a trusted bookmark. Avoid sharing links containing login details.")
    decoded = url.path + "?" + url.query
    for _ in range(3):
        decoded = unquote(decoded, errors="strict")
    if _hidden(decoded) or "\\" in value or "\\" in decoded or "%" in host:
        issue = ("an encoded destination" if "%" in host else
                 "a hidden character" if _hidden(decoded) else "a backslash")
        return _advice("urgent", "Get a fresh link from the publisher.",
                       f"This link contains {issue}. It can change how the link is displayed or interpreted.",
                       "Use a trusted bookmark to reach the project and choose its download from there.")
    if DISGUISE.search(decoded):
        return _advice("urgent", "Leave this file unopened.",
                       "The link shows a document, media or archive ending followed by a program or script ending. That can disguise executable code.",
                       "Check the expected file type on the project’s release page and compare the signed release.")
    if url.scheme == "http":
        return _advice("urgent", "Hold off on this download.",
                       "This link uses plain HTTP. Someone on the network could change the download in transit.",
                       "Find an HTTPS download on the publisher’s site and check its release signature.")
    if not host.isascii() or any(label.startswith("xn--") for label in host.split(".")):
        return _advice("review", "Check the spelling of the destination.",
                       "The address uses international characters or their encoded form. Similar letters can make two different sites look alike.",
                       "Compare the full destination with the project’s published address or use a trusted bookmark.")
    try:
        ipaddress.ip_address(host)
        numeric = True
    except ValueError:
        numeric = re.fullmatch(r"(?:0x[a-f0-9]+|[0-9]+)(?:\.(?:0x[a-f0-9]+|[0-9]+)){0,3}", host)
    if numeric:
        return _advice("review", "Confirm who runs this server.",
                       "The destination is a numeric address. It gives you no publisher name to compare.",
                       "Look up the publisher’s download page independently and confirm the server before continuing.")
    if url.netloc.startswith("[") or len(host) > 253 or not all(LABEL.fullmatch(label) for label in host.split(".")):
        raise ValueError
    if re.search(r"\.(?:com|org|net|edu|gov|io|dev|app)(?:\.(?![a-z]{2}$)|-)", host):
        return _advice("review", "Check the end of the address.",
                       "A familiar domain ending appears inside a longer destination. The first part can resemble a different site.",
                       "Compare the entire destination with the project’s published address before downloading.")
    if "." not in host or url.port not in (None, 443):
        issue = "a single name" if "." not in host else "a nonstandard port"
        return _advice("review", "Confirm the destination first.",
                       f"This HTTPS link uses {issue}. I can’t confirm who runs that service.",
                       "Check that the publisher lists this exact destination and port.")
    return _advice("info", "Confirm the publisher before you open anything.",
                   "The link uses HTTPS. I checked its text only. I didn’t contact the server, follow redirects or inspect the file.",
                   "Use the project’s release page to verify the publisher and compare the file with a signed release.")


def review(value: str) -> dict:
    if isinstance(value, str) and 0 < len(value) <= 4096:
        if PACKAGE.fullmatch(value):
            return _package(value)
        try:
            return _link(value)
        except ValueError:
            pass
    return _advice("review", "I couldn’t read this as a link or package name.",
                   "I need one complete HTTP or HTTPS link or a single lowercase package name.",
                   "Check for missing characters, spaces or options and try again without any login details.")
