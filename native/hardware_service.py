"""Small, per-pane host adapters. No commands, bus paths or device names from the UI."""
from dataclasses import dataclass
import json
import safety
import access
import os
from pathlib import Path
import pwd
import secrets
import subprocess
import time

from system_service import clean


def run(program, *args):
    env = {k: os.environ[k] for k in ("HOME", "XDG_RUNTIME_DIR") if k in os.environ}
    env.update(PATH="/usr/bin", LC_ALL="C")
    return safety.output(["/usr/bin/"+program,*args],env=env,timeout=3).decode(errors="replace").strip()


@dataclass(frozen=True)
class Device:
    kind: str
    key: str
    label: str
    active: bool
    volume: int = -1
    muted: bool = False


def audio():
    result = []
    for kind in ("sink", "source"):
        default = run("pactl", "get-default-"+kind)
        for item in json.loads(run("pactl", "-f", "json", "list", kind+"s"))[:64]:
            if kind == "source" and item.get("monitor_of_sink") not in (None, "n/a", 4294967295):
                continue
            name = item["name"]
            if not name or name.startswith("-") or name.endswith(".monitor"):
                continue
            levels = [v["value"] for v in item["volume"].values()]
            level = round(max(levels)*100/65536) if levels else -1
            result.append(Device(kind, name, item.get("description") or name,
                                 default == name, level, bool(item["mute"])))
    return result


def bluetooth(change=None):
    try:
        import dbus
        bus = dbus.SystemBus(private=True)
        try:
            if change:
                obj = bus.get_object("org.bluez", change.key, introspect=False)
                if change.kind == "adapter":
                    dbus.Interface(obj, "org.freedesktop.DBus.Properties").Set(
                        "org.bluez.Adapter1", "Powered", dbus.Boolean(not change.active), timeout=5)
                else:
                    interface = dbus.Interface(obj, "org.bluez.Device1")
                    (interface.Disconnect if change.active else interface.Connect)(timeout=8)
                return
            root = bus.get_object("org.bluez", "/", introspect=False)
            objects = dbus.Interface(root, "org.freedesktop.DBus.ObjectManager").GetManagedObjects(timeout=3)
            result = []
            for path, interfaces in objects.items():
                for key, kind, state in (("Adapter1","adapter","Powered"), ("Device1","paired","Connected")):
                    device = interfaces.get("org.bluez."+key)
                    if device and (kind == "adapter" or device.get("Paired")):
                        result.append(Device(kind, str(path), str(device.get("Alias") or "Bluetooth"),
                                             bool(device.get(state))))
            return result[:64]
        finally:
            bus.close()
    except ImportError as error:
        raise OSError("Bluetooth service missing") from error
    except dbus.DBusException as error:
        raise OSError("BlueZ unavailable") from error


def devices(pane):
    if pane=="icons":
        return [Device("icons","policy",access.icon_theme(),access.admin() and access.available())]
    if pane=="privacy" and access.admin() and access.available():
        return [Device("protection","policy",access.level(),True)]
    if pane == "sound":
        return audio()
    if pane == "bluetooth":
        return bluetooth()
    if pane == "energy":
        current = run("powerprofilesctl", "get")
        text = run("powerprofilesctl", "list")
        return [Device("power", key, title, current == key)
                for key, title in (("power-saver","Power Saver"),("balanced","Balanced"),("performance","Performance"))
                if key+":" in text]
    return []


def apply(device, action):
    # A trial that plays sounds must also be able to turn them down.
    audible = device.kind in ("sink","source") and os.environ.get("PACIFIC_SOUNDS") == "1"
    if os.environ.get("PACIFIC_TEST") == "1" and not audible:
        raise PermissionError
    if device.kind=="icons":
        if not device.active or not access.change_icons(action):
            raise PermissionError
    elif device.kind=="protection":
        if not access.change(action):
            raise PermissionError
    elif device.kind in ("sink","source"):
        if action == "select":
            run("pactl","set-default-"+device.kind,device.key)
        elif action == "mute":
            run("pactl","set-"+device.kind+"-mute",device.key,"0" if device.muted else "1")
        elif action.isdecimal() and 0 <= int(action) <= 100:
            run("pactl","set-"+device.kind+"-volume",device.key,str(int(action))+"%")
            if device.muted and int(action):
                run("pactl","set-"+device.kind+"-mute",device.key,"0")
        else:
            raise ValueError
    elif device.kind == "power" and action == "select":
        run("powerprofilesctl","set",device.key)
    elif device.kind in ("adapter","paired") and action == "toggle":
        bluetooth(device)
    else:
        raise ValueError


