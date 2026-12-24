"""The optional display-manager entry. Never import a user's shell environment."""
import os
from pathlib import Path
import subprocess
import tempfile
import time

from isolation import HERE
from registry import REGISTRY, executable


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
                   XDG_CONFIG_HOME=seat, XDG_DATA_HOME=seat, XDG_CONFIG_DIRS=seat,
                   XDG_CACHE_HOME=seat, WLR_XWAYLAND="/usr/bin/false",
                   DBUS_SESSION_BUS_ADDRESS="unix:path="+seat+"/no-session-bus")
        def attempt(software, **extra):
            """Whether the desktop came up at all, and the seat server's status."""
            ended = Path(seat)/"ended"
            ended.unlink(missing_ok=True)
            start = "/bin/sh -c '/usr/bin/pacific-native window"+(" --software" if software else "")+f"; echo $? > {ended}'"
            began = time.monotonic()
            status = subprocess.call([executable(REGISTRY["labwc"]), "-C", str(HERE/"labwc"), "-S", start],
                                     env=env | extra, cwd=seat, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            if time.monotonic()-began > 20:
                return True, status
            result = ended.read_text().strip() if ended.is_file() else ""
            return result=="0", status or 1

        # A card without a Vulkan driver ends the desktop at once. Then the
        # processor draws, instead of sending the person back to the login screen.
        came_up, status = attempt(software)
        if not came_up and not software:
            came_up, status = attempt(True)
        if not came_up:
            status = attempt(True, WLR_RENDERER="pixman")[1]
        return status
