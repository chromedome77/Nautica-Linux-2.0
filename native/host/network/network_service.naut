"""NetworkManager adapter for Pacific-Native. No bus, secrets or commands in the status file."""
from functools import partial
from dataclasses import dataclass, field
import base64
import ipaddress as ip
import json
from host.core import safety
from host.core.text import printable
import os
from pathlib import Path
import re
import secrets
import struct
import subprocess
import time
from urllib.parse import urlsplit

try:
    import dbus
except ImportError:
    dbus = None

NM = "org.freedesktop.NetworkManager"
ROOT = "/org/freedesktop/NetworkManager"
NMCLI = "/usr/bin/nmcli"
ENV = {"PATH": "/usr/bin", "LC_ALL": "C.UTF-8"}
KINDS = {"802-3-ethernet": "Ethernet", "802-11-wireless": "Wi-Fi", "vpn": "VPN",
         "wireguard": "WireGuard", "bridge": "Bridge", "bond": "Bond", "vlan": "VLAN",
         "gsm": "Mobile Broadband", "bluetooth": "Bluetooth", "tun": "Tunnel",
         "team": "Team", "macvlan": "MACVLAN", "ip-tunnel": "IP Tunnel"}
WIRELESS = "802-11-wireless"
WIRED = "802-3-ethernet"
DEVICE_TYPES = {1: "Ethernet", 2: "Wi-Fi", 5: "Bluetooth", 8: "Mobile Broadband",
                10: "Bond", 11: "VLAN", 13: "Bridge", 16: "Tunnel", 29: "WireGuard"}
UUID = re.compile("[a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}")
FIELDS = ("auto", "method4", "ip4", "mask", "router4", "client", "method6", "ip6",
          "prefix", "router6", "dns4", "domains", "override4", "dns6", "override6",
          "metric", "mtu", "proxy", "http", "https", "socks", "exclude")


clean = partial(printable, most=192)


@dataclass
class Network:
    radio: str = "absent"
    services: dict = field(default_factory=dict)
    nearby: dict = field(default_factory=dict)
    managed: bool = True
    notice: str = ""
    adapter: str = ""
    # The rate and access point can change between reading and saving a profile.
    # Keep them out of the profile comparison in action().
    links: dict = field(default_factory=dict)

    def encode(self, token, message):
        yield ("status", token, self.radio, int(self.managed), message or self.notice)
        for uid, service in self.services.items():
            yield ("service", uid, service["name"], service["kind"])
            for key, value in service.items():
                if key not in ("name", "kind") and value:
                    yield ("value", key, value)
            for key, value in self.links.get(service.get("device"), {}).items():
                yield ("value", key, value)
        for path, ap in self.nearby.items():
            yield ("access", path, ap["name"], ap["security"], ap["strength"])


def hardware(name):
    if not re.fullmatch(r"[a-zA-Z0-9_.:-]{1,15}", name) or name in (".", ".."):
        return {}
    root = Path("/sys/class/net") / name
    result = {}
    for key, filename in (("mac","address"), ("speed","speed"), ("duplex","duplex"), ("actualMTU","mtu")):
        try:
            value = (root / filename).read_text().strip()
            if value not in ("-1", "unknown"):
                result[key] = value
        except OSError:
            pass
    try:
        bus = (root/"device/subsystem").resolve().name
        if bus == "usb":
            result["bus"] = "USB"
        if bus == "thunderbolt" or name.startswith("thunderbolt"):
            result["bus"] = "Thunderbolt"
    except OSError:
        pass
    return result


def fallback():
    result = Network(managed=False, notice="NetworkManager unavailable. Interface details are read only.")
    try:
        data = safety.output(["/usr/bin/ip", "-j", "address"], env=ENV, check=False, timeout=3)
        for device in json.loads(data)[:64]:
            name = device["ifname"]
            if name == "lo":
                continue
            kind = "Wi-Fi" if Path("/sys/class/net", name, "wireless").is_dir() else "Interface"
            values = dict(name=name, kind=kind, device=name, **hardware(name))
            values["state"] = "Link up" if device.get("operstate") == "UP" else "Link down"
            for addr in device.get("addr_info", ()):
                family = "4" if addr["family"] == "inet" else "6"
                values.setdefault("active"+family, f"{addr['local']}/{addr['prefixlen']}")
            result.services["device:"+name] = values
    except (OSError, ValueError, KeyError, subprocess.TimeoutExpired):
        pass
    return result


