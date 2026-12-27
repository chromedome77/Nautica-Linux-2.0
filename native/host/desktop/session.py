"""The optional display-manager entry. Never import a user's shell environment."""
import os
from pathlib import Path
import stat
import subprocess
import tempfile
import time
from host.core import safety

from host.desktop.front_service import binding, panes
from host.core.isolation import FRAME_DATA, HERE
from host.core.registry import REGISTRY, executable


def seat_settings(seat):
    """The window server's settings for a login session: those of every window, one key that locks the screen even
    if the desktop hangs, and one for Spotlight. The shared file starts no programs, because the sandbox uses it too."""
    folder = Path(seat)/"labwc"
    folder.mkdir(mode=0o700)
    for file in (HERE/"labwc").iterdir():
        (folder/file.name).write_bytes(file.read_bytes())
    text, end = (folder/"rc.xml").read_text(), "  </keyboard>\n"
    if text.count(end) != 1:
        raise ValueError("The window server's settings have changed")
    # A zoomed app leaves the menu bar free. front_service.py keeps the Dock's place.
    # Native itself is full screen, which this doesn't touch.
    core = "  </core>\n"
    if text.count(core) != 1:
        raise ValueError("The window server's settings have changed")
    text = text.replace(core, core+'  <margin top="30"/>\n')
    key = f'    <keybind key="C-W-q"><action name="Execute" command="/usr/bin/python3 -I {HERE}/host/desktop/lock_service.py lock"/></keybind>\n'
    (folder/"rc.xml").write_text(text.replace(end, key+binding(seat)+end))
    return folder


PATCHED = HERE/"windowserver/labwc"


def crashed(home):
    """Where a crash of the patched window server is remembered, with the build that did it."""
    return Path(home)/".local/state/pacific-native/windowserver-crashed"


def build_of(program):
    info = program.stat()
    return f"{info.st_size} {info.st_mtime_ns}"


def usable_server(home):
    try:
        info = PATCHED.lstat()
        if not stat.S_ISREG(info.st_mode) or info.st_uid != HERE.stat().st_uid or info.st_mode & 0o022:
            return False
        note = crashed(home)
        if note.is_file() and note.read_text().strip() == build_of(PATCHED):
            return False
        subprocess.run([PATCHED, "--version"], check=True, timeout=5, stdin=subprocess.DEVNULL,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)     # after an update of its libraries it may not start
        return True
    except (OSError, ValueError, subprocess.SubprocessError):
        return False


def window_server(home, seat):
    """The copy that gives every window its place among those of other apps, and the pipe that it needs for that. None: the
    ordinary one, as before. A copy that has crashed is not tried again until there is a new build of it."""
    if not usable_server(home):
        return None
    try:
        os.mkfifo(panes(seat), mode=0o600)
        return str(PATCHED)
    except (OSError, ValueError, subprocess.SubprocessError):
        return None


def remember_crash(home):
    try:
        note = crashed(home)
        note.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        note.write_text(build_of(PATCHED)+"\n")
    except OSError:
        pass


def login(software):
    if os.getenv("WAYLAND_DISPLAY") or os.getenv("DISPLAY"):
        raise PermissionError("Start this session at login, or use window mode")
    if HERE != Path("/usr/lib/pacific-native") or HERE.stat().st_uid != 0:
        raise PermissionError("Login requires the system package")
    with tempfile.TemporaryDirectory(prefix="pacific-seat-", dir=os.environ["XDG_RUNTIME_DIR"]) as seat:
        # The seat server starts one full-screen client. Its private runtime and
        # activation addresses are never published to systemd or the session bus.
        env = {k: os.environ[k] for k in ("USER", "LOGNAME", "HOME", "XDG_SEAT",
               "XDG_VTNR", "XDG_SESSION_ID", "XDG_SESSION_CLASS") if k in os.environ}
        env.update(PATH="/usr/bin", LANG="C.UTF-8", XDG_SESSION_TYPE="wayland",
                   XDG_RUNTIME_DIR=seat, XDG_CURRENT_DESKTOP="PacificNative", PACIFIC_NATIVE_SEAT="1",
                   __GL_4718a5="0",  # as in isolation.py: the driver would keep memory for each picture
                   XDG_CONFIG_HOME=seat, XDG_DATA_HOME=seat, XDG_CONFIG_DIRS=seat, XDG_DATA_DIRS=FRAME_DATA,
                   XDG_CACHE_HOME=seat, WLR_XWAYLAND="/usr/bin/false",
                   DBUS_SESSION_BUS_ADDRESS="unix:path="+seat+"/no-session-bus")
        settings = seat_settings(seat)
        ordinary = executable(REGISTRY["labwc"])

        def attempt(software, server=ordinary, **extra):
            """Whether the desktop came up at all, and the seat server's status."""
            ended = Path(seat)/"ended"
            ended.unlink(missing_ok=True)
            start = "/bin/sh -c '/usr/bin/pacific-native window"+(" --software" if software else "")+f"; echo $? > {ended}'"
            began = time.monotonic()
            status = subprocess.call([server, "-C", str(settings), "-S", start],
                                     env=env | extra, cwd=seat, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            if time.monotonic()-began > 20:
                return True, status
            result = ended.read_text().strip() if ended.is_file() else ""
            return result=="0", status or 1

        # A card without a Vulkan driver ends the desktop at once. Then the
        # processor draws, instead of sending the person back to the login screen.
        came_up, patched = False, window_server(env["HOME"], seat)
        if patched:
            came_up, status = attempt(software, patched, PACIFIC_PANES=str(panes(seat)))
            if status < 0 or not came_up:
                remember_crash(env["HOME"])
                safety.audit("windowserver_failed")
            if not came_up:
                panes(seat).unlink(missing_ok=True)
        if not came_up:
            came_up, status = attempt(software)
        if not came_up and not software:
            came_up, status = attempt(True)
        if not came_up:
            status = attempt(True, WLR_RENDERER="pixman")[1]
        return status
