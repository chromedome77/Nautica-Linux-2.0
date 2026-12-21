"""The optional display-manager entry. Never import a user's shell environment."""
import os
from pathlib import Path
import subprocess
import tempfile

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
        start = "/usr/bin/pacific-native window" + (" --software" if software else "")
        return subprocess.call([executable(REGISTRY["labwc"]), "-C", str(HERE/"labwc"),
                                "-S", start], env=env, cwd=seat,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
