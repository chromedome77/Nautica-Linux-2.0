"""Graphics cards, connections and drives, for Activity Monitor. Reads only."""
import ctypes as c
import os
from pathlib import Path
import socket
import struct


class Rates(c.Structure):
    _fields_ = [("gpu", c.c_uint), ("memory", c.c_uint)]


class Memory(c.Structure):
    _fields_ = [("total", c.c_ulonglong), ("free", c.c_ulonglong), ("used", c.c_ulonglong)]


class Running(c.Structure):
    _fields_ = [("pid", c.c_uint), ("used", c.c_ulonglong), ("instance", c.c_uint), ("compute", c.c_uint)]


class Sample(c.Structure):
    _fields_ = [("pid", c.c_uint), ("when", c.c_ulonglong), ("busy", c.c_uint), ("memory", c.c_uint),
                ("encoder", c.c_uint), ("decoder", c.c_uint)]


class Card:
    """The first graphics card. NVIDIA's driver tells the most; others give the load and their memory."""
    def __init__(self):
        self.lib = self.card = self.folder = None
        self.since = 0
        try:
            if Path("/proc/driver/nvidia/version").exists():
                lib, card = c.CDLL("libnvidia-ml.so.1"), c.c_void_p()
                if lib.nvmlInit_v2() == 0 and lib.nvmlDeviceGetHandleByIndex_v2(0, c.byref(card)) == 0:
                    self.lib, self.card = lib, card
        except (OSError, AttributeError):
            pass
        if not self.lib:
            self.folder = next((p.parent for p in sorted(Path("/sys/class/drm").glob("card[0-9]/device/gpu_busy_percent"))), None)

    def number(self, function, *before, scale=1.0):
        value = c.c_uint()
        try:
            return value.value*scale if getattr(self.lib, function)(self.card, *before, c.byref(value)) == 0 else -1
        except AttributeError:
            return -1

    def coder(self, function):
        value, period = c.c_uint(), c.c_uint()
        try:
            return value.value if getattr(self.lib, function)(self.card, c.byref(value), c.byref(period)) == 0 else -1
        except AttributeError:
            return -1

    def read(self):
        """name, load, memory used and total, temperature, power, limit, clock, fan, encoder, decoder; or None"""
        if self.lib:
            name, rates, memory = c.create_string_buffer(96), Rates(), Memory()
            self.lib.nvmlDeviceGetName(self.card, name, 96)
            load = rates.gpu if self.lib.nvmlDeviceGetUtilizationRates(self.card, c.byref(rates)) == 0 else -1
            known = self.lib.nvmlDeviceGetMemoryInfo(self.card, c.byref(memory)) == 0
            return (name.value.decode(errors="replace"), load, memory.used if known else -1, memory.total if known else -1,
                    self.number("nvmlDeviceGetTemperature", 0), self.number("nvmlDeviceGetPowerUsage", scale=.001),
                    self.number("nvmlDeviceGetEnforcedPowerLimit", scale=.001), self.number("nvmlDeviceGetClockInfo", 0),
                    self.number("nvmlDeviceGetFanSpeed"), self.coder("nvmlDeviceGetEncoderUtilization"),
                    self.coder("nvmlDeviceGetDecoderUtilization"))
        if self.folder:
            def value(name):
                try:
                    return int((self.folder/name).read_text())
                except (OSError, ValueError):
                    return -1
            return ("Graphics", value("gpu_busy_percent"), value("mem_info_vram_used"), value("mem_info_vram_total"),
                    -1, -1, -1, -1, -1, -1, -1)
        return None

    def processes(self):
        """{pid: (load, memory or -1)}"""
        found = {}
        if not self.lib:
            return found
        for function in ("nvmlDeviceGetGraphicsRunningProcesses_v3", "nvmlDeviceGetComputeRunningProcesses_v3"):
            rows, count = (Running*256)(), c.c_uint(256)
            try:
                if getattr(self.lib, function)(self.card, c.byref(count), rows) != 0:
                    continue
            except AttributeError:
                continue
            for row in rows[:count.value]:
                if row.used != 2**64-1:         # one that is in both lists is the same memory
                    found[row.pid] = (0, max(row.used, found.get(row.pid, (0, -1))[1]))
        rows, count = (Sample*1024)(), c.c_uint(1024)
        try:
            fine = self.lib.nvmlDeviceGetProcessUtilization(self.card, rows, c.byref(count), c.c_ulonglong(self.since)) == 0
        except AttributeError:
            fine = False
        if fine:
            newest = self.since
            for row in rows[:count.value]:
                if row.when > self.since and row.busy <= 100:
                    load, memory = found.get(row.pid, (0, -1))
                    found[row.pid] = (load+row.busy, memory)
                newest = max(newest, row.when)
            self.since = newest
        return found


