"""A second Gmail account in the desktop keyring. The local marker holds no data."""
import getpass
import imaplib
import json
import os
from pathlib import Path
import re
import smtplib
import ssl
import stat
import subprocess
import sys
import warnings

if __package__:
    from . import receivemail
else:
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import receivemail

KEY = ("application", "local.app.Mara", "service", "gmail-sender")


class SenderError(Exception):
    pass


def _marker(create=False):
    flags = os.O_DIRECTORY | os.O_NOFOLLOW | os.O_RDONLY
    fd = os.open(Path.home(), flags)
    try:
        for part in (".local", "state", "mara-watch"):
            if create:
                try:
                    os.mkdir(part, 0o700, dir_fd=fd)
                except FileExistsError:
                    pass
            try:
                child = os.open(part, flags, dir_fd=fd)
            except FileNotFoundError:
                if create:
                    raise
                return False
            os.close(fd)
            fd = child
            info = os.fstat(fd)
            if info.st_uid != os.getuid() or info.st_mode & (0o077 if part == "mara-watch" else 0o022):
                raise PermissionError
        if create:
            try:
                os.close(os.open("secondary", os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600, dir_fd=fd))
            except FileExistsError:
                pass
        try:
            marker = os.stat("secondary", dir_fd=fd, follow_symlinks=False)
        except FileNotFoundError:
            if create:
                raise
            return False
        if (not stat.S_ISREG(marker.st_mode) or marker.st_uid != os.getuid()
                or marker.st_mode & 0o077 or marker.st_size or marker.st_nlink != 1):
            raise PermissionError
        return True
    finally:
        os.close(fd)


def configured() -> bool:
    try:
        return _marker()
    except OSError:
        return False


def _keyring(pair=None):
    args = ["lookup"] if pair is None else ["store", "--label=Mara Gmail sender"]
    env = {k: os.environ[k] for k in ("HOME", "XDG_RUNTIME_DIR", "DBUS_SESSION_BUS_ADDRESS",
                                     "DISPLAY", "WAYLAND_DISPLAY", "XAUTHORITY") if k in os.environ}
    env.setdefault("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")
    result = subprocess.run(["/usr/bin/secret-tool", *args, *KEY], timeout=30, capture_output=True,
                            stdin=subprocess.DEVNULL if pair is None else None, env=env,
                            input=None if pair is None else json.dumps(pair).encode())
    if result.returncode:
        raise SenderError
    if pair is None:
        if len(result.stdout) > 1024:
            raise SenderError
        data = json.loads(result.stdout)
        if not isinstance(data, list) or len(data) != 2:
            raise SenderError
        return data


def _secondary(owner, address, password):
    local, _, domain = owner.lower().strip().partition("@")
    address = address.strip().lower()
    password = password.replace(" ", "")
    if (not re.fullmatch(r"[a-z0-9]+(?:\.[a-z0-9]+)*@gmail\.com", address) or len(address) > 74
            or not re.fullmatch(r"[a-zA-Z0-9]{16}", password)
            or (domain in ("gmail.com", "googlemail.com") and
                address.partition("@")[0].replace(".", "") == local.partition("+")[0].replace(".", ""))):
        raise SenderError
    return address, password


def accounts() -> tuple[str, str, str]:
    try:
        owner, password = receivemail._credentials()
        if not _marker():
            return owner, owner, password
        return owner, *_secondary(owner, *_keyring())
    except (Exception, SystemExit):
        raise SenderError("The mail account is unavailable.") from None


def _verify(address, password):
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    ctx.minimum_version = ssl.TLSVersion.TLSv1_2
    ctx.load_verify_locations("/etc/ssl/cert.pem")
    with imaplib.IMAP4_SSL("imap.gmail.com", 993, ssl_context=ctx, timeout=12) as imap:
        if imap.login(address, password)[0] != "OK":
            raise SenderError
    with smtplib.SMTP_SSL("smtp.gmail.com", 465, context=ctx, timeout=12, local_hostname="[127.0.0.1]") as smtp:
        if smtp.login(address, password)[0] != 235:
            raise SenderError


def setup() -> int:
    try:
        if not sys.stdin.isatty() or not sys.stderr.isatty():
            raise SenderError
        _marker()
        owner = receivemail._credentials()[0]
        with warnings.catch_warnings():
            warnings.simplefilter("error", getpass.GetPassWarning)
            address = getpass.getpass("Second Gmail address (hidden)  ")
            password = getpass.getpass("Gmail app password (hidden)  ")
        pair = _secondary(owner, address, password)
        _verify(*pair)
        _keyring(pair)
        _marker(create=True)
    except (Exception, KeyboardInterrupt, SystemExit):
        print("Setup did not finish. Check the terminal, second Gmail account, app password and keyring.", file=sys.stderr)
        return 1
    print("Second Gmail account verified for sending and receiving.")
    return 0


if __name__ == "__main__":
    sys.exit(setup())