def addresses(values, version):
    entries = values.get("dns-data")
    if entries is not None:
        return ",".join(str(s.get("address", "") if isinstance(s, dict) else s) for s in entries)
    return ",".join(str(ip.ip_address(struct.pack("=I", n) if version == "4" else bytes(n)))
                    for n in values.get("dns", ()))


MANUAL = ("http","https","socks","exclude")
PAC_HEADER = "// Pacific proxy "


def manual_proxy(values):
    """Generate a PAC script from constrained data. Never evaluate a saved script."""
    host = r"[a-zA-Z0-9](?:[a-zA-Z0-9.-]*[a-zA-Z0-9])?"
    for kind in MANUAL[:3]:
        if not values[kind]:
            continue
        name, _, port = values[kind].rpartition(":")
        if not re.fullmatch(host, name) or not re.fullmatch("[0-9]{1,5}", port) or not 1 <= int(port) <= 65535:
            raise ValueError
    if not any(values[key] for key in MANUAL[:3]):
        if values["exclude"]:
            raise ValueError
        return ""
    lines = [PAC_HEADER+json.dumps([values[key] for key in MANUAL]), "function FindProxyForURL(url, host) {"]
    if values["exclude"]:
        for entry in values["exclude"].split(","):
            entry = entry.strip()
            if not re.fullmatch(r"(?:\*\.)?"+host, entry):
                raise ValueError
            lines.append(f'  if (shExpMatch(host, "{entry}")) return "DIRECT";')
    for scheme in ("http","https"):
        if values[scheme]:
            lines.append(f'  if (url.indexOf("{scheme}:") === 0) return "PROXY {values[scheme]}";')
    default = "SOCKS5 "+values["socks"] if values["socks"] else "DIRECT"
    return "\n".join(lines+[f'  return "{default}";', "}"])


def read_proxy(values, proxy):
    values.update(dict.fromkeys(MANUAL,""))
    values["proxy"] = ""
    url = str(proxy.get("pac-url", ""))
    script = str(proxy.get("pac-script", ""))
    if not proxy.get("method") and not url and not script:
        return
    try:
        if proxy.get("method") and script.startswith(PAC_HEADER) and len(script)<5000 and not url:
            data = json.loads(script.splitlines()[0][len(PAC_HEADER):])
            if isinstance(data,list) and len(data)==4 and all(isinstance(item,str) for item in data):
                candidate = dict(zip(MANUAL,data))
                if manual_proxy(candidate)==script:
                    values.update(candidate)
                    return
        if proxy.get("method") and url and not script and urlsplit(url).username is None:
            values["proxy"] = url
            return
    except (ValueError,RecursionError):
        pass
    values["proxyLocked"] = "Managed automatic proxy"


def profile(settings):
    con = settings["connection"]
    kind = str(con["type"])
    iface = settings.get(kind, {})
    m = dict(name=str(con["id"]), kind=KINDS[kind], type=kind,
             auto="yes" if con.get("autoconnect", True) else "no",
             mtu=str(iface.get("mtu", 0)), binding=str(con.get("interface-name", "")), state="Disconnected")
    if kind == WIRELESS:
        m["ssid"] = bytes(iface.get("ssid", ())).decode("utf8", "replace")
        m["locked"] = "yes" if "802-11-wireless-security" in settings else "no"
    if "802-1x" in settings:
        m["eap"] = ", ".join(settings["802-1x"].get("eap", ())).upper() or "Configured"
    read_proxy(m, settings.get("proxy", {}))
    basic = kind in (WIRED, WIRELESS, "bridge", "bond", "vlan") and not (con.get("controller") or con.get("master"))
    for v in ("4", "6"):
        data = settings.get("ipv"+v, {})
        entries = data.get("address-data", ())
        addr = entries[0] if entries else {}
        method = str(data.get("method", ""))
        m["method"+v] = method
        m["ip"+v] = str(addr.get("address", ""))
        m["router"+v] = str(data.get("gateway", ""))
        m["override"+v] = "yes" if data.get("ignore-auto-dns") else "no"
        m["dns"+v] = addresses(data, v)
        if v == "4":
            m["mask"] = str(ip.IPv4Network("0.0.0.0/"+str(addr["prefix"])).netmask) if addr else ""
            m["domains"] = ",".join(data.get("dns-search", ()))
            m["client"] = str(data.get("dhcp-client-id", ""))
            m["metric"] = str(data.get("route-metric", -1))
        else:
            m["prefix"] = str(addr.get("prefix", ""))
        if (method not in ("manual", "auto", "disabled", "ignore", "dhcp", "link-local")
                or len(entries) > 1 or (method != "manual" and entries)
                or (method == "manual" and not addr) or (data.get("addresses") and not entries)
                or (addr and set(addr) - {"address", "prefix"})):
            basic = False
    if basic and all(clean(m[key]) == m[key] and m[key].isascii() for key in FIELDS):
        m["edit"] = "yes"
    return m


