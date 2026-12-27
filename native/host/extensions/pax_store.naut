"""The extensions that are installed: private copies of their files, what the user agreed to, and the version before.

The copies are in ~/.local/share/pacific-native-extensions, one folder for each fingerprint. What the user decided is in
~/.config/pacific-native/Extensions.plist. No extension can reach either of them."""
import fcntl
import os
from pathlib import Path
import plistlib
import re
import shutil
import stat
import tempfile

from host.extensions import pax_format as pax
from host.core.safety import bounded_file

LIMIT = 512*1024
# Places that start programs or hold keys. The user can't hand them over by mistake.
NEVER = frozenset(("applications", "bin", "snap", "games"))
NOT_WRITTEN = frozenset(("desktop",))
# What Finder shows of Pacific-Native's own folder. Beside it are the settings of the desktop and texts that aren't saved yet.
OWN = frozenset(("Desktop", "Documents", "Downloads", "Music", "Pictures", "Videos", "Screenshots"))


class Store:
    def __init__(self, home, pacific):
        self.home, self.pacific = Path(home), pacific
        self.config = self.home/".config/pacific-native"
        self.file = self.config/"Extensions.plist"
        self.copies = self.home/".local/share/pacific-native-extensions"
        self.items, self.lock, self.loaded = {}, None, {}

    # -------------------------------------------------------------- what the user decided

    def folder(self, path):
        path.mkdir(mode=0o700, parents=True, exist_ok=True)
        info = path.lstat()
        if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
            raise PermissionError(f"{path} must be a private folder of this account")
        return path

    def open(self):
        """One session at a time. Two would start every extension twice and overwrite each other's settings."""
        self.folder(self.config)
        self.folder(self.copies)
        fd = os.open(self.copies, os.O_DIRECTORY|os.O_NOFOLLOW|os.O_CLOEXEC)
        try:
            fcntl.flock(fd, fcntl.LOCK_EX|fcntl.LOCK_NB)
        except OSError:
            os.close(fd)
            raise
        self.lock = fd
        self.items = self.read()
        self.tidy()

    def close(self):
        if self.lock is not None:
            os.close(self.lock)
            self.lock = None

    def read(self):
        try:
            info = self.file.lstat()
            if info.st_uid != os.getuid() or info.st_mode & 0o077 or info.st_nlink != 1:
                raise PermissionError("Extensions.plist must be private")
            found = plistlib.loads(bounded_file(self.file, LIMIT), fmt=plistlib.FMT_BINARY)
        except FileNotFoundError:
            return {}
        if not isinstance(found, dict) or found.get("Version") != 1 or not isinstance(found.get("Extensions"), dict):
            raise ValueError("Extensions.plist can't be read")
        for identifier, item in found["Extensions"].items():
            if not re.fullmatch(pax.IDENTIFIER, identifier) or not self.valid(item):
                raise ValueError("Extensions.plist can't be read")
        return found["Extensions"]

    @staticmethod
    def valid(item):
        text = lambda values: isinstance(values, list) and all(isinstance(v, str) for v in values)
        return (isinstance(item, dict) and set(item) == {"Current", "Previous", "On", "Trial", "Note", "Settings", "Folders", "Versions"}
                and isinstance(item["On"], bool) and isinstance(item["Trial"], bool) and isinstance(item["Note"], str)
                and isinstance(item["Settings"], dict) and text(item["Folders"]) and isinstance(item["Versions"], dict)
                and all(re.fullmatch("[0-9a-f]{64}", digest) and isinstance(v, dict) and set(v) == {"Name", "Version", "Allowed"}
                        and isinstance(v["Name"], str) and isinstance(v["Version"], str) and text(v["Allowed"])
                        for digest, v in item["Versions"].items())
                and item["Current"] in item["Versions"] and (not item["Previous"] or item["Previous"] in item["Versions"]))

    def save(self):
        data = plistlib.dumps({"Version": 1, "Extensions": self.items}, fmt=plistlib.FMT_BINARY)
        with tempfile.NamedTemporaryFile(dir=self.folder(self.config), delete=False) as file:
            file.write(data)
            file.flush()
            os.fsync(file.fileno())
        os.replace(file.name, self.file)

    # -------------------------------------------------------------- copies

    def install(self, extension):
        """Keep these files and what the user has just agreed to. The version in use until now becomes the previous one."""
        target = self.copies/extension.digest
        if not self.intact(extension.digest):
            shutil.rmtree(target, ignore_errors=True)
            with tempfile.TemporaryDirectory(dir=self.copies, prefix=".new-") as folder:
                made = Path(folder)/"copy"
                for name, data in extension.files.items():
                    path = made/name
                    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
                    path.write_bytes(data)
                    path.chmod(0o600)
                os.rename(made, target)
        old = self.items.get(extension.identifier)
        item = {"Current": extension.digest, "Previous": "", "On": True, "Trial": False, "Note": "",
                "Settings": dict(old["Settings"]) if old else {}, "Folders": list(old["Folders"]) if old else [], "Versions": {}}
        if not extension.permission("Folders"):
            item["Folders"] = []
        elif extension.permission("Folders").write and old and "Folders:ReadWrite" not in old["Versions"][old["Current"]]["Allowed"]:
            item["Folders"] = []        # they were chosen to be read, not to be changed
        if old and old["Current"] != extension.digest:
            item.update(Previous=old["Current"], Trial=True)
            item["Versions"][old["Current"]] = old["Versions"][old["Current"]]
        elif old:
            item["Previous"] = old["Previous"]
            item["Versions"] = {k: v for k, v in old["Versions"].items() if k == old["Previous"]}
        item["Versions"][extension.digest] = {"Name": extension.name, "Version": extension.version, "Allowed": sorted(extension.grants)}
        self.items[extension.identifier] = item
        self.save()
        self.tidy()

    def swap(self, identifier, note="", bad=False):
        """Back to the version before. A version that failed right after the update is not kept."""
        item = self.items[identifier]
        if not item["Previous"]:
            raise ValueError("There is no former version.")
        now, before = item["Current"], item["Previous"]
        writes = ["Folders:ReadWrite" in item["Versions"][digest]["Allowed"] for digest in (now, before)]
        if writes == [False, True]:
            item["Folders"] = []        # they were chosen to be read, not to be changed
        item.update(Current=before, Previous="" if bad else now, Trial=False, Note=note)
        if bad:
            del item["Versions"][now]
        self.save()
        self.tidy()

    def remove(self, identifier):
        del self.items[identifier]
        self.save()
        self.tidy()

    def tidy(self):
        used = {digest for item in self.items.values() for digest in item["Versions"]}
        self.loaded = {digest: value for digest, value in self.loaded.items() if digest in used}
        for path in self.copies.iterdir():
            if path.name not in used:
                shutil.rmtree(path, ignore_errors=True)

    def intact(self, digest):
        try:
            return pax.fingerprint(pax.folder_files(self.copies/digest)) == digest
        except (OSError, pax.Problems):
            return False

    def extension(self, identifier):
        """The version in use, if its files are still those that the user agreed to."""
        item = self.items[identifier]
        digest = item["Current"]
        if not self.intact(digest):
            self.loaded.pop(digest, None)
            raise ValueError("Its files were changed or are missing. Install it again.")
        made = self.loaded.get(digest) or pax.understand(pax.collect(self.copies/digest), self.pacific)
        if made.identifier != identifier or not made.grants <= set(item["Versions"][digest]["Allowed"]):
            raise ValueError("It asks for more than you allowed. Install it again.")
        self.loaded[digest] = made
        return made

    def known(self, identifier):
        """For the settings page: like extension(), without reading the files again."""
        return self.loaded.get(self.items[identifier]["Current"])

    # -------------------------------------------------------------- folders that the user can hand over

    def places(self, write=False):
        """Only visible folders right in the home folder, and those that Finder shows in Pacific-Native."""
        found = {}
        for prefix, root, label in (("home", self.home, "{}"), ("native", self.home/".local/share/pacific-native", "{} in Pacific-Native")):
            try:
                names = sorted(entry.name for entry in os.scandir(root) if entry.is_dir(follow_symlinks=False)
                               and entry.stat(follow_symlinks=False).st_uid == os.getuid())
            except OSError:
                continue
            for name in names:
                if (name.startswith(".") or pax.clean(name, 60) != name or name.lower() in NEVER or prefix == "native" and name not in OWN
                        or write and name.lower() in NOT_WRITTEN):
                    continue
                found[f"{prefix}:{name}"] = root/name, label.format(name)
        return dict(list(found.items())[:60])

    def handed(self, identifier, extension):
        """(name inside, open folder) for each chosen folder that is still a real one. The caller closes them."""
        permission = extension.permission("Folders")
        if not permission:
            return []
        places, opened = self.places(permission.write), []
        for key in self.items[identifier]["Folders"]:
            if key not in places:
                continue
            path = places[key][0]
            try:
                fd = os.open(path, os.O_PATH|os.O_DIRECTORY|os.O_NOFOLLOW|os.O_CLOEXEC)
            except OSError:
                continue
            if os.path.realpath(f"/proc/self/fd/{fd}") != os.path.realpath(path.parent)+"/"+path.name:
                os.close(fd)
                continue
            opened.append((places[key][1], fd))
        return opened
