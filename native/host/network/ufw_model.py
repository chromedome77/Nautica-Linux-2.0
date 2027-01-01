"""What System Settings knows about the firewall (ufw). Everything here only reads. Changes go through pacific-firewall, with a password."""
from dataclasses import dataclass
import ipaddress
import json
import os
from pathlib import Path
import re
import subprocess

FOLDER, DEFAULTS = Path("/etc/ufw"), Path("/etc/default/ufw")
TOOL = "/usr/lib/pacific-native/pacific-firewall"
MARK = "### tuple ### "
SERVICES = (    # what people let in most: its name, and its ports as pacific-firewall takes them
    ("Remote Login (SSH)",("tcp:22",)),
    ("File Sharing (Windows and Mac)",("tcp:139,445","udp:137,138")),
    ("Printer Sharing",("tcp:631",)),
    ("Screen Sharing (VNC)",("tcp:5900",)),
    ("Remote Desktop (RDP)",("tcp:3389",)),
    ("Web Server",("tcp:80,443",)),
    ("Steam Remote Play and Transfers",("tcp:27036,27037,27040","udp:27031:27036")),
    ("KDE Connect and GSConnect",("tcp:1714:1764","udp:1714:1764")),
    ("Syncthing",("tcp:22000","udp:22000,21027")),
)


def settings(path):
    try:
        return {k.strip():v.strip().strip('"') for k, _, v in (l.partition("=") for l in path.read_text().splitlines() if "=" in l and not l.startswith("#"))}
    except OSError:
        return {}


def installed():
    return (FOLDER/"ufw.conf").is_file()


def on():
    """Whether it is on. ufw's service loads the rules at each start, and only when ufw itself is enabled."""
    if settings(FOLDER/"ufw.conf").get("ENABLED","").casefold() != "yes":
        return False
    try:
        told = subprocess.run(["systemctl","is-active","ufw.service"],capture_output=True,text=True,timeout=4,stdin=subprocess.DEVNULL).stdout.strip()
    except (OSError,subprocess.TimeoutExpired):
        told = ""
    return told in ("active","")    # without an answer, ufw's own setting counts


def closed():
    """Whether it blocks what no rule allows."""
    return settings(DEFAULTS).get("DEFAULT_INPUT_POLICY","DROP") in ("DROP","REJECT")


@dataclass(frozen=True)
class Rule:
    raw: str             # as it stands in the file, which is how pacific-firewall finds it again
    action: str          # allow, deny, reject or limit
    protocol: str        # tcp, udp or any
    ports: str           # 22, 80,443, 27031:27036 or any
    source: str          # the other side: any, an address or a network. Where it comes from, or where an outgoing one goes
    incoming: bool
    name: str = ""       # its comment, or the app profile it was made from
    special: bool = False    # more than this page can say or change

    def covers(self, protocol, port):
        if self.special or not self.incoming or self.protocol not in ("any",protocol):
            return False
        if self.source != "any" and self.action in ("deny","reject"):
            return False    # it keeps some out, not everyone
        return self.ports == "any" or any(int(a) <= port <= int(b or a) for a, _, b in (p.partition(":") for p in self.ports.split(",")))


def read(line):
    """A rule from its line, or None."""
    raw = line.removeprefix(MARK).strip()
    start, _, note = raw.partition(" comment=")
    words = start.split()
    if len(words) not in (7,9):
        return None
    try:
        name = bytes.fromhex(note).decode(errors="replace")
    except ValueError:
        name = ""
    action, protocol, ports, to, from_port, source = words[:6]
    everywhere = ("0.0.0.0/0","::/0")
    app = words[6].replace("%20"," ") if len(words) == 9 else "-"
    incoming = words[-1].startswith("in")
    peer, here = (source,to) if incoming else (to,source)
    return Rule(raw,action.partition("_")[0],protocol,ports,"any" if peer in everywhere else peer,incoming,name or (app if app != "-" else ""),
                ":" in action or words[-1] not in ("in","out") or here not in everywhere or from_port != "any")


def rules():
    found = []
    for name in ("user.rules","user6.rules"):
        try:
            found += [r for r in map(read,(l for l in (FOLDER/name).read_text().splitlines() if l.startswith(MARK))) if r]
        except OSError:
            pass
    return found


def groups(found):
    """Rules that belong together, such as those for IPv4 and IPv6, or all ports of one service. Gives lists of rules."""
    made = {}
    for rule in found:
        made.setdefault((rule.name or (rule.protocol,rule.ports),rule.action,rule.incoming,rule.special),[]).append(rule)
    return list(made.values())


def said(ports):
    """TCP 139, 445 from tcp:139,445."""
    protocol, _, numbers = ports.partition(":")
    return f"{protocol.upper()} {numbers.replace(':','–').replace(',',', ')}"


