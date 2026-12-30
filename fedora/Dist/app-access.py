"""Update the pinned Nautica Fedora installation without replacing preferences or user modifications."""
from pathlib import Path
import hashlib
import os
import pwd
import runpy
import stat
import subprocess
import sys
import tarfile
import tempfile

HERE = Path(__file__).resolve().parent
SYSTEM = Path("/opt/nautica-linux-2.0")
LIB = Path("usr/lib/pacific-native")
SETTING = Path(".config/nautica-linux-2.0/account-apps")
VALUE = b"account-v1\n"
OFF = b"private-v1\n"
DEFAULT = LIB/"host/apps/account-defaults"
ARCHIVE = HERE/"Nautica-0.5.0-171.2.fc45.tar.zst"
# Pinned Fedora jetbrains-mono-fonts 2.304-11. Only these three data files
# are exempt from the Python source check.
MONO = {
    "share/JetBrainsMono-Regular.otf": "621dcc09521ebed968763593bef20721aa3a886244b23f3db52f626b96c49427",
    "share/JetBrainsMono-Bold.otf": "aeb06620f935cd8c75769154228943ca1051962727eb07213a8bb7f31dbb9c36",
    "share/JetBrainsMono-OFL.txt": "30f0c136e3c88e422d0791acd97238870f9054a9729bc34cf2ff0d4ed8cac4ad",
}
THEME_CATALOG = "icons/PreferenceDefaults.plist"
CATALOG_SHA256 = "06985cb334be870dda6b6ef4953f865848948717379dbc8102f15486e80c79b0"
PREVIOUS = {
    "host/apps/terminal_service.napp": {
        "4b37a8ab6cafb323971bf3cdbb94c4e8bacaf5730ec2a322cfcad7d39c2855df",
        "351d7c517e7a8022f94e1ef82a01cd284ab373de515c67e4bb46d9b149260103",
    },
    "host/ai/assistant_service.nai": {"423739e894596dd27c2292e9058fb3455cb4334c930ee363c88b41e3bfa82c32"},
    "PacificNative": {
        "62adffd6c3c014834031baa524c5847ee1b6873c6ee2f08622c94f15cc2d1082",
        "92aa0eabcfeadbcf9a30156767b23ef6a6fcdf4f21cf5191256be422059b7efc",
        "c8568e7ca70d7926758f8295a725e3d48ed647be48938ffd33e8ac0217f1514a",
        "cde86a77a5bb517d6bf928d36a385ac9a87ef5352a2a01d6b358f9cfc9476aa5",
    },
}
# The same sources are used for the login and windowed editions. boot.py
# relocates the interpreter line in shared_apps.napp when packing a login.
ORIGINAL = {
    **dict.fromkeys(MONO),
    THEME_CATALOG: "87b2ceb8c3da2cdea791c61bf3e042a0e58b8acc54fd99dbfa47da01f43cad02",
    "PacificNative": "7aea122062ad7b478524117791e1520f58a6718608b5c47b13a4ff29e85c19ed",
    "host/desktop/toplevel_list.ndesk": "44c90250dfca5eeb84ec9604a39fb27cc7b1d7c1c86333ef1eef5de81e4425f9",
    "host/desktop/toplevel_manager.ndesk": "a0caeae3741c5dc5f894b53d20067827266b157fe094a3ec19b71b3ba0d6c99f",
    "pywayland/dispatcher.py": "a8ca4c8d86bd2e49b145203a840a834bffaa3aadc63e0240d05b2e2c1ab69b2b",
    "pywayland/protocol_core/message.py": "140f061878d00d81e8e1bbe7ab5276ccc999d5b1d06740e7d5fe670eea9b92a2",
    "host/apps/fedora_access.napp": None,
    "host/core/safety.ncore": "817d92b2ff391e0ec45c82f416916a6ba1273113af3113ebe0f45301524bab00",
    "host/apps/toolchain.napp": "919d2348b98b03decb3f6eca515f5adab51f8c66ee8d3fe754721876347f27c8",
    "host/apps/terminal_service.napp": "683161605d68a022c5a064592b1e5c8fdf8b38bfb83a82931919c1aa3af6ed31",
    "host/ai/assistant_service.nai": "150bb5d4f744ef264e500c456e29c324199455c6ba2fcb2db0c814c601a72d58",
    "host/apps/shared_apps.napp": "a35184fbdf9319a4350df593ebbbf6652db5286bacad129bf29e937506b45519",
    "host/apps/app_service.napp": "1e3fc5ca1eaa7a6c392546b44c6b633f56895faba2e347e7c5d3f69e8daac1db",
}


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def limit(name):
    if name in MONO:
        return 256 * 1024
    return 32 * 1024 * 1024 if name == "PacificNative" else 131072


