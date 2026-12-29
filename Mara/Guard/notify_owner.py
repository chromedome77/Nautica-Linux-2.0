"""Fixed notices to emailme's own account. The caller decides when a notice is due."""
import os
from pathlib import Path
import subprocess
import tempfile

_ALERTS = {
    "signin": (
        "A remote sign-in succeeded",
        "Security watch recorded an accepted remote sign-in. Was that you? "
        "Open Nautica AI and check Critical. If you don't recognize the session, "
        "disconnect the network and review access locally.",
    ),
    "policy": (
        "An urgent security check needs your attention",
        "Two checks found the same urgent issue with a package source or update policy. "
        "Open Mara and check Watch. Verify the change before approving it or installing updates.",
    ),
}


def send(kind: str, dry_run=False) -> bool:
    if type(kind) is not str or kind not in _ALERTS or type(dry_run) is not bool:
        return False
    subject, body = _ALERTS[kind]
    return _deliver(subject,body,dry_run,"Mara-alert.txt")


def _deliver(subject,body,dry_run,filename):
    if not dry_run:
        try:
            from . import sender,correspondence
        except ImportError:
            import sender,correspondence
        try:
            if sender.configured():
                correspondence.send(sender.accounts(),subject,body,correspondence.fresh())
                return True
        except Exception:return False
    argv = ["/usr/local/bin/emailme"]
    if dry_run:
        argv.append("--dry-run")
    try:
        with tempfile.TemporaryDirectory(prefix="mara-", dir="/tmp") as directory:
            path = Path(directory) / filename
            with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600),
                           "w", encoding="utf-8") as output:
                output.write(body)
            # A fixed working directory keeps the zip member and message listing path-free.
            env = {k: os.environ[k] for k in ("HOME", "DBUS_SESSION_BUS_ADDRESS", "XDG_RUNTIME_DIR")
                   if k in os.environ}
            result = subprocess.run([*argv, "-s", subject, "-m", body, "--", path.name],
                                    cwd=directory, env=env, timeout=20, stdin=subprocess.DEVNULL,
                                    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            return result.returncode == 0
    except (OSError, subprocess.SubprocessError):
        return False
