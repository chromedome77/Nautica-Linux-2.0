"""Read-only startup, repository and update policy snapshots. No contents leave this process."""
import hashlib
import json
import os
import re
from pathlib import Path
import stat
import subprocess
from urllib.parse import urlsplit

ROOT = Path("/")
LIMIT = 1 << 20
UNITS = (".service", ".timer", ".path", ".socket", ".target", ".mount", ".automount")


def digest(data):
    return hashlib.sha256(data).hexdigest()


def read(path):
    fd = os.open(path, os.O_RDONLY | os.O_CLOEXEC | os.O_NOFOLLOW | os.O_NONBLOCK)
    with os.fdopen(fd, "rb") as f:
        st = os.fstat(fd)
        if not stat.S_ISREG(st.st_mode) or st.st_size > LIMIT:
            raise ValueError
        data = f.read(LIMIT + 1)
        if len(data) != st.st_size or os.fstat(fd).st_mtime_ns != st.st_mtime_ns:
            raise ValueError
        return data


def sources(home):
    config = ROOT / "etc/pacman.conf"
    mirrorlist = ROOT / "etc/pacman.d/mirrorlist"
    for path in (config, mirrorlist):
        try:
            mode = path.stat().st_mode
        except FileNotFoundError:
            if path == mirrorlist:  # Direct Server entries do not require a mirror list.
                continue
            raise
        if not stat.S_ISREG(mode):
            raise ValueError
        if mode & 0o022:
            return {}, f"Group or other users can write to {path.name}.", True
    p = subprocess.run(["/usr/bin/pacman-conf", "--config", str(config), "--verbose"],
                       env={"LC_ALL": "C", "PATH": "/usr/bin"}, stdin=subprocess.DEVNULL,
                       capture_output=True, timeout=4, check=True)
    if p.stderr or len(p.stdout) > LIMIT:
        raise ValueError
    sections = {}
    section = None
    for line in p.stdout.decode().splitlines():
        if line.startswith("[") and line.endswith("]"):
            name = line[1:-1]
            if not name or name in sections:
                raise ValueError
            section = sections[name] = {}
        elif section is not None:
            key, sep, value = line.partition(" = ")
            if sep:
                section.setdefault(key, []).append(value)
    opts = sections.pop("options")
    global_sig = opts["SigLevel"]
    facts = {"order": list(sections), "global": global_sig}
    facts.update({k:opts.get(k,[]) for k in ("RemoteFileSigLevel", "GPGDir", "XferCommand", "HookDir")})
    facts["repositories"] = sections
    snapshot = {"config":digest(json.dumps(facts, sort_keys=True).encode())}
    required = {"PackageRequired", "PackageTrustedOnly"}
    if not {"core", "extra"} <= sections.keys():
        return snapshot, "A required Arch repository is missing.", True
    policies = [global_sig, opts.get("RemoteFileSigLevel", global_sig)]
    policies.extend(repo.get("SigLevel", global_sig) for repo in sections.values())
    if any(not required.issubset(policy) for policy in policies):
        return snapshot, "A package source allows weaker signature checks.", True
    for repo in sections.values():
        if not repo.get("Server"):
            return snapshot, "A repository has no package server.", True
        for url in repo["Server"] + repo.get("CacheServer", []):
            address = urlsplit(url)
            if address.scheme != "https" or not address.hostname:
                return snapshot, "A server does not use HTTPS.", True
    if "XferCommand" in opts:
        return snapshot, "Review the custom package download command.", True
    return snapshot, f"{len(sections)} repositories · HTTPS and trusted package signatures required.", False


def entries(folder):
    try:
        if not stat.S_ISDIR(folder.lstat().st_mode):
            raise ValueError
    except FileNotFoundError:
        return []
    return list(folder.iterdir())


def track(snapshot, path, roots, labels):
    if len(snapshot) >= 2048:
        raise ValueError
    destination = path.resolve(strict=True)
    if destination == Path("/dev/null"):  # systemd mask
        content = b"masked"
    elif not any(destination.is_relative_to(folder) for folder in roots):
        raise ValueError
    else:
        content = read(destination)
    # A retarget to an identical unit still changes the startup chain.
    identity = os.fsencode(destination)
    if path.is_symlink():
        identity += b"\0" + os.fsencode(path.readlink())
    key = digest(os.fsencode(path))
    snapshot[key] = digest(identity + b"\0" + content)
    if path.suffix in (".service", ".timer", ".desktop"):
        labels[key] = path.name


def startup(home, units, labels):
    suffix = "systemd/user" if units else "autostart"
    folders = [ROOT / "etc" / ("systemd/user" if units else "xdg/autostart"), home / ".config" / suffix]
    if units:
        folders.append(ROOT / "etc/systemd/system")
    roots = folders + ([ROOT / "usr/lib/systemd"] if units else [ROOT / "usr/share/applications"])
    snapshot = {}
    for folder in folders:
        for item in entries(folder):
            if not units:
                if item.suffix == ".desktop":
                    track(snapshot, item, roots, labels)
            elif item.suffix in UNITS:
                track(snapshot, item, roots, labels)
            elif item.name.endswith((".wants", ".requires", ".d", ".upholds")):
                for child in entries(item):
                    if child.suffix in (*UNITS, ".conf"):
                        track(snapshot, child, roots, labels)
    return snapshot, f"{len(snapshot)} {'unit files and links' if units else 'login entries'} checked.", False


def query(flag):
    p = subprocess.run(["/usr/bin/pacman", flag], env={"LC_ALL":"C", "PATH":"/usr/bin"},
                       stdin=subprocess.DEVNULL, capture_output=True, timeout=6)
    # No foreign packages is a normal nonzero exit. A diagnostic or empty inventory is not.
    if p.stderr or len(p.stdout) > LIMIT or (p.returncode and not (
            flag == "-Qm" and p.returncode == 1 and not p.stdout)):
        raise ValueError
    return p.stdout.decode().splitlines()