def sources():
    # No general extraction, path traversal or symlink processing.
    needed = {str(LIB/name): name for name in ORIGINAL}
    result = {}
    with tarfile.open(ARCHIVE, "r|zst") as archive:
        for member in archive:
            if member.name in needed:
                name = needed[member.name]
                require(member.isfile() and 0 < member.size < limit(name) and name not in result,
                        "Invalid update member " + name)
                content = archive.extractfile(member).read()
                if name in MONO:
                    require(hashlib.sha256(content).hexdigest() == MONO[name],
                            "Changed JetBrains Mono component " + name)
                elif name == THEME_CATALOG:
                    require(hashlib.sha256(content).hexdigest() == CATALOG_SHA256,
                            "Changed appearance preference catalog.")
                elif name == "PacificNative":
                    require(b"org.pacific.desktop-themes" in content,
                            "Missing desktop theme library.")
                    require(content.startswith(b"\x7fELF") and b"Account by default" in content,
                            "Missing Settings update.")
                    require(b"Use a tinted preview when moving windows" in content,
                            "Missing window movement update.")
                    require(all(("/opt/pacific-native/" + font).encode() in content
                                for font in MONO if font.endswith(".otf")), "Missing fixed-width font support.")
                else:
                    compile(content, name, "exec")
                result[name] = content
    require(result.keys() == ORIGINAL.keys(), "Incomplete app access update.")
    return result


def changes(root, files, *, system=False, staging=False):
    updates = {}
    owner = Path("/usr").stat().st_uid if system and not staging else os.getuid()
    for name, original in ORIGINAL.items():
        path = root/LIB/name
        require(path.resolve() == path and path.parent.is_dir(), f"Unexpected path {path}")
        for parent in path.parents[:len(path.relative_to(root).parts)]:
            st = parent.lstat()
            require(st.st_uid == owner and not st.st_mode & 0o022, f"Check ownership of {parent}")
        src = files[name]
        before = None
        mode = 0o644 if system else 0o600
        if os.path.lexists(path):
            st = path.lstat()
            require(stat.S_ISREG(st.st_mode) and st.st_uid == owner and not st.st_mode & 0o7022
                    and st.st_size < limit(name), f"Unexpected file {path}")
            mode = stat.S_IMODE(st.st_mode)
            before = path.read_bytes()
        if name == "PacificNative":
            require(before and mode & 0o100, f"Missing executable {path}")
        if system and name == "host/apps/shared_apps.napp":
            src = src.replace(b"#!/usr/lib/", b"#!/opt/nautica-linux-2.0/usr/lib/", 1)
            original = "64de4b0d55999b112da217f42b994f03386f6bd20dfedc27a96bed4bb75cdf7a"
        if before != src:
            digest = hashlib.sha256(before).hexdigest() if before is not None else None
            require(original == digest or digest in PREVIOUS.get(name, ()),
                    f"Preserving a local change or a different release at {path}")
            updates[path] = before, src, mode
    return updates


def write(path, data, mode):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
        tmp = Path(f.name)
        try:
            f.write(data)
            f.flush()
            os.fchmod(f.fileno(), mode)
            os.fsync(f.fileno())
            tmp.replace(path)
        finally:
            tmp.unlink(missing_ok=True)


def apply(updates):
    done = []
    try:
        for path, (before, src, mode) in updates.items():
            require((not os.path.lexists(path) if before is None else not path.is_symlink()
                     and path.read_bytes() == before), f"File changed during update at {path}")
            write(path, src, mode)
            done.append(path)
            if os.geteuid() == 0 and Path("/sys/fs/selinux/enforce").exists():
                subprocess.run(["/usr/bin/restorecon", path], check=True)
            require(path.read_bytes() == src, f"Could not verify {path}")
    except BaseException:
        for path in reversed(done):
            before, _, mode = updates[path]
            if before is None:
                path.unlink()
            else:
                write(path, before, mode)
        raise


def preference(home, action):
    flag = home/SETTING
    require(flag.resolve() == flag, "App access preference cannot be a link.")
    for directory in (home, flag.parent.parent, flag.parent):
        if action in ("access", "access-off", "repair") and not directory.exists():
            directory.mkdir(mode=0o700)
        if directory.exists():
            st = directory.lstat()
            require(stat.S_ISDIR(st.st_mode) and st.st_uid == os.getuid() and not st.st_mode & 0o022,
                    f"Check ownership and permissions of {directory}")
    current = None
    if flag.exists():
        st = flag.lstat()
        require(stat.S_ISREG(st.st_mode) and st.st_uid == os.getuid() and not st.st_mode & 0o022
                and st.st_size <= 32, f"Preserving {flag}")
        current = flag.read_bytes()
        require(current in (VALUE, OFF), f"Preserving {flag}")
    desired = {"access":VALUE, "access-off":OFF, "repair":current or VALUE}.get(action, current)
    if desired != current:
        write(flag, desired, 0o600)
    return desired


