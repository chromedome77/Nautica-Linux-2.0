"""Closed application catalogue. Names, desktop files and WM_CLASS confer no authority."""
from dataclasses import dataclass
from enum import StrEnum
from pathlib import Path
from types import MappingProxyType
import os
import stat
import plistlib
import re
from host.core.safety import bounded_file


class Kind(StrEnum):
    NATIVE = "Pacific Native"
    INTERNAL = "System Internal"
    UNKNOWN = "Unclassified"


@dataclass(frozen=True)
class Entry:
    id: str
    name: str
    kind: Kind
    icon: str = ""
    program: str = ""


# The package declares labels and image keys only. This independent list
# defines which Swift views exist. No user preferences confer launch authority.
_BUILTINS=frozenset(("imagecapture","preview","care","screenshot","player","recorder","activity","assistant","github","iconpreview","files","terminal","pictures","textedit","stickies","weather","widgets","math","settings","about","report"))


def bundled_views():
    data=bounded_file(Path(__file__).resolve().parents[2]/"Info.plist",32768)
    metadata=plistlib.loads(data,fmt=plistlib.FMT_XML)
    if metadata["CFBundleIdentifier"]!="org.pacific.desktop" or metadata["CFBundleExecutable"]!="PacificNative":
        raise ValueError("Unknown desktop bundle")
    remaining=set(_BUILTINS)
    for item in metadata["PacificViews"]:
        identifier,name,icon=item["Identifier"],item["DisplayName"],item["Icon"]
        if (set(item)!={"Identifier","DisplayName","Icon"} or identifier not in remaining or
                not name.isprintable() or not 1<=len(name)<=48 or not re.fullmatch("[a-z0-9-]{1,40}",icon)):
            raise ValueError("Invalid built-in metadata")
        remaining.remove(identifier)
        yield Entry(identifier,name,Kind.NATIVE,icon)
    if remaining:
        raise ValueError("Incomplete desktop bundle")


_MANIFESTS = (
    *bundled_views(),
    Entry("labwc", "Wayland compositor", Kind.INTERNAL, program="labwc"),
    Entry("bwrap", "Namespace supervisor", Kind.INTERNAL, program="bwrap"),
    Entry("dbus", "Private bus", Kind.INTERNAL, program="dbus-run-session"),
    Entry("foot", "Terminal host", Kind.INTERNAL, program="foot"),
)
REGISTRY = MappingProxyType({item.id: item for item in _MANIFESTS})
if len(REGISTRY) != len(_MANIFESTS):
    raise RuntimeError("Duplicate manifest ID")


def classify(identifier):
    item = REGISTRY.get(identifier)
    return item.kind if item else Kind.UNKNOWN


def native_views():
    return tuple(item for item in _MANIFESTS if item.kind == Kind.NATIVE)


def executable(item):
    """Allow only the exact package-owned executable in a trusted directory."""
    if not item.program or REGISTRY.get(item.id) is not item:
        raise PermissionError("No approved program")
    binary = Path("/usr/bin") / item.program
    # /usr is mounted read-only. Host root appears as overflowuid inside
    # an unprivileged user namespace. A user-owned path is never authorized.
    owner = Path("/usr").stat().st_uid
    if owner not in (0, 65534) or owner == os.geteuid():
        raise PermissionError("Untrusted system directory")
    for path in (Path("/usr"), binary.parent, binary):
        info = path.lstat()
        if info.st_uid != owner or info.st_mode & 0o022 or stat.S_ISLNK(info.st_mode):
            raise PermissionError(f"Untrusted path {path}")
    if not stat.S_ISREG(info.st_mode) or not os.access(binary, os.X_OK):
        raise PermissionError("Program unavailable")
    return str(binary)


def terminal():
    return [executable(REGISTRY["foot"]), "--config=/dev/null", "/usr/bin/bash", "--noprofile", "--norc", "-i"]