def packages(home, labels):
    if (ROOT / "var/lib/pacman/db.lck").exists():
        raise ValueError
    installed = query("-Qq")
    foreign = dict(line.split() for line in query("-Qm"))
    if not installed or not foreign.keys() <= set(installed) or (ROOT / "var/lib/pacman/db.lck").exists():
        raise ValueError
    snapshot = {}
    # Track all additions/removals. Only packages outside repository indexes track version changes.
    for name in installed:
        key = digest(name.encode())[:24]
        snapshot[key] = digest(foreign[name].encode()) if name in foreign else ""
        labels[key] = name
    return snapshot, f"{len(installed):,} installed · {len(foreign)} outside repository indexes.", False


def changes(home, previous, current, labels):
    old, new = previous.keys(), current.keys()
    edited = {k for k in old & new if previous[k] != current[k]}
    summary = " · ".join(f"{count} {label}" for count,label in (
        (len(new-old), "added"), (len(old-new), "removed"), (len(edited), "changed")) if count)
    # Names are used only in the report, never stored with the hashes. Exclude local IDs,
    # instance names, addresses and arbitrary free text. Removals are counts only.
    safe = sorted({name for k in (new-old) | edited if (name := labels.get(k))
                   and re.fullmatch(r"[a-z][a-z0-9_-]{0,23}(?:[.](?:timer|desktop|service))?",name)
                   and home.name.casefold() not in name and not re.search(r"\d{4}", name)})
    if safe:
        summary += " · " + ", ".join(safe[:2])
    return summary[:95]


def directive(unit, key):
    values = []
    for path in [unit, *sorted(entries(unit.parent / (unit.name + ".d")))]:
        if path != unit and path.suffix != ".conf":
            continue
        for line in read(path).decode().splitlines():
            name, eq, value = line.partition("=")
            if eq and name.strip() == key:
                if value.strip():
                    values.append(value.strip())
                else:
                    values.clear()
    return values


def updates(home):
    state = home / ".local/state/pacific-autoupdate"
    settings = json.loads(read(state / "settings.json"))
    verdict = state / "verdict.json"
    try:
        metadata = verdict.lstat()
    except FileNotFoundError:
        return {}, "Missing decision. The old updater can run automatically.", True
    if metadata.st_uid != os.getuid() or metadata.st_size > 4096 or not stat.S_ISREG(metadata.st_mode):
        return {}, "Invalid decision file. Automatic installs may resume.", True
    decision = json.loads(read(verdict))
    if (settings.get("automatic") is not False or decision.get("decision") != "off"
            or not isinstance(decision.get("at"), (float, int))):
        return {}, "Unattended Arch installs are not reliably disabled.", True
    system = ROOT / "etc/systemd/system"
    gate = ROOT / "usr/local/sbin/pacific-update-gate"
    expected = f"{gate} {verdict} {os.getuid()}"
    if directive(system / "wslg-auto-update.service","ExecStart") != [expected]:
        return {}, "The system updater no longer uses the expected approval gate.", True
    user = home / ".config/systemd/user"
    timer = user / "pacific-autoupdate.timer"
    link = user / "timers.target.wants" / timer.name
    if (settings.get("every") != "evening" or not link.is_symlink() or link.resolve() != timer
            or directive(timer, "OnCalendar") != ["*-*-* 20:00"]
            or directive(user / "pacific-autoupdate.service", "ExecStart") != ["%h/.local/lib/pacific-autoupdate/pacific-autoupdate check"]):
        return {}, "Review the evening update check schedule.", True
    programs = [gate, gate.parent / "wslg-auto-update", home / ".local/lib/pacific-autoupdate/pacific-autoupdate"]
    hashes = {str(i):digest(read(program)) for i, program in enumerate(programs)}
    return hashes, "Arch auto-install off · evening review configured.", False


def scan(home: Path, previous: dict | None = None) -> dict:
    """Use baseline for ordinary scans. Only explicit owner review may adopt observed."""
    labels = {}
    probes = (("sources", "Package sources", sources), ("login", "Login apps", lambda p: startup(p, False, labels)),
              ("services", "System services", lambda p: startup(p, True, labels)), ("updates", "Update policy", updates),
              ("packages", "Packages", lambda p: packages(p, labels)))
    baseline = {}
    observed = {}
    checks = []
    for key,title,probe in probes:
        old = previous.get(key) if isinstance(previous, dict) else None
        try:
            current, detail, warning = probe(home)
        except (OSError, ValueError, KeyError, TypeError, AttributeError, RecursionError, subprocess.SubprocessError):
            status = priority = "unknown"
            detail = "Could not verify this check. Previous reference kept."
            if isinstance(old, dict):
                baseline[key] = observed[key] = old
        else:
            if warning:
                status, priority = "changed", "urgent"
                if isinstance(old, dict):
                    baseline[key] = observed[key] = old
            else:
                baseline[key] = old if isinstance(old, dict) else current
                observed[key] = current
                status, priority = "ok", "routine"
                if current != baseline[key]:
                    status, priority = "changed", "urgent" if key == "updates" else "review"
                    if key == "sources":
                        detail = "Repository, mirror or signing settings changed. Review pacman configuration."
                    elif key == "updates":
                        detail = "An updater program changed. Verify the installed version."
                    else:
                        detail = changes(home, old, current, labels)
        checks.append(dict(title=title, status=status, priority=priority, detail=detail))
    return dict(baseline=baseline, observed=observed, checks=checks)