def access_security(ap):
    flags = ap.get("RsnFlags", 0) | ap.get("WpaFlags", 0)
    return ("WPA2/WPA3" if flags & 0x500 == 0x500 else "WPA2" if flags & 0x100 else "WPA3" if flags & 0x400 else
            "Secured" if flags or ap.get("Flags", 0) & 1 else "Open")


def wifi_link(wireless, point):
    link = {}
    rate = int(wireless.get("Bitrate") or 0)
    if rate > 0:
        link["linkSpeed"] = f"{rate / 1000:g} Mb/s"
    if point:
        link["activeAP"] = str(wireless["ActiveAccessPoint"])
        link["security"] = point["security"]
        mhz = point.get("frequency", 0)
        if mhz == 2484:
            link.update(band="2.4 GHz", channel=14)
        elif mhz == 5935:
            link.update(band="6 GHz", channel=2)
        else:
            for band, base, step, low, high in (("2.4",2407,5,2412,2472), ("5",4000,5,4910,4980),
                                                ("5",5000,5,5005,5895), ("6",5950,5,5955,7115),
                                                ("60",56160,2160,58320,69120)):
                if low <= mhz <= high and (mhz-base) % step == 0:
                    link.update(band=band+" GHz", channel=(mhz-base)//step)
                    break
    return link


class Manager:
    """Read only the fields used in Settings. Passwords are never requested."""
    def __init__(self):
        self.bus = dbus.SystemBus(private=True)

    def scan(self, state):
        """Ask the adapter to look around. Its answer is in a later snapshot."""
        if state.adapter and state.radio == "on":
            try:
                self.obj(state.adapter).RequestScan({}, signature="a{sv}", dbus_interface=NM+".Device.Wireless", timeout=3)
            except dbus.DBusException:
                pass        # NetworkManager refuses while it is scanning already

    def obj(self, path):
        return self.bus.get_object(NM, path, introspect=False)

    def properties(self, path, suffix=""):
        return self.obj(path).GetAll(NM+suffix, dbus_interface="org.freedesktop.DBus.Properties",
                                     signature="s", timeout=3)

    def read(self):
        state = Network()
        base = self.properties(ROOT)
        paths = self.obj(ROOT+"/Settings").ListConnections(dbus_interface=NM+".Settings", timeout=3)
        for path in paths[:128]:
            try:
                settings = self.obj(path).GetSettings(dbus_interface=NM+".Settings.Connection", timeout=3)
                con = settings["connection"]
                uid = str(con["uuid"])
                if con["type"] in KINDS and UUID.fullmatch(uid):
                    state.services[uid] = profile(settings)
            except (dbus.DBusException, KeyError, ValueError, TypeError):
                state.notice = "Some connection details could not be read."
        active = {}
        for path in base.get("ActiveConnections", ()):
            ac = self.properties(path, ".Connection.Active")
            uid = str(ac.get("Uuid", ""))
            if uid in state.services:
                service = state.services[uid]
                service["state"] = {1:"Connecting", 2:"Connected", 3:"Disconnecting"}.get(ac["State"], "Disconnected")
                active[str(path)] = service
        for path in base.get("Devices", ()):
            dev = self.properties(path, ".Device")
            device = str(dev["Interface"])
            kind = DEVICE_TYPES.get(dev["DeviceType"])
            if not kind or device == "lo":
                continue
            service = active.get(str(dev.get("ActiveConnection")))
            if service is None:
                service = dict(name=device, kind=kind, state="Disconnected" if dev.get("Managed") else "Unmanaged")
                state.services["device:"+device] = service
            service.update(hardware(device), device=device)
            for v in ("4", "6"):
                config = dev.get("Ip"+v+"Config", "/")
                if config != "/":
                    data = self.properties(config, ".IP"+v+"Config")
                    rows = data.get("AddressData", ())
                    if rows:
                        service["active"+v] = f"{rows[0]['address']}/{rows[0]['prefix']}"
                    service["gateway"+v] = str(data.get("Gateway", ""))
                    service["given"+v] = ", ".join(n.get("address", "") for n in data.get("NameserverData", ()))
                    if v == "4":
                        service["wins"] = ", ".join(data.get("WinsServerData", ()))
            if kind == "Wi-Fi":
                state.adapter = str(path)
                state.radio = ("blocked" if not base.get("WirelessHardwareEnabled") else
                               "on" if base.get("WirelessEnabled") else "off")
                if state.radio == "on":
                    wireless = self.properties(path, ".Device.Wireless")
                    self.access_points(path, state, wireless)
                    if service["state"] == "Connected":
                        point = state.nearby.get(str(wireless.get("ActiveAccessPoint")))
                        state.links[device] = wifi_link(wireless, point)
        return state

    def access_points(self, device, state, wireless):
        active = wireless.get("ActiveAccessPoint", "/")
        paths = list(wireless.get("AccessPoints", ())[:96])
        if active != "/" and active not in paths:
            paths.insert(0, active)
        for path in paths:
            try:
                ap = self.properties(path, ".AccessPoint")
                name = bytes(ap["Ssid"]).decode("utf8")
                if not name or not name.isprintable() or len(name.encode()) > 32:
                    continue
                security = access_security(ap)
                state.nearby[str(path)] = dict(name=name, security=security, strength=int(ap["Strength"]), frequency=int(ap.get("Frequency", 0)),
                                               device=str(device), bssid=str(ap["HwAddress"]))
            except (dbus.DBusException, UnicodeError, KeyError):
                continue

    def create(self, settings):
        self.obj(ROOT+"/Settings").AddConnection(settings, signature="a{sa{sv}}",
                                                 dbus_interface=NM+".Settings", timeout=30)

    def join(self, path, ap, password, hidden=False):
        # Let NetworkManager complete an infrastructure profile for this AP.
        # Never put a passphrase on a command line or in the reply.
        wifi = {"ssid": dbus.ByteArray(ap["name"].encode()), "mode": "infrastructure"}
        if hidden:
            wifi["hidden"] = dbus.Boolean(True)
        settings = {WIRELESS: wifi, "connection": {"type": WIRELESS, "id": ap["name"], "autoconnect": dbus.Boolean(True)}}
        if password:
            settings["802-11-wireless-security"] = {
                "key-mgmt": "sae" if ap["security"] == "WPA3" else "wpa-psk", "psk": password}
        profile, active = self.obj(ROOT).AddAndActivateConnection(settings, ap["device"], path, signature="a{sa{sv}}oo",
                                                                  dbus_interface=NM, timeout=30)
        problem = self.outcome(active, ap["device"])
        if problem:
            # A network that was never joined isn't a known one, and would be tried again by itself.
            try:
                self.obj(profile).Delete(dbus_interface=NM+".Settings.Connection", timeout=5)
            except dbus.DBusException:
                pass
        return problem

    def outcome(self, active, device, patience=40):
        """Empty once connected, "password" when the network refused it, or "failed"."""
        until, reason = time.monotonic()+patience, 0
        while time.monotonic() < until:
            # The device forgets its reason soon after a failure: 7 no secrets, 8 to 11 the supplicant gave up.
            reason = int(self.properties(device, ".Device")["StateReason"][1]) or reason
            try:
                state = int(self.properties(active, ".Connection.Active")["State"])
            except dbus.DBusException:
                break
            if state == 2:
                return ""
            if state == 4:
                break
            time.sleep(0.2)
        return "password" if reason in (7, 8, 9, 10, 11) else "failed"


def refuses_wpa2(folder=Path("/etc/NetworkManager/conf.d")):
    """Whether this computer demands protected management frames, which networks with only WPA2 lack."""
    try:
        text = "\n".join(p.read_text(errors="replace") for p in sorted(folder.glob("*.conf")))
    except OSError:
        return False
    return bool(re.search(r"(?m)^\s*(?:wifi-sec|802-11-wireless-security)\.pmf\s*=\s*3\s*$", text))


def snapshot(scan=False):
    if dbus is None:
        return fallback()
    manager = None
    try:
        manager = Manager()
        state = manager.read()
        if scan:
            manager.scan(state)
        return state
    except (dbus.DBusException, OSError, ValueError, TypeError, KeyError):
        return fallback()
    finally:
        if manager:
            manager.bus.close()


def address(value, version):
    addr = ip.ip_address(value)
    if addr.version != int(version) or addr.is_unspecified or addr.is_multicast or "%" in value:
        raise ValueError
    return str(addr)


def modify(service, values):
    if service.get("edit") != "yes" or len(values) != len(FIELDS):
        raise ValueError
    new = dict(zip(FIELDS, values))
    changes = []
    changed = {key for key in FIELDS if new[key] != service[key]}
    if not changed or any(len(v) > 192 or not v.isascii() or not v.isprintable() for v in values):
        raise ValueError
    for key, prop in (("auto","connection.autoconnect"), ("override4","ipv4.ignore-auto-dns"),
                      ("override6","ipv6.ignore-auto-dns")):
        if key in changed:
            if new[key] not in ("yes","no"):
                raise ValueError
            changes += [prop, new[key]]
    for v in ("4","6"):
        base = "ipv"+v+"."
        prefix = "mask" if v == "4" else "prefix"
        method = new["method"+v]
        if {"ip"+v, "router"+v, prefix, "method"+v} & changed:
            if method not in ("auto", "manual", "disabled") or service["method"+v] not in ("auto","manual","disabled"):
                raise ValueError
            target = gateway = ""
            if method == "manual":
                host = address(new["ip"+v], v)
                net = ip.ip_interface(host+"/"+new[prefix])
                if v=="4" and str(net.netmask)!=new[prefix] or net.network.prefixlen == 0:
                    raise ValueError
                if v=="4" and net.network.prefixlen<31 and net.ip in (net.network.broadcast_address,net.network.network_address):
                    raise ValueError
                target = str(net)
                if new["router"+v]:
                    gateway = address(new["router"+v], v)
                    if gateway == host:
                        raise ValueError
            changes += [base+"method", method, base+"addresses", target, base+"gateway", gateway]
        if "dns"+v in changed:
            servers = new["dns"+v].split(",") if new["dns"+v] else []
            if len(servers) > 8 or (servers and method == "disabled"):
                raise ValueError
            changes += [base+"dns", ",".join(address(s.strip(),v) for s in servers)]
    if new["method4"] == new["method6"] == "disabled":
        raise ValueError
    if "domains" in changed:
        domains = [s.strip() for s in new["domains"].split(",")] if new["domains"] else []
        if len(domains)>8 or any(not re.fullmatch("[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?", label)
                                for domain in domains for label in domain.split(".")):
            raise ValueError
        changes += ["ipv4.dns-search", ",".join(domains)]
    if "client" in changed:
        if not re.fullmatch("[a-zA-Z0-9_.:-]{0,96}", new["client"]):
            raise ValueError
        changes += ["ipv4.dhcp-client-id", new["client"]]
    if "metric" in changed:
        if new["metric"] != "-1" and not re.fullmatch("[0-9]{1,8}", new["metric"]):
            raise ValueError
        changes += ["ipv4.route-metric", new["metric"]]
    if "mtu" in changed:
        if service["type"] not in (WIRED,WIRELESS) or not re.fullmatch("[0-9]{1,5}", new["mtu"]):
            raise ValueError
        if new["mtu"] != "0" and not 1280 <= int(new["mtu"]) <= 9000:
            raise ValueError
        changes += [service["type"]+".mtu", new["mtu"]]
    if "proxy" in changed or changed.intersection(MANUAL):
        url = new["proxy"]
        parsed = urlsplit(url)
        if service.get("proxyLocked") or url and (parsed.scheme not in ("http","https") or
                not parsed.hostname or parsed.username is not None or " " in url or parsed.port == 0):
            raise ValueError
        script = manual_proxy(new)
        if url and script:
            raise ValueError
        changes += ["proxy.method", "auto" if url or script else "none", "proxy.pac-url", url,
                    "proxy.pac-script", script]
    return changes


def create_profile(state, kind, values):
    # Only create inactive profiles. A separate operation is required to connect.
    name, interface, *options = values
    if (kind not in (WIRED, "wireguard", "bridge", "bond", "vlan")
            or not re.fullmatch("[a-zA-Z0-9][a-zA-Z0-9 ._()-]{0,47}", name)
            or not re.fullmatch("[A-Za-z][A-Za-z0-9_.-]{0,14}", interface)
            or interface == "lo" or any(s["name"]==name for s in state.services.values())):
        raise ValueError
    parents = {s["device"] for s in state.services.values() if s["kind"]=="Ethernet" and s.get("device")}
    if kind == WIRED and interface not in parents:
        raise ValueError
    if kind != WIRED and any(s.get("device")==interface or s.get("binding")==interface for s in state.services.values()):
        raise ValueError
    connection = {"type":kind, "id":name, "interface-name":interface, "autoconnect":dbus.Boolean(False)}
    settings = {"connection":connection, "ipv4":{"method":"auto"}, "ipv6":{"method":"auto"}, kind:{}}
    if kind == "wireguard":
        client, private, public, endpoint, allowed = options
        for key in (private,public):
            if not re.fullmatch("[A-Za-z0-9+/]{43}=",key) or len(base64.b64decode(key,validate=True))!=32:
                raise ValueError
        host, sep, port = endpoint.rpartition(":")
        if (not sep or not re.fullmatch("[0-9]{1,5}",port) or not 1<=int(port)<=65535 or
                not re.fullmatch(r"[A-Za-z0-9][a-zA-Z0-9.-]{0,251}[a-zA-Z0-9]|[a-zA-Z0-9]|\[[0-9a-fA-F:]+\]",host)):
            raise ValueError
        local = ip.IPv4Interface(client)
        if local.ip.is_multicast or local.ip.is_unspecified or local.network.prefixlen==0:
            raise ValueError
        routes = [str(ip.IPv4Network(entry.strip())) for entry in allowed.split(",")]
        if len(routes)>8 or private==public:
            raise ValueError
        peer = {"public-key":public,"endpoint":endpoint,"allowed-ips":dbus.Array(routes, signature="s")}
        data = {"address":str(local.ip),"prefix":dbus.UInt32(local.network.prefixlen)}
        settings[kind] = {"private-key":private,"peers":dbus.Array([peer],signature="a{sv}")}
        settings["ipv4"] = {"method":"manual", "address-data":dbus.Array([data],signature="a{sv}")}
        settings["ipv6"] = {"method":"disabled"}
    elif kind == "vlan":
        parent, tag = options
        if parent not in parents or not re.fullmatch("[0-9]{1,4}", tag) or not 1<=int(tag)<=4094:
            raise ValueError
        settings[kind] = {"parent":parent, "id":dbus.UInt32(int(tag))}
    elif options:
        raise ValueError
    elif kind == "bond":
        settings[kind] = {"options":dbus.Dictionary({"mode":"active-backup"},signature="ss")}
    return settings


def joinable(security, password):
    return (security == "Open" and password == "" or
            security in ("WPA2", "WPA3", "WPA2/WPA3") and bool(re.fullmatch("[ -~]{8,63}", password)))


def action(previous, current, fields):
    if not previous or not previous.managed or not current.managed:
        raise ValueError
    op, key, *values = fields
    if op == "create" and dbus is not None:
        create_profile(previous, key, values)
        return ["create",create_profile(current, key, values)]
    if op == "radio" and not values and previous.radio == current.radio and key in ("on","off") and current.radio in ("on","off") and key != current.radio:
        return ["radio","wifi",key]
    if op == "join" and len(values) == 1:
        ap = current.nearby[key]
        if any(ap[k]!=previous.nearby[key][k] for k in ("name", "security", "device", "bssid")):
            raise ValueError
        if joinable(ap["security"], values[0]):
            return ["join", key, ap, values[0]]
        raise ValueError
    if op == "hidden" and len(values) == 2:
        security, password = values
        if not re.fullmatch("[ -~]{1,32}", key) or current.radio != "on" or not joinable(security, password):
            raise ValueError
        return ["join", "/", dict(name=key, security=security, device=current.adapter), password, True]
    if not UUID.fullmatch(key) or current.services[key] != previous.services[key]:
        raise ValueError
    service = current.services[key]
    if op == "forget" and not values and service["kind"] == "Wi-Fi":
        return ["connection", "delete", "uuid", key]
    if op == "save":
        return ["connection", "modify", "uuid", key, *modify(service, values)]
    if not values and ((op=="up" and service["state"]=="Disconnected") or
                       (op=="down" and service["state"]=="Connected") or
                       (op=="renew" and service["state"]=="Connected" and service.get("method4")=="auto")):
        return ["connection", "down" if op=="down" else "up", "uuid", key]
    raise ValueError


def apply(args):
    from host.core import access
    if (args[0]=="create" or args[:2]==["connection","modify"]) and not access.admin():
        return "An Admin account is required to change system profiles."
    if os.getenv("PACIFIC_TEST") == "1":
        return "Host changes are disabled in this test session."
    if args[0] in ("join","create"):
        manager = None
        try:
            manager = Manager()
            if args[0]=="create":
                manager.create(args[1])
                return "Profile saved. Use Connect to activate it."
            if args[2]["security"] == "WPA2" and refuses_wpa2():
                return f"“{args[2]['name']}” only offers WPA2, and this computer is set to join WPA3 networks only."
            problem = manager.join(*args[1:])
            return problem if problem != "failed" else f"The Wi-Fi network “{args[2]['name']}” could not be joined."
        except dbus.DBusException:
            return "NetworkManager could not save this connection. Check settings and permissions."
        finally:
            if manager:
                manager.bus.close()
    try:
        proc = subprocess.run([NMCLI, "--wait", "35", *args], env=ENV, timeout=40,
                              stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except (OSError, subprocess.TimeoutExpired):
        return "Change unconfirmed. Refresh to check the host connection."
    if proc.returncode:
        return "NetworkManager could not apply the change. Check permissions and settings."
    # The reply carries the new state, so success needs words only when nothing seems to happen.
    return "Profile saved. Reconnect to use the changes." if args[1]=="modify" and args[4::2]!=["connection.autoconnect"] else ""


class Controller:
    def __init__(self):
        self.token = ""
        self.current = None

    def handle(self, packet, stopped=lambda:False):
        state = snapshot(True) if packet == b"scan" else snapshot()
        message = ""
        if packet not in (b"refresh", b"scan"):
            try:
                token, *fields = packet.decode("ascii").split("\t")
                if not token or token != self.token:
                    raise ValueError
                args = action(self.current, state, fields)
                self.token = ""
                if stopped():
                    return ""
                message = apply(args)
                state = snapshot()
            except (ValueError, KeyError):
                message = "No changes made. Check the values and the latest profile."
        self.current = state
        self.token = secrets.token_hex(12)
        return "".join("\t".join(map(clean, row))+"\n" for row in state.encode(self.token,message))


def controller():
    """The hidden test desktop gets sample networks. They are in the source only, never in the package."""
    samples = Path(__file__).resolve().parents[2]/"tests/network_samples.py"
    if os.getenv("PACIFIC_TEST") == os.getenv("PACIFIC_SAMPLES") == "1" and samples.is_file():
        import runpy
        return runpy.run_path(str(samples))["Samples"]()
    return Controller()
