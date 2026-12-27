#!/usr/bin/python3 -I
"""Lock the screen of a Pacific-Native login session. Usage: lock_service.py lock

The screen locks after some minutes without use, before every sleep, and when somebody asks for it. All of that happens
beside the desktop, so a crash of the desktop doesn't switch it off. “lock” ends with 0 only when the window server
holds the lock: sleep waits for that. A second process, “keep”, stays behind the lock screen. If gtklock crashes, the
window server shows nothing but black, and that process brings the password field back.

In a window on another desktop, that desktop locks the screen, and nothing here does anything."""
import fcntl
import os
from pathlib import Path
import subprocess
import sys
import threading
import time

HERE = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(HERE))
from host.core.safety import audit

WAIT = 4.0          # logind lets the computer sleep after 5 seconds, whatever still runs
PLAIN = 1.5         # a lock screen that is not up by then is tried again without Pacific's look
MINUTES = (5, 10, 15, 30, 60)
USUAL = 10
LOCKER, WATCHER = "/usr/bin/gtklock", "/usr/bin/swayidle"
STYLE = """* { font-family: "Inter"; color: white; text-shadow: 0 1px 4px rgba(0,0,0,.45); }
window { background: #20242c%s; background-size: cover; background-position: center; }
#clock-label { font-size: 92px; font-weight: 700; margin-bottom: 4px; }
#date-label { font-size: 22px; font-weight: 600; }
#input-label { font-size: 0; }
#input-field { min-width: 210px; min-height: 34px; border-radius: 18px; border: 1px solid rgba(255,255,255,.35);
 background: rgba(255,255,255,.22); padding: 0 14px; box-shadow: none; caret-color: white; }
#unlock-button { min-height: 32px; border-radius: 17px; border: 0; background: rgba(255,255,255,.26); box-shadow: none; padding: 0 18px; }
#error-label, #warning-label { color: #ffd2cf; }
"""


def seat():
    """Only a login session has a screen of its own to lock."""
    return os.environ.get("PACIFIC_NATIVE_SEAT") == "1"


def folder():
    path = Path(os.environ["XDG_RUNTIME_DIR"])/"lock"
    path.mkdir(mode=0o700, exist_ok=True)
    return path


def server():
    """What tells this window server from a later one of the same name. None once it is gone."""
    try:
        found = os.stat(Path(os.environ["XDG_RUNTIME_DIR"])/os.environ["WAYLAND_DISPLAY"])
        return found.st_dev, found.st_ino
    except (KeyError, OSError):
        return None


def claim():
    """The file that says a lock screen is up, or None while another one has it. gtklock gets it too, so it stays
    claimed for as long as either of them lives."""
    claimed = os.open(folder()/"claim", os.O_RDWR|os.O_CREAT|os.O_CLOEXEC|os.O_NOFOLLOW, 0o600)
    try:
        fcntl.flock(claimed, fcntl.LOCK_EX|fcntl.LOCK_NB)
        return claimed
    except OSError:
        os.close(claimed)
        return None


def locked():
    """Whether the window server holds the lock right now."""
    if not (folder()/"held").exists():
        return False
    claimed = claim()
    if claimed is None:
        return True
    os.close(claimed)
    return False


def look():
    """gtklock's options for Pacific's look. Without them it still locks."""
    picture = next((p for p in (HERE/"LumenOS-Wallpaper-Dark.png", HERE.parent/"assets/LumenOS-Wallpaper-Dark.png") if p.is_file()), None)
    try:
        style = folder()/"style.css"
        style.write_text(STYLE % (f' url("{picture.as_uri()}")' if picture else ""))
        return ["-s", str(style)]
    except OSError:
        return []


def keep():
    """Stays behind the lock screen until the password was right."""
    claimed = claim()
    if claimed is None:
        return 0        # another one has it
    held, ready, here, failed, options = folder()/"held", folder()/"ready", server(), 0, look()
    held.unlink(missing_ok=True)
    while here and server() == here:
        ready.unlink(missing_ok=True)
        began = time.monotonic()
        try:
            screen = subprocess.Popen([LOCKER, *options, "-L", f"/usr/bin/touch '{ready}'"], stdin=subprocess.DEVNULL,
                                      stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, pass_fds=(claimed,))
        except OSError:
            return 1
        while screen.poll() is None and not ready.exists():
            if options and time.monotonic()-began > PLAIN:
                screen.kill()
            time.sleep(.004)
        up = ready.exists()
        if up:
            held.touch()
        code = screen.wait()
        if code == 0 and up:
            held.unlink(missing_ok=True)
            return 0
        # It crashed or never came up. The screen of a crashed one stays black until the next one is there.
        failed = 0 if up and time.monotonic()-began > 10 else failed+1
        options = []
        if failed >= 3 and not held.exists():
            return 1    # there is no lock, and waiting longer would only pretend that there is
        time.sleep(min(2, .05*2**failed))
    held.unlink(missing_ok=True)
    return 1


def lock(wait=WAIT):
    """Lock the screen and wait until it is. Returns whether it is locked."""
    if not seat() or server() is None:
        return False
    if locked():
        return True
    keeper = subprocess.Popen(["/usr/bin/python3", "-I", str(HERE/"host/desktop/lock_service.py"), "keep"], stdin=subprocess.DEVNULL,
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    until = time.monotonic()+wait
    while time.monotonic() < until:
        if locked():
            return True
        if keeper.poll():
            return False
        time.sleep(.005)
    return locked()


def watcher(minutes):
    ask = f"/usr/bin/python3 -I '{HERE/'host/desktop/lock_service.py'}' lock"
    return [WATCHER, "-w", "-C", "/dev/null", "timeout", str(60*minutes), ask, "before-sleep", ask, "lock", ask]


class Controller:
    """What the desktop may ask for: lock now, and after how many minutes. It can't switch the lock off."""
    def __init__(self, start=subprocess.Popen):
        self.start, self.minutes, self.process, self.guard = start, USUAL, None, threading.Lock()

    def open(self, place):
        able = seat() and all(os.access(p, os.X_OK) for p in (LOCKER, WATCHER))
        (place/"status").write_text(f"lock\t{'ready' if able else 'missing' if seat() else 'host'}\t{USUAL}\n")
        if seat() and not able:
            audit("service_failed")
        if able:
            self.watch()
            threading.Thread(target=self.stay, daemon=True).start()

    def watch(self):
        self.process = self.start(watcher(self.minutes), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def stay(self):
        """The watcher ends with the window server. If it ends before that, it starts again."""
        here = server()
        while True:
            process = self.process
            process.wait()
            with self.guard:
                if process is not self.process:
                    continue                # another number of minutes was chosen
                if server() != here:
                    return
                audit("service_failed")
                time.sleep(1)
                try:
                    self.watch()
                except OSError:
                    return

    def close(self):
        """Also called after a request that makes no sense. That must not end the watch."""

    def handle(self, packet, stopped):
        if stopped() or not self.process:
            return None
        for request in packet.split(b";")[:8]:
            if request == b"now":
                if not lock():
                    audit("service_failed")
            elif request.startswith(b"after ") and request[6:] in [str(m).encode() for m in MINUTES]:
                with self.guard:
                    if int(request[6:]) != self.minutes:
                        self.minutes, old = int(request[6:]), self.process
                        self.watch()
                        old.terminate()
        return None


if __name__ == "__main__":
    sys.exit(keep() if sys.argv[1:] == ["keep"] and seat() else 0 if sys.argv[1:] == ["lock"] and lock() else 1)
