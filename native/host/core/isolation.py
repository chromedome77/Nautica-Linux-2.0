"""Two independent Wayland servers. Only the innermost socket enters a guest."""
import os
from pathlib import Path
import stat
import subprocess
import tempfile

from host.core.registry import REGISTRY, executable

HERE = Path(__file__).resolve().parents[2]      # the folder with start.py, the package's own
MOUNT = "/opt/pacific-native"
RUNTIME = "/run/pacific"
HOME = "/home/pacific"
BASE = dict(PATH="/usr/bin", LANG="C.UTF-8", HOME=HOME, XDG_RUNTIME_DIR=RUNTIME,
            XDG_SESSION_TYPE="wayland", XDG_CONFIG_HOME=HOME+"/.config",
            XDG_DATA_HOME=HOME+"/.local/share", XDG_CONFIG_DIRS="/etc/xdg",
            XDG_DATA_DIRS="/usr/share", XDG_CACHE_HOME=HOME+"/.cache",
            GSETTINGS_BACKEND="memory", GIO_USE_VFS="local")
FRAME_DATA = f"{HERE}/share:/usr/share"
NATIVE = dict(BASE, XDG_CURRENT_DESKTOP="PacificNative", XDG_DATA_DIRS=FRAME_DATA,
              DBUS_SESSION_BUS_ADDRESS="unix:path=/run/no-session-bus",
              DBUS_SYSTEM_BUS_ADDRESS="unix:path=/run/no-system-bus",
              # NVIDIA's driver keeps 16 bytes of each job for the card forever, unless this is 0.
              # Not documented by NVIDIA. Measured with 620.85.02 in PacificKit/compositor/README.md.
              __GL_4718a5="0",
              WLR_BACKENDS="wayland", WLR_WL_OUTPUTS="1", WLR_RENDERER="pixman",
              WLR_XWAYLAND="/usr/bin/false")


def display():
    path = Path(os.environ["XDG_RUNTIME_DIR"]) / os.environ["WAYLAND_DISPLAY"]
    if not path.is_absolute() or not stat.S_ISSOCK(path.lstat().st_mode):
        raise PermissionError("A Wayland display socket is required")
    return str(path)


def namespace(env, socket_path, *, guest):
    # Explicit mounts only. No host /proc, /tmp, /run, home, session bus,
    # environment, network, Wayland control FD or inherited desktop sockets.
    command = [executable(REGISTRY["bwrap"]), "--unshare-user", "--unshare-pid",
               "--unshare-net", "--unshare-ipc", "--unshare-uts", "--die-with-parent",
               "--new-session", "--cap-drop", "ALL", "--clearenv",
               "--ro-bind", "/usr", "/usr", "--symlink", "usr/lib", "/lib",
               "--symlink", "usr/lib", "/lib64", "--symlink", "usr/bin", "/bin",
               "--symlink", "usr/bin", "/sbin", "--proc", "/proc", "--dev", "/dev",
               "--size", "268435456", "--tmpfs", "/tmp", "--size", "268435456", "--tmpfs", "/run", "--dir", "/var",
               "--symlink", "../tmp", "/var/tmp", "--dir", "/etc/xdg",
               "--perms", "0700", "--dir", RUNTIME, "--perms", "0700", "--dir", HOME,
               "--chdir", HOME, "--ro-bind", socket_path, "/run/display"]
    for name in ("fonts", "ld.so.cache", "localtime") + (() if guest else ("passwd","group")):
        path = "/etc/"+name
        if Path(path).exists():
            command += ["--ro-bind", path, path]
    if guest:
        # The guest receives synthetic account records inside its own mount namespace.
        directory=Path(socket_path).parent
        for name in ("passwd","group"):
            command+=["--ro-bind",str(directory/("guest."+name)),"/etc/"+name]
        command += ["--disable-userns", "--ro-bind", str(HERE/"guest.conf"), "/etc/guest.conf",
                    "--ro-bind", str(HERE/"host/core/restrict.py"), "/etc/restrict.py"]
    # Neither environment discovers handlers, XDG autostarts or activatable apps.
    for path in ("applications", "dbus-1/services", "dbus-1/system-services"):
        command += ["--tmpfs", "/usr/share/"+path]
    for key, value in dict(env, WAYLAND_DISPLAY="/run/display").items():
        command += ["--setenv", key, value]
    return command + ["--hostname", "pacific-guest" if guest else "pacific-native"]


