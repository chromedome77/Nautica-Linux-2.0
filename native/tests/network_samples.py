"""Wi-Fi for hidden test desktops: a few networks that answer like NetworkManager. The password is pacific-sample."""
import copy
import time

import naut
from host.network import network_service as n

HOME, CAFE, AWAY = (f"{i}"*8+"-1111-4111-8111-"+f"{i}"*12 for i in (1, 2, 3))


def known(name, locked=True):
    settings = {"connection": {"id": name, "type": n.WIRELESS}, n.WIRELESS: {"ssid": name.encode()},
                "ipv4": {"method": "auto"}, "ipv6": {"method": "auto"}}
    if locked:
        settings["802-11-wireless-security"] = {}
    return n.profile(settings)


class Samples(n.Controller):
    def __init__(self):
        super().__init__()
        self.state = n.Network(radio="on", adapter="/wifi",
                               services={HOME: known("🌊 (5 GHz)"), CAFE: known("Studio Network"), AWAY: known("Summer House")})
        self.air = {}
        for i, (name, security, strength) in enumerate((
                ("🌊 (5 GHz)", "WPA3", 88), ("Studio Network", "WPA2/WPA3", 45), ("Harbor Café", "Open", 90), ("Lagoon Guest", "Open", 61),
                ("Old Router", "WPA2", 35), ("Upstairs", "WPA2/WPA3", 20), ("Office", "Secured", 72), ("Bakery", "WPA3", 28),
                ("A network with quite a long name", "WPA3", 50), ("Zebra", "WPA3", 70))):
            self.air[f"/ap{i}"] = dict(name=name, security=security, strength=strength, device="/wifi", bssid=str(i),
                                       frequency=5180 if i == 0 else 2437)
        self.connect(HOME)

    def connect(self, uid):
        self.state.links.clear()
        for key, service in self.state.services.items():
            for field in ("device", "mac", "active4", "gateway4", "given4"):
                service.pop(field, None)
            service["state"] = "Disconnected"
            if key == uid:
                service.update(state="Connected", device="wlan0", mac="02:00:00:00:00:10", active4="192.0.2.24/24",
                               gateway4="192.0.2.1", given4="192.0.2.1")
                for path, point in self.air.items():
                    if point["name"] == service["ssid"]:
                        self.state.links["wlan0"] = n.wifi_link({"ActiveAccessPoint":path, "Bitrate":866700 if uid==HOME else 144000},point)
                        break

    def handle(self, packet, stopped=lambda: False):
        self.state.nearby = self.air if self.state.radio == "on" else {}
        n.snapshot, n.apply = lambda scan=False: copy.deepcopy(self.state), self.apply
        return super().handle(packet, stopped)

    def apply(self, args):
        time.sleep(1.5)
        if args[0] == "radio":
            self.state.radio = args[2]
            self.state.nearby = self.air if args[2] == "on" else {}
            self.connect(HOME if args[2] == "on" else "")
        elif args[0] == "join":
            ap, password = args[2:4]
            if ap["security"] != "Open" and password != "pacific-sample":
                return "password"
            uid = f"{len(self.state.services)+1}"*8+"-1111-4111-8111-444444444444"
            self.state.services[uid] = known(ap["name"], ap["security"] != "Open")
            self.connect(uid)
        elif args[1] == "delete":
            if self.state.services.pop(args[3])["state"] == "Connected":
                self.connect("")
        elif args[1] == "modify":
            if "connection.autoconnect" in args:
                self.state.services[args[3]]["auto"] = args[args.index("connection.autoconnect")+1]
        else:
            self.connect(args[3] if args[1] == "up" else "")
        return ""