def connections():
    """{socket: (sent, received, packets out, packets in)} of the TCP connections, as the kernel counts them."""
    found = {}
    try:
        with socket.socket(socket.AF_NETLINK, socket.SOCK_DGRAM, 4) as s:   # NETLINK_SOCK_DIAG
            s.settimeout(.5)
            for family in (socket.AF_INET, socket.AF_INET6):
                ask = struct.pack("=BBBxI48x", family, socket.IPPROTO_TCP, 1 << 1, 0xffffffff & ~(1 << 10))
                s.send(struct.pack("=IHHII", 16+len(ask), 20, 0x301, 1, 0)+ask)
                more = True
                while more:
                    data = s.recv(1 << 18)
                    at = 0
                    while at+16 <= len(data):
                        size, kind = struct.unpack_from("=IH", data, at)
                        if size < 16 or kind in (2, 3):
                            more = False
                            break
                        inode = struct.unpack_from("=I", data, at+16+68)[0]
                        part = at+16+72
                        while part+4 <= at+size:
                            length, attribute = struct.unpack_from("=HH", data, part)
                            if length < 4:
                                break
                            if attribute == 2 and inode and length >= 4+144:
                                sent, received, out, into = struct.unpack_from("=QQII", data, part+4+120)
                                found[inode] = (sent, received, out, into)
                            part += (length+3) & ~3
                        at += (size+3) & ~3
    except (OSError, struct.error):
        pass
    return found


def awake():
    """Programs that asked for the computer to stay awake."""
    try:
        import dbus
    except ImportError:
        return set()
    try:
        bus = dbus.SystemBus(private=True)
        try:
            manager = bus.get_object("org.freedesktop.login1", "/org/freedesktop/login1", introspect=False)
            rows = dbus.Interface(manager, "org.freedesktop.login1.Manager").ListInhibitors(timeout=2)
            return {int(r[5]) for r in rows if str(r[3]) == "block" and ("sleep" in str(r[0]) or "idle" in str(r[0]))}
        finally:
            bus.close()
    except dbus.DBusException:
        return set()


def drives():
    """What the drives say about themselves. UDisks asks them and needs no administrator rights for it."""
    try:
        import dbus
    except ImportError:
        return []
    ud, rows = "org.freedesktop.UDisks2", []
    try:
        bus = dbus.SystemBus(private=True)
        try:
            root = bus.get_object(ud, "/org/freedesktop/UDisks2", introspect=False)
            objects = dbus.Interface(root, "org.freedesktop.DBus.ObjectManager").GetManagedObjects(timeout=3)
            for path, parts in sorted(objects.items()):
                drive = parts.get(ud+".Drive")
                nvme, ata = parts.get(ud+".NVMe.Controller"), parts.get(ud+".Drive.Ata")
                if not drive or int(drive.get("Size", 0)) < 1 << 26:  # empty readers and the control part of a camera
                    continue
                row = dict(model=" ".join(filter(None, (str(drive.get("Vendor", "")), str(drive.get("Model", ""))))),
                           kind="NVMe" if nvme else "SATA" if ata else str(drive.get("ConnectionBus", "")).upper() or "–",
                           size=int(drive["Size"]), life=-1, spare=-1, heat=-1, written=-1, read=-1, hours=-1,
                           starts=-1, unsafe=-1, errors=-1, bad=-1, failing=0)
                part = nvme or ata or {}
                heat = float(part.get("SmartTemperature", 0))
                row["heat"] = round(heat-273.15) if heat > 0 else -1
                interface = ud+(".NVMe.Controller" if nvme else ".Drive.Ata")
                if part:
                    try:
                        smart = dbus.Interface(bus.get_object(ud, path, introspect=False), interface).SmartGetAttributes(
                            dbus.Dictionary({}, signature="sv"), timeout=3)
                    except dbus.DBusException:
                        smart = None
                    if nvme:
                        row["hours"] = int(part.get("SmartPowerOnHours", -1))
                        row["failing"] = int(bool(part.get("SmartCriticalWarning")))
                        if smart:
                            def value(key):
                                return int(smart.get(key, -1))
                            used = value("percent_used")
                            row.update(life=max(0, 100-used) if used >= 0 else -1, spare=value("avail_spare"),
                                       written=value("total_data_written"), read=value("total_data_read"),
                                       starts=value("power_cycles"), unsafe=value("unsafe_shutdowns"), errors=value("media_errors"))
                    else:
                        row["hours"] = int(part.get("SmartPowerOnSeconds", -3600))//3600
                        row["failing"] = int(bool(part.get("SmartFailing")))
                        row["bad"] = int(part.get("SmartNumBadSectors", -1))
                        for a in smart or ():
                            if int(a[0]) in (177, 173, 202, 231, 233) and int(drive.get("RotationRate", -1)) == 0 and row["life"] < 0:
                                row["life"] = int(a[3])
                            if int(a[0]) == 12:
                                row["starts"] = int(a[6])
                rows.append(row)
        finally:
            bus.close()
    except (dbus.DBusException, KeyError, TypeError, ValueError):
        return rows
    return rows


def heat():
    """The processor's temperature, or -1."""
    for folder in sorted(Path("/sys/class/hwmon").glob("hwmon*")):
        try:
            if (folder/"name").read_text().strip() in ("coretemp", "k10temp", "zenpower"):
                return round(int((folder/"temp1_input").read_text())/1000)
        except (OSError, ValueError):
            continue
    return -1