def snapshots(folder):
    """Pass only bounded text snapshots, never a host directory or a live socket."""
    try:
        directory = os.open(folder, os.O_DIRECTORY | os.O_NOFOLLOW | os.O_RDONLY)
    except OSError:
        return
    try:
        count = 0
        for name in sorted(os.listdir(directory)):
            if name.startswith(".") or not name.endswith(".txt") or not name.isprintable():
                continue
            try:
                fd = os.open(name, os.O_NOFOLLOW | os.O_NONBLOCK | os.O_RDONLY, dir_fd=directory)
                try:
                    meta = os.fstat(fd)
                    if not stat.S_ISREG(meta.st_mode) or meta.st_size > 262144:
                        continue
                    data = os.read(fd, 262145)
                finally:
                    os.close(fd)
            except OSError:
                continue
            if len(data) > 262144:
                continue
            copy = os.memfd_create("pacific-text", flags=0)
            os.write(copy, data)
            os.lseek(copy, 0, os.SEEK_SET)
            yield name, copy
            count += 1
            if count == 40:
                break
    finally:
        os.close(directory)


def native_storage(home):
    """Expose only the private Native workspace to the trusted desktop."""
    folder=home/".local"/"share"/"pacific-native"
    if folder.resolve()!=home.resolve()/".local"/"share"/"pacific-native":
        raise PermissionError("The Pacific-Native data directory must not contain symlinks")
    folder.mkdir(parents=True, exist_ok=True,mode=0o700)
    info=folder.lstat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid!=os.getuid() or info.st_mode & 0o077:
        raise PermissionError("Expected an owner-only Pacific-Native data directory")
    if folder.resolve()!=home.resolve()/".local"/"share"/"pacific-native":
        raise PermissionError("The Pacific-Native data directory must not contain symlinks")
    return ["--bind",str(folder),"/run/native-data"]


def battery_inputs(folder):
    for device in sorted(folder.glob("*")):
        try:
            if (device/"type").read_text().strip()!="Battery":
                continue
            if (device/"scope").exists() and (device/"scope").read_text().strip()=="Device":
                continue
            if not (device/"capacity").is_file() or not (device/"status").is_file():
                continue
            return ["--ro-bind",str(device/"capacity"),"/run/power/level",
                    "--ro-bind",str(device/"status"),"/run/power/status"]
        except OSError:
            continue
    return []


def graphics(render):
    """What a program in a namespace needs to draw with this card."""
    args = ["--dev-bind", str(render), str(render)]
    device = Path("/sys/class/drm") / render.name
    # DRM discovery needs the character-device link and its PCI metadata.
    if device.exists():
        target = device.resolve().parent.parent
        args += ["--ro-bind", str(target), str(target), "--dir", "/sys/class/drm",
                 "--symlink", str(device.resolve()), str(device),
                 "--symlink", str(device.resolve()), "/sys/dev/char/226:"+render.name[7:]]
        if (device/"device/vendor").read_text().strip() == "0x10de":
            args += ["--symlink", str(target), "/sys/bus/pci/devices/"+target.name]
            for module in ("/sys/module/nvidia", "/sys/module/nvidia_drm"):
                args += ["--ro-bind-try", module, module]
            for node in ("/dev/nvidiactl", "/dev/nvidia0", "/dev/nvidia-uvm"):
                args += ["--dev-bind-try", node, node]
    return args


