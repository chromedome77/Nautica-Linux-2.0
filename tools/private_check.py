#!/usr/bin/python3 -I
"""Looks for passwords, keys and personal details in everything that a backup would send. private_check.py FOLDER COMMIT…

Every version of every file that leads to these commits counts, because older ones are sent along. It says what kind of thing
is where, never the thing itself. The search terms come from this computer at that moment and are kept nowhere.
Exit code 0: nothing found. 1: something was found. 2: it could not check, which has to stop an upload too."""
import collections
import os
from pathlib import Path
import pwd
import re
import socket
import subprocess
import sys

HOME = Path.home()
# Also as the end of a longer name, such as DB_PASSWORD or OPENAI_API_KEY.
SECRET = rb"(?:password|passwd|passphrase|psk|api_?key|auth_?token|access_?token|secret_?key|client_?secret)"
KEYS = {
    "a private key": rb"-----BEGIN [A-Z ]*PRIVATE KEY",
    "an access key": rb"gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{40,}|sk-(?:ant|proj)-[A-Za-z0-9_-]{20,}|AKIA[0-9A-Z]{16}|AIza[0-9A-Za-z_-]{35}|xox[abp]-[0-9A-Za-z-]{10,}",
    "a password's fingerprint": rb"\$(?:5|6|y|2[aby]|argon2id?)\$[A-Za-z0-9./$=,+]{30,}",
    "a password": rb"(?i)" + SECRET + rb"[\"']?[ \t]*[=:][ \t]*[\"']([^\"'\s{}$%<>]{6,})[\"']",
    # Settings files have no quotes. There a digit tells a password from a name in a program.
    "a password in a settings file": rb"(?im)^[ \t]*(?:export[ \t]+)?[a-z0-9_.-]*" + SECRET + rb"[ \t]*=[ \t]*(?=\S*[0-9])([^\s\"'(){}\[\]$%<>,;]{8,})[ \t\r]*$",
    "a sign-in within an address": rb"https?://[^/\s:@\"'<{]+:([^/\s@\"'<{$%]+)@",
}
# Values that only tests and examples have. Anything else that looks like a password stops the backup.
SAMPLE = re.compile(rb"(?i)sample|example|test|secret|password|dummy|1234|xxxx|changeme|passwort")
NAMES = re.compile(r"(?i)(^|/)(id_(rsa|ed25519|ecdsa)|\.env|\.netrc|\.git-credentials|hosts\.yml|login data|cookies(\.sqlite)?|key4\.db|logins\.json|"
                   r"[^/]*\.(kdbx|keyring|pem|p12|pfx|ovpn|nmconnection)|\.?bash_history|\.?zsh_history)$")


def output(*command):
    try:
        return subprocess.run(command, capture_output=True, text=True, timeout=20).stdout
    except (OSError, subprocess.SubprocessError):
        return ""


def own():
    """What points to this person, this computer and their work."""
    terms = collections.defaultdict(set)
    me = pwd.getpwuid(os.getuid())
    terms["your home folder or account name"].add(me.pw_name)
    if (name := me.pw_gecos.split(",")[0].strip()) != me.pw_name:
        terms["your name"].add(name)
    terms["this computer's name"].add(socket.gethostname())
    for path in Path("/sys/class/net").glob("*/address"):
        if (address := path.read_text().strip()) != "00:00:00:00:00:00":
            terms["a network address of this computer"].add(address)
    for path in ("/etc/machine-id", "/sys/class/dmi/id/product_serial", "/sys/class/dmi/id/board_serial"):
        try:
            terms["this computer's number"].add(Path(path).read_text().strip())
        except OSError:
            pass
    for line in output("nmcli", "-g", "NAME,TYPE", "connection").splitlines():
        if "wireless" in line:
            name = line.rpartition(":")[0].replace("\\:", ":")
            terms["the name of your Wi-Fi"] |= {name, output("nmcli", "-g", "802-11-wireless.ssid", "connection", "show", name).strip()}
    mail = re.compile(r"[A-Za-z0-9._%+-]+@(?:[A-Za-z0-9-]+\.)+[A-Za-z]{2,}")
    for text in (output("git", "config", "--global", "user.email"), read(HOME/".claude.json")):
        terms["your e-mail address"] |= {m for m in mail.findall(text) if "noreply" not in m and not m.endswith(("anthropic.com", "example.com", "example.org"))}
    # The workplace: names of servers that Citrix's own files on this computer mention, without those that everybody has.
    known = re.compile(r"(^|\.)(citrix\w*|cloud|microsoft\w*|windows\w*|google\w*|github\w*|w3|example|gnome|mozilla|launchdarkly|digicert|verisign|pendo|"
                       r"adobe|live|office\w*|sharepoint|outlook|gmail|archlinux|apple|python|openssl|gnu|freedesktop|xfree86|x)\.")
    for path in [*HOME.glob(".ICAClient/logs/*"), *HOME.glob(".ICAClient/*.ini")]:
        if path.is_file() and path.stat().st_size < 30_000_000:
            for host in set(re.findall(r"\b(?:[a-z0-9-]+\.)+(?:com|net|org|edu|gov|cloud|local|corp|law|us|ca|uk)\b", read(path).lower())):
                if not known.search("."+host):
                    terms["an address of your workplace"].add(host)
    plain = {"localhost", "archlinux", "arch", "linux", "pacific", "user", "home", "default string", "to be filled by o.e.m."}
    return {kind: {v.lower().encode() for v in values if len(v) >= 5 and v.lower() not in plain} for kind, values in terms.items()}


