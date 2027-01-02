"""UI exercise in a disposable Pacific Pilot home. All host calls are replaced."""
from dataclasses import replace
import os
from pathlib import Path
import sys

if __name__ != "__main__" or os.environ.get("PACIFIC_TEST") != "1":
    raise SystemExit("Run only on a disposable Pilot desktop.")
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import start
import naut
from host.network import firewall_service as f

rules = tuple(f.ufw.read(f"allow tcp 22 {ip} any {ip} in")
              for ip in ("0.0.0.0/0", "::/0"))
state = f.Snapshot("active", "yes", "DROP", "yes", rules, True,
                   ("192.0.2.0/24", "fe80::/10"), True)


def simulate(args):
    global state
    print("Simulated", args, flush=True)
    operation, *items = args
    if operation == "remove":
        state = replace(state, rules=tuple(r for r in state.rules if r.raw not in items))
    elif operation == "allow":
        who, name, *ports = items
        pending = list(state.rules)
        for source in (["0.0.0.0/0", "::/0"] if who == "any" else who.split(",")):
            destination = "::/0" if ":" in source else "0.0.0.0/0"
            for spec in ports:
                proto, numbers = spec.split(":", 1)
                pending.append(f.ufw.read(f"allow {proto} {numbers} {destination} any {source} in comment={name.encode().hex()}"))
        state = replace(state, rules=tuple(pending))
    elif operation == "close":
        state = replace(state, incoming="DROP")
    else:
        state = replace(state, service="active" if operation == "on" else "inactive",
                        enabled="yes" if operation == "on" else "no")
    return "Preview only. No host rules changed."


f.snapshot = lambda: state
f.authorize = simulate
f.output = lambda *args: 'tcp LISTEN 0 128 0.0.0.0:8000 0.0.0.0:* users:(("Demo",pid=1,fd=3))\n'
from host.network import network_service as n
import copy
net = n.Network(radio="on", notice="Preview only. No host connections changed.")


def sample(number, title, kind, active=False):
    entry = n.profile({"connection":{"type":kind, "id":title},
                       "ipv4":{"method":"auto"}, "ipv6":{"method":"auto"}})
    if active:
        entry.update(device="enp2s0", state="Connected", active4="192.0.2.53/24", gateway4="192.0.2.1",
                     given4="192.0.2.1", mac="02:00:00:00:00:01", speed="1000", duplex="full")
    if kind==n.WIRELESS:
        entry.update(ssid=title, locked="yes")
    net.services[f"00000000-1111-2222-3333-{number:012d}"] = entry
    return entry


sample(0, "USB-C LAN", n.WIRED, True).update(proxy="https://example.org/proxy.pac",bus="USB")
sample(1, "Pacific Studio", n.WIRELESS, True).update(device="wlan0")
sample(2, "Library", n.WIRELESS)
sample(3, "Home", n.WIRELESS)
sample(4, "Studio VPN", "wireguard")
sample(5, "Test Bridge", "bridge")
net.nearby["/example/1"]=dict(name="Guest Network", security="WPA2", strength=74, device="/example", bssid="demo")


def configure(args):
    print("Simulated NetworkManager", args[0], flush=True)
    if args[0]=="connection":
        item=net.services[args[3]]
        if args[1]=="modify":
            values=dict(zip(args[4::2],args[5::2]))
            if "ipv4.method" in values:
                ip,_,prefix=values["ipv4.addresses"].partition("/")
                item.update(method4=values["ipv4.method"], ip4=ip, router4=values["ipv4.gateway"],
                            mask=str(n.ip.ip_network("0.0.0.0/"+prefix).netmask) if ip else "")
            if "ipv4.dns" in values:
                item.update(dns4=values["ipv4.dns"])
        else:
            item["state"]="Connected" if args[1]=="up" else "Disconnected"
    if args[0]=="radio":
        net.radio=args[2]
    return net.notice


n.snapshot=lambda:copy.deepcopy(net)
n.apply=configure
sys.exit(start.main())