def title(group):
    one = group[0]
    return one.name or next((name for name, lists in SERVICES if {f"{r.protocol}:{r.ports}" for r in group} <= set(lists)),"") or ("Every port" if one.ports == "any" else "Port "+one.ports.replace(":","–").replace(",",", "))


def detail(group):
    """Which ports, and for whom."""
    ports = dict.fromkeys("Every port" if r.ports == "any" else said(f"{r.protocol}:{r.ports}") if r.protocol != "any" else "TCP and UDP "+r.ports.replace(":","–").replace(",",", ") for r in group)
    sources = list(dict.fromkeys(r.source for r in group))
    if not group[0].incoming:
        return f"{', '.join(ports)} · To {'any address' if 'any' in sources else ', '.join(sources)}"
    if all("/" not in s for s in sources) and "any" not in sources:
        return f"{', '.join(ports)} · {', '.join(sources)}"
    who = "Anyone" if "any" in sources else "Devices on "+", ".join(s for s in sources if s != "fe80::/10") if any(s != "fe80::/10" for s in sources) else "Devices nearby"
    return f"{', '.join(ports)} · {who}"


def addresses(text):
    """Addresses and networks separated by commas, each exactly as ufw keeps it, or () when one of them is not."""
    parts = text.split(",")
    try:
        nets = [ipaddress.ip_network(part) for part in parts]
    except ValueError:
        return ()
    exact = all(net.prefixlen and part == (str(net.network_address) if net.num_addresses == 1 else str(net)) for part, net in zip(parts,nets))
    return tuple(parts) if exact and len(parts) <= 8 and len(set(parts)) == len(parts) else ()


def networks():
    """The networks that this computer is in now, as pacific-firewall takes them. Virtual ones don't count."""
    try:
        told = json.loads(subprocess.run(["ip","-json","addr"],capture_output=True,text=True,timeout=4,stdin=subprocess.DEVNULL).stdout)
    except (OSError,ValueError,subprocess.TimeoutExpired):
        return []
    found = []
    for device in told:
        if device.get("link_type") != "ether" or not Path("/sys/class/net",device["ifname"],"device").exists():
            continue
        for address in device.get("addr_info",()):
            if address.get("family") == "inet" and address.get("scope") == "global":
                found.append(str(ipaddress.ip_network(f"{address['local']}/{address['prefixlen']}",strict=False)))
    return [*dict.fromkeys(found),"fe80::/10"] if found else []


def listening(text=None):
    """Programs that wait for connections from other devices: [(name, [(protocol, port)])]."""
    if text is None:
        try:
            text = subprocess.run(["ss","-tulnpH"],capture_output=True,text=True,timeout=4,stdin=subprocess.DEVNULL).stdout
        except (OSError,subprocess.TimeoutExpired):
            return []
    found = {}
    for line in text.splitlines():
        words = line.split()
        if len(words) < 6:
            continue
        address, _, port = words[4].rpartition(":")
        try:
            where = ipaddress.ip_address(address.strip("[]").partition("%")[0].replace("*","::") or "::")
        except ValueError:
            continue
        # Above 32767, UDP sockets are the other end of something that a program here started.
        if where.is_loopback or where.is_multicast or getattr(where,"ipv4_mapped",None) and where.ipv4_mapped.is_loopback or words[0] == "udp" and (int(port) > 32767 or port in ("5353","68","546")):
            continue
        name = re.search(r'\(\("([^"]+)"',line)
        entry = found.setdefault(name[1] if name else "",[])
        if (words[0],int(port)) not in entry:
            entry.append((words[0],int(port)))
    return sorted(((name,sorted(ports)) for name, ports in found.items()),key=lambda f:(not f[0],f[0].casefold()))


def verdict(ports, found, active, blocks):
    """What happens to connections from other devices to these ports: open, allowed, some or blocked."""
    if not active:
        return "open"
    let_in = []
    for protocol, port in ports:
        first = next((r for r in found if r.covers(protocol,port)),None)    # as in ufw, the first rule that fits decides
        let_in.append(first.action in ("allow","limit") if first else not blocks)
    return "allowed" if all(let_in) else "some" if any(let_in) else "blocked"


def asked(text):
    """Ports as a person types them: “22”, “80, 443” or “27031-27036”. Gives them as ufw writes them, or "" when they are none."""
    parts = [re.sub(r"\s*[-–:]\s*",":",p.strip()) for p in text.split(",") if p.strip()]
    for part in parts:
        if not re.fullmatch(r"\d{1,5}(:\d{1,5})?",part):
            return ""
        first, _, last = part.partition(":")
        if not 1 <= int(first) <= int(last or first) <= 65535:
            return ""
    return ",".join(parts) if len(parts) <= 15 else ""