def read(path):
    try:
        return path.read_text(errors="replace")
    except OSError:
        return ""


def check(folder, commits, terms):
    git = ["git", "-C", folder]
    listed = subprocess.run([*git, "rev-list", "--objects", *commits], capture_output=True, check=True).stdout.decode("utf-8", "replace")
    paths = dict(line.split(" ", 1) for line in listed.splitlines() if " " in line)
    current = subprocess.run([*git, "ls-tree", "-r", commits[-1]], capture_output=True, check=True).stdout.decode("utf-8", "replace")
    now = {line.split()[2] for line in current.splitlines()}
    rules = {kind: re.compile(rule) for kind, rule in KEYS.items()}
    word = {kind: re.compile(b"|".join(rb"(?<![a-z0-9])"+re.escape(v)+rb"(?![a-z0-9])" for v in values)) for kind, values in terms.items() if values}
    found, count = collections.defaultdict(set), 0
    said = subprocess.run([*git, "log", "--format=%an%n%ae%n%cn%n%ce%n%B", *commits], capture_output=True, check=True).stdout
    # Tags go along with the commits that they mark.
    for commit in commits:
        said += subprocess.run([*git, "for-each-ref", "--merged", commit, "--format=%(refname)%0a%(taggername)%0a%(taggeremail)%0a%(contents)", "refs/tags"],
                               capture_output=True, check=True).stdout
    for kind, rule in word.items():
        if rule.search(said.lower()):
            found[kind].add("the notes of a commit")
    for kind, rule in rules.items():
        if any(not (hit.lastindex and SAMPLE.search(hit[1])) for hit in rule.finditer(said)):
            found[kind].add("the notes of a commit")
    with subprocess.Popen([*git, "cat-file", "--batch"], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as reader:
        for number, name in paths.items():
            reader.stdin.write(number.encode()+b"\n")
            reader.stdin.flush()
            head = reader.stdout.readline().split()
            data = reader.stdout.read(int(head[2]))
            reader.stdout.read(1)
            if head[1] != b"blob":
                continue
            count += 1
            place = name if number in now else name+" (an older version)"
            if NAMES.search(name):
                found["a file that usually holds secrets"].add(place)
            low = data.lower()
            for kind, rule in word.items():
                if rule.search(low) or rule.search(name.lower().encode()):
                    found[kind].add(place)
            for kind, rule in rules.items():
                for hit in rule.finditer(data):
                    # A translated word for "password" is no password.
                    if not (hit.lastindex and (SAMPLE.search(hit[1]) or name.endswith(".strings"))):
                        found[kind].add(place)
        reader.stdin.close()
    if not count:
        raise ValueError("no files")
    return found, count


def main():
    args=sys.argv[1:]
    runner=args[:1]==["--secrets-only"]
    if runner:
        args=args[1:]
    if len(args)<2:
        sys.exit("private_check.py [--secrets-only] FOLDER COMMIT…")
    try:
        found, count = check(args[0], args[1:], {} if runner else own())
    except (OSError, ValueError, IndexError, subprocess.SubprocessError) as wrong:
        print(f"  The check for private details didn't work ({type(wrong).__name__}).")
        return 2
    for kind, places in found.items():
        print(f"  Found {kind}:")
        for place in sorted(places)[:8]:
            print("     ", place)
        if len(places) > 8:
            print(f"      and {len(places)-8} more")
    if not found:
        scope = "passwords or keys" if runner else "passwords, keys or personal details"
        print(f"  Checked {count} versions of files: no {scope}.")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