def native_command(assets, software, icon_preview=False, assistant=False):
    from host.core.appearance import appearance
    env = NATIVE.copy()
    # Give the native compositor render access without a DRM master or input devices.
    render = next((p for p in Path("/dev/dri").glob("renderD*")
                   if p.is_char_device() and os.access(p, os.R_OK | os.W_OK)), None)
    if not any(Path("/usr/share/vulkan/icd.d").glob("*.json")):
        software = True
    if render and not software:
        env.update(WLR_RENDERER="vulkan", WLR_RENDER_DRM_DEVICE=str(render))
    else:
        env.update(LIBGL_ALWAYS_SOFTWARE="1", __EGL_VENDOR_LIBRARY_FILENAMES="/usr/share/glvnd/egl_vendor.d/50_mesa.json")
    args = namespace(env, display(), guest=False)
    if render and not software:
        args += graphics(render)
    # Keep the launcher, package build directory and audit outside the namespace.
    binaries = HERE if (HERE/"PacificNative").is_file() else HERE.parent/"Packages/native-build"
    for name in ("PacificNative", "icons"):
        args += ["--ro-bind", str(binaries/name), MOUNT+"/"+name]
    for name in ("labwc", "guest.conf", "Info.plist", "host/core", "broker.py"):
        args += ["--ro-bind", str(HERE/name), MOUNT+"/"+name]
    args += native_storage(Path.home())
    # A failed review store must never block a desktop login.
    from host.core.safety import review_directory
    try:
        args += ["--ro-bind",str(review_directory(Path.home())),"/run/patch-review"]
    except OSError:
        pass
    args += battery_inputs(Path("/sys/class/power_supply"))
    args += appearance(Path.home(),assets,icon_preview,assistant)
    for filename, fd in snapshots(Path.home() / "Documents"):
        args += ["--ro-bind-data", str(fd), HOME+"/Documents/"+filename]
    compositor = executable(REGISTRY["labwc"])
    from host.desktop.session import PATCHED, usable_server
    # Follow the login seat's fallback after an update or compositor failure.
    patched = os.getenv("PACIFIC_PANES") if os.getenv("PACIFIC_NATIVE_SEAT")=="1" else usable_server(Path.home())
    if patched:
        compositor = MOUNT+"/windowserver/labwc"
        args += ["--ro-bind", str(PATCHED), compositor, "--setenv", "PACIFIC_FINDER_DRAG", "1"]
    return args + ["--", compositor, "-C", MOUNT+"/labwc",
                   "-t", "Pacific-Native", "-S", "/usr/bin/python3 -I "+MOUNT+"/broker.py"]


def guest_command(socket_path, program, *, interactive=False):
    if not interactive:
        binary, = program
        program = ["/usr/bin/python3", "-I", "/etc/restrict.py", binary]
    env = dict(BASE, GDK_BACKEND="wayland", GSK_RENDERER="cairo", GTK_A11Y="none",
               GTK_USE_PORTAL="0", NO_AT_BRIDGE="1", LIBGL_ALWAYS_SOFTWARE="1",
               SHELL="/usr/bin/bash", TERM="xterm-256color",
               DBUS_SYSTEM_BUS_ADDRESS="unix:path=/run/no-system-bus")
    return namespace(env, socket_path, guest=True) + [
        "--", executable(REGISTRY["dbus"]), "--config-file=/etc/guest.conf", "--", *program]


def stop(process):
    if process.poll() is None:
        process.terminate()
        try:
            process.wait(timeout=2)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()


class Workspace:
    """Compositor stays outside the guest. A fresh tmpfs home dies with each run."""
    def __init__(self, entry, program):
        self.folder = tempfile.TemporaryDirectory(prefix="compat-", dir=os.environ["XDG_RUNTIME_DIR"])
        self.server = self.client = None
        self.program = program
        self.interactive = entry is REGISTRY["terminal"]
        runtime = self.folder.name
        uid,gid=os.getuid(),os.getgid()
        (Path(runtime)/"guest.passwd").write_text(f"pacific:x:{uid}:{gid}:Pacific:{HOME}:/usr/bin/bash\n")
        (Path(runtime)/"guest.group").write_text(f"pacific:x:{gid}:pacific\n")
        env = dict(NATIVE, WAYLAND_DISPLAY=display(), XDG_RUNTIME_DIR=runtime,
                   HOME=runtime, XDG_CONFIG_HOME=runtime, XDG_CACHE_HOME=runtime, XDG_DATA_HOME=runtime)
        try:
            self.server = subprocess.Popen(
                [executable(REGISTRY["labwc"]), "-C", str(HERE/"labwc"),
                 "-t", "Linux Compatibility · "+entry.name], env=env, cwd=runtime,
                stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        except BaseException:
            self.close()
            raise

    def poll(self):
        if self.server.poll() is not None:
            return 0 if self.client else 1
        if self.client:
            return self.client.poll()
        for socket in Path(self.folder.name).glob("wayland-[0-9]*"):
            if socket.is_socket():
                self.client = subprocess.Popen(
                    guest_command(str(socket), self.program, interactive=self.interactive), cwd=self.folder.name,
                    env={"PATH": "/usr/bin"}, stdin=subprocess.DEVNULL,
                    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                break
        return None

    def close(self):
        for process in (self.client, self.server):
            if process:
                stop(process)
        self.folder.cleanup()
