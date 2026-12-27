"""Which programs are apps, with the names that people know. The rules are those of PacificKit's Activity Monitor."""
import os
from pathlib import Path
import re

HOSTS = frozenset("python python3 sh bash zsh fish node perl ruby env java electron bwrap flatpak wine gjs systemd-run".split())
PLAIN = frozenset(("main", "run", "index", "__main__", "cli", "app", "start"))


def last(path):
    return path.rstrip("/").rpartition("/")[2]


def is_host(program):
    return program in HOSTS or re.split(r"[0-9.]", program)[0] in HOSTS


def script(words):
    """The script that a host runs. One called like its purpose, such as main.py, has the name of its folder."""
    at = next((i for i, w in enumerate(words) if i and not w.startswith("-") and "=" not in w), None)
    if at is None or not ("/" in words[at] or "." in words[at]):
        if "-m" in words[:-1]:
            name = words[words.index("-m")+1]
            return (name, "") if re.fullmatch(r"[\w.-]{1,64}", name) else None
        return None
    if any(re.fullmatch(r"-[A-Za-z]*[cepE]|--(eval|print|command)", w) for w in words[1:at]):
        return None                             # the program itself, not the name of a file
    parts = [p for p in words[at].split("/") if p]
    name = re.sub(r"\.(py|js|sh|pl|mjs|cjs)$", "", parts[-1]) if parts else ""
    if name in PLAIN and len(parts) > 1:
        name = parts[-2]
    if not re.fullmatch(r"[\w .+@-]{1,64}", name):
        return None
    following = next((w for w in words[at+1:] if not w.startswith("-")), "")
    return (name, following) if name else None


class Apps:
    def __init__(self, folders=None):
        self.programs, self.known = {}, {}
        if folders is None:
            home = os.environ.get("XDG_DATA_HOME") or str(Path.home()/".local/share")
            folders = [home, "/usr/local/share", "/usr/share"]
        for folder in folders:                  # the person's own folder is first, so it wins
            try:
                files = sorted(Path(folder, "applications").glob("*.desktop"))[:2000]
            except OSError:
                continue
            for file in files:
                try:
                    if file.stat().st_size < 262144:
                        self.add(file.stem, file.read_text(errors="replace"))
                except OSError:
                    continue

    def add(self, ident, text):
        values, inside = {}, False
        for line in text.splitlines():
            if line.startswith("["):
                if inside:
                    break
                inside = line == "[Desktop Entry]"
            elif inside and "=" in line:
                key, _, value = line.partition("=")
                values.setdefault(key.strip(), value.strip())
        name, words = values.get("Name"), values.get("Exec", "").split()
        if values.get("Type") != "Application" or not name or values.get("Terminal") == "true" or values.get("NoDisplay") == "true":
            return
        words = [w.replace('"', "") for w in words if not w.startswith("%") and "=" not in w]
        if words and last(words[0]) == "env":
            words = words[1:]
        if not words:
            return
        first = last(words[0])
        if is_host(first):
            found = script(words)
            if found:
                self.programs.setdefault(" ".join(filter(None, found)), name)
            return
        other = words[1] if len(words) > 1 else ""
        if other.startswith("-") and first.lower() not in (ident+" "+name).lower():
            return                              # with an option it may do something else with a program, such as end it
        key = first if not other or other.startswith("-") else first+" "+other
        if key not in self.programs or ident.lower() == first.lower():
            self.programs[key] = name

    def describe(self, comm, words, path):
        """(name to show, app or "")"""
        path = path.removesuffix(" (deleted)")
        program = last(path or (words[0] if words else "") or comm)
        following = next((w for w in words[1:] if not w.startswith("-")), "")
        name = program
        if is_host(program):
            found = script(words)
            if found:
                program, following = found
                name = program
        elif comm and not program.startswith(comm):
            own = last(words[0]) if words else ""
            name = own if own.startswith(comm) else comm
        if not re.search("[A-Za-z]", name):     # a file that is called like its version
            folder = next((p for p in reversed(path.split("/")[:-1]) if p not in ("versions", "bin") and re.search("[A-Za-z]", p)), "")
            name = program = folder or name
        app = self.programs.get(program+" "+following) or self.programs.get(program) or ""
        kind = next((w[7:] for w in words if w.startswith("--type=")), "")
        if app:
            name = app
            if kind:
                name += " Helper"+{"renderer": " (Renderer)", "gpu-process": " (GPU)", "zygote": " (Zygote)"}.get(kind, "")
        return name or comm or "?", app