def check_runtime(root, files, system=False, staging=False):
    require(not changes(root, files, system=system, staging=staging),
            f"Launch fixes required in {root}. Run ./nautica_setup.sh --now or ./Install.sh install.")
    if staging or os.path.lexists(root/DEFAULT):
        require(not (root/DEFAULT).is_symlink() and (root/DEFAULT).read_bytes() == VALUE,
                "Invalid Nautica account defaults.")
    print("Verified Nautica launchers, Terminal, JetBrains Mono, AI, window tracking, Settings and memory protections.")


def main(args):
    if os.geteuid() == 0:
        require(args == ["system-update"] and os.getuid() == 0, "Run Nautica Setup as a normal user.")
        os.umask(0o077)
        os.environ.clear()
        os.environ.update(PATH="/usr/bin", LANG="C.UTF-8", HOME="/root")
        os.chdir("/")
    boot = runpy.run_path(str(HERE/"boot.py"))
    if os.geteuid() == 0:
        updates = changes(SYSTEM, sources(), system=True)
        if boot["needs_login_update"]():
            boot["update_login"](*boot["login_package"]())
        apply(updates)
        return
    if len(args) == 2 and args[0] in ("stage","check-login-image","verify","verify-system"):
        action, root = args[0], Path(args[1])
        files = sources()
        if action == "stage":
            # An ephemeral image, never a live user's preference directory.
            require(not os.path.lexists(root/DEFAULT) or (not (root/DEFAULT).is_symlink()
                    and (root/DEFAULT).read_bytes() == VALUE), "Preserving changed defaults.")
            apply(changes(root, files))
            if not (root/DEFAULT).exists():
                write(root/DEFAULT, VALUE, 0o600)
            print("Applied account defaults for new installations.")
        check_runtime(root, files, action in ("check-login-image","verify-system"),
                      action in ("stage","check-login-image"))
        return
    require(len(args) == 1 and args[0] in ("access", "access-off", "access-status", "repair", "repair-user"),
            "Unknown operation.")
    action = args[0]
    home = Path(pwd.getpwuid(os.getuid()).pw_dir)
    local = home/".local/opt/nautica-linux-2.0"
    if action == "access-off":
        preference(home, action)
        print("Account defaults off. Restart Nautica to apply. Individual settings are unchanged.")
        return
    enabled = preference(home, "access-status")
    files = sources()
    use_system = action != "repair-user" and SYSTEM.is_dir()
    require(local.is_dir() or use_system, "Install Nautica first.")
    personal = changes(local, files) if local.is_dir() else {}
    system = changes(SYSTEM, files, system=True) if use_system else {}
    for root, pending in ((local, personal), (SYSTEM, system)):
        if root.is_dir() and (root != SYSTEM or use_system):
            mode = enabled
            if mode is None and (root/DEFAULT).is_file():
                mode = (root/DEFAULT).read_bytes()
            print(root, "·", "update needed" if pending else "current", "·",
                  "account defaults on" if mode == VALUE and not pending else "private defaults", flush=True)
    login = use_system and boot["needs_login_update"]()
    if login:
        print("Pacific Login · Nautica Desktop ordering update needed.", flush=True)
    if action == "access-status":
        return
    if system or login:
        require(sys.stdin.isatty() and sys.stdout.isatty(), "Run ~/nautica_setup.sh --now in a terminal.")
        print("Updating the Nautica desktop and its private files. Current preferences are preserved.", flush=True)
        subprocess.run(["/usr/bin/sudo", "-k", "--", "/usr/bin/python3", "-IB", str(HERE/"app-access.py"),
                        "system-update"], check=True)
    if use_system:
        check_runtime(SYSTEM, files, system=True)
    apply(personal)
    if local.is_dir():
        check_runtime(local, files)
    enabled = preference(home, "access" if action == "access" else "repair")
    print("Account defaults", "enabled" if enabled == VALUE else "disabled", "for this user.")
    print("Restart Nautica to apply changes. No reboot is needed.")


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except (OSError, RuntimeError, tarfile.TarError, subprocess.CalledProcessError) as error:
        sys.exit(f"Nautica app access stopped. {error}")