def facts(pane):
    if pane=="icons":
        yield "Account type","Admin" if access.admin() else "Standard"
        yield "Policy",access.level()
    if pane in ("privacy","users","update"):
        yield "Account type","Admin" if access.admin() else "Standard"
        yield "User Account Control",access.level()
        if pane=="privacy" and not access.admin():
            yield "Policy changes","Admin only"
        elif pane=="privacy" and not access.available():
            yield "Policy changes","System package required"
    if pane == "games":
        yield "Vulkan drivers", "Detected" if any(Path("/usr/share/vulkan/icd.d").glob("*.json")) else "None detected"
        for label, executable in (("Steam","steam"),("GameMode","gamemoded"),("MangoHud","mangohud"),("Wine","wine")):
            yield label, "Installed" if os.access("/usr/bin/"+executable,os.X_OK) else "Not detected"
    elif pane == "users":
        me = pwd.getpwuid(os.getuid())
        yield "Signed in", me.pw_gecos.split(",")[0] or me.pw_name
        yield "Short name", me.pw_name
        yield "User ID", me.pw_uid
        yield "Login shell", Path(me.pw_shell).name
        for user in [p for p in pwd.getpwall() if 1000 <= p.pw_uid < 60000 and p.pw_uid != me.pw_uid][:32]:
            yield "Local account", user.pw_name
    elif pane == "datetime":
        yield "Time zone", str(Path("/etc/localtime").resolve()).split("/zoneinfo/")[-1] if Path("/etc/localtime").is_symlink() else time.tzname[0]
        try:
            sync = run("timedatectl","show","--property=NTPSynchronized","--value")
        except (subprocess.SubprocessError, OSError):
            sync = ""
        yield "Clock synchronized", {"yes":"Yes","no":"No"}.get(sync,"Unknown")
    elif pane == "language":
        yield "System locale", os.environ.get("LANG","C")
        yield "Regional time", time.strftime("%X %Z")
    elif pane == "update":
        for package in ("pacific-native","pacific-shell"):
            try:
                version = run("pacman","-Q",package).split()[-1]
            except (OSError,subprocess.SubprocessError):
                version = "Not registered"
            yield package, version
        if Path("/var/lib/pacman/sync").is_dir():
            try:
                updates = run("pacman","-Qu")
                yield "Updates in local databases", len(updates.splitlines())
            except subprocess.CalledProcessError as error:
                yield "Updates in local databases", "None listed" if error.returncode == 1 else "Unknown"
        yield "Local data read", time.strftime("%H:%M:%S")


PANES = ("icons","privacy","games","users","update","energy","language","datetime","bluetooth","sound")


class Controller:
    def __init__(self):
        self.token = self.pane = ""
        self.items = []

    def handle(self, packet, stopped=lambda:False):
        fields = packet.decode("ascii").split("\t")
        command,pane = fields[:2]
        if pane not in PANES:
            raise ValueError
        message = ""
        items,rows = [],[]
        try:
            if command != "refresh":
                if command != self.token or pane != self.pane or len(fields) != 4 or not self.token or not fields[2].isdecimal():
                    raise ValueError
                item = self.items[int(fields[2])]
                if stopped() or item not in devices(pane):
                    raise ValueError
                apply(item,fields[3])
            items = devices(pane)
            rows = [("value",k,v) for k,v in facts(pane)]
        except (ValueError,TypeError,IndexError,KeyError,AttributeError):
            message = "Device information changed. Refresh and try again."
        except (OSError,subprocess.SubprocessError):
            message = "Service unavailable." if command == "refresh" else "Couldn’t apply this change. Refresh to check the device."
        self.token,self.pane,self.items = secrets.token_hex(12),pane,items
        rows.insert(0,("status",self.token,pane,message))
        rows.extend(("device",i,d.kind,d.label,int(d.active),d.volume,int(d.muted)) for i,d in enumerate(items))
        return "".join("\t".join(map(clean,row))+"\n" for row in rows)
