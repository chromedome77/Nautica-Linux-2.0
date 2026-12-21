"""Host-side UFW adapter. Only the trusted Native desktop sees this session's FIFO."""
from dataclasses import dataclass
import ipaddress
import safety
import os
from pathlib import Path
import re
import secrets
import stat
import subprocess
import ufw_model as ufw

PKEXEC = "/usr/bin/pkexec"
POLICY = "/usr/share/polkit-1/actions/local.pacific.native.firewall.policy"
ENV = {"PATH": "/usr/bin", "LANG": "C.UTF-8"}
MAX_RULES = 256


def output(*args):
    try:
        return safety.output(args,timeout=3,env=ENV,check=args[0]!="/usr/bin/systemctl").decode(errors="replace")
    except (OSError, subprocess.SubprocessError):
        pass
    return None


def trusted(path):
    try:
        info = Path(path).lstat()
        return stat.S_ISREG(info.st_mode) and info.st_uid == 0 and not info.st_mode & 0o022
    except OSError:
        return False


def installed_helper():
    return (all(trusted(p) for p in (PKEXEC, ufw.TOOL, POLICY))
            and os.access(ufw.TOOL, os.X_OK) and os.access(PKEXEC, os.X_OK))


def saved_rules(ipv6):
    rules = []
    complete = True
    for name in ("user.rules", "user6.rules"):
        if name == "user6.rules" and ipv6 == "no":
            continue
        try:
            with (ufw.FOLDER / name).open(errors="replace") as file:
                for line in file:
                    if not line.startswith(ufw.MARK):
                        continue
                    rule = ufw.read(line)
                    if rule is None or len(line) > 1024:
                        complete = False
                    elif len(rules) < MAX_RULES:
                        rules.append(rule)
                    else:
                        return tuple(rules), False
        except OSError:
            complete = False
    return tuple(rules), complete


def local_scope():
    # Use only the current physical interfaces selected by Hybrid. Never use
    # caller-provided addresses, a default route, or a stale network list.
    try:
        nets = [ipaddress.ip_network(value) for value in ufw.networks()]
    except (ValueError, KeyError, TypeError):
        return ()
    if not nets or len(nets) > 6 or any(net.prefixlen == 0 for net in nets):
        return ()
    return tuple(str(net) for net in nets)


def port_list(value):
    if not re.fullmatch(r"[0-9]{1,5}(:[0-9]{1,5})?(,[0-9]{1,5}(:[0-9]{1,5})?)*", value):
        return False
    return (ufw.asked(value) == value and len(re.split("[:,]", value)) <= 15
            and all(not part.startswith("0") for part in re.split("[:,]", value)))


def removable(rule):
    # Only plain inbound rules whose complete meaning fits the review sheet.
    if rule.special or not rule.incoming or rule.action not in ("allow", "deny", "reject", "limit"):
        return False
    fields = rule.raw.partition(" comment=")[0].split()
    if len(fields) != 7 or fields[0] != rule.action or rule.protocol not in ("tcp", "udp"):
        return False
    if not port_list(rule.ports) or len(rule.ports) > 40:
        return False
    try:
        return rule.source == "any" or ipaddress.ip_network(rule.source).prefixlen > 0
    except ValueError:
        return False


def removable_group(group):
    destinations = {item.raw.split()[3] for item in group}
    return (len(destinations) == len(group) and all(map(removable, group))
            and len(ufw.detail(group)) <= 64 and len(group[0].name) <= 60)


@dataclass(frozen=True)
class Snapshot:
    service: str
    enabled: str
    incoming: str
    ipv6: str
    rules: tuple
    complete: bool
    networks: tuple
    helper: bool

    @property
    def state(self):
        if self.service in ("firewalld", "nftables", "missing"):
            return self.service
        if self.service == "active" and self.enabled == "yes":
            return "on"
        if self.service == "inactive" and self.enabled == "no":
            return "off"
        return "unknown"

    @property
    def editable(self):
        return self.helper and self.complete and self.state in ("on", "off") and self.incoming in ("DROP","REJECT","ACCEPT")

    def groups(self):
        # Keep different sources separate. The same unrestricted rule for
        # IPv4 and IPv6 is one operation in UFW.
        groups = {}
        for r in self.rules:
            key = (r.name, r.protocol, r.ports, r.source, r.action, r.incoming, removable(r))
            groups.setdefault(key, []).append(r)
        return list(groups.values())


def snapshot():
    active = (output("/usr/bin/systemctl", "is-active", "ufw.service",
                     "firewalld.service", "nftables.service") or "").splitlines()
    service = active[0] if len(active) == 3 else "unknown"
    if len(active) == 3 and "active" in active[1:]:
        service = "firewalld" if active[1] == "active" else "nftables"
    elif not ufw.installed() and not Path("/usr/bin/ufw").exists():
        service = "missing"
    enabled = ufw.settings(ufw.FOLDER / "ufw.conf").get("ENABLED", "").lower()
    defaults = ufw.settings(ufw.DEFAULTS)
    ipv6 = defaults.get("IPV6", "").lower()
    rules, complete = saved_rules(ipv6)
    networks = local_scope()
    if ipv6 == "no":
        networks = tuple(n for n in networks if ":" not in n)
    return Snapshot(service, enabled, defaults.get("DEFAULT_INPUT_POLICY", ""), ipv6,
                    rules, complete and ipv6 in ("yes", "no"), networks, installed_helper())


def clean(value):
    return "".join(c if c.isprintable() else " " for c in str(value))[:160]


def rows(state, token, note, listening):
    yield ("status", token, state.state, state.enabled, state.incoming, state.ipv6,
           int(state.complete), int(state.editable), ", ".join(state.networks), note, state.service)
    for i, group in enumerate(state.groups()):
        r = group[0]
        families = {"IPv6" if "::" in item.raw.split()[3] else "IPv4" for item in group}
        family = " / ".join(sorted(families))
        detail = ufw.detail(group) + " · " + family
        if r.special:
            detail = "Advanced rule · Review in UFW"
        can_remove = removable_group(group)
        yield ("rule", str(i) if can_remove else "", ufw.title(group), detail, r.action)
    for title, ports in ufw.SERVICES:
        yield ("preset", title, *ports)
    if listening is None:
        yield ("unavailable",)
    else:
        for name, ports in ufw.listening(listening)[:80]:
            # Each action is scoped to one socket. An unidentified process
            # must never become a blanket exception for unrelated sockets.
            for proto, number in ports[:32]:
                if proto in ("tcp", "udp") and 0 < number <= 65535:
                    yield ("listener", name or "System service", f"{proto}:{number}")


def arguments(state, request):
    if not state.editable:
        raise ValueError
    if request == ["on"] and state.state == "off":
        return request
    if request == ["off"] and state.state == "on":
        return request
    if request == ["close"] and state.incoming == "ACCEPT":
        return request
    if len(request) == 2 and request[0] == "remove" and request[1].isdecimal():
        index = int(request[1])
        groups = state.groups()
        if index < len(groups) and removable_group(groups[index]):
            return ["remove", *[r.raw for r in groups[index]]]
    if len(request) in (4, 5) and request[0] == "allow":
        _, who, name, *lists = request
        if who == "local" and state.networks:
            who = ",".join(state.networks)
        elif who != "any":
            raise ValueError
        if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9 .,&()+/-]{0,59}", name):
            raise ValueError
        seen = set()
        for spec in lists:
            kind, _, value = spec.partition(":")
            if kind not in ("tcp", "udp") or kind in seen or not port_list(value):
                raise ValueError
            seen.add(kind)
        return ["allow", who, name, *lists]
    raise ValueError


def authorize(args):
    import access
    if not access.admin():
        return "An Admin account is required for firewall changes."
    # Use the installed action-specific policy. No terminal fallback,
    # password handling, arbitrary executable or shell command in Native.
    if not installed_helper() or os.environ.get("PACIFIC_TEST") == "1":
        return "Host authorization is unavailable."
    try:
        result = subprocess.run([PKEXEC, "--disable-internal-agent", ufw.TOOL, *args],
                                stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                stderr=subprocess.DEVNULL, env=ENV, cwd="/", timeout=120)
    except (OSError, subprocess.TimeoutExpired):
        return "Could not confirm the change. Check the current rules."
    return {0: "Firewall settings updated.", 126: "Authorization cancelled.",
            127: "Authorization denied or no host authentication agent."}.get(
                result.returncode, "UFW reported an error. Check the current rules.")


class Controller:
    def __init__(self):
        self.current = None
        self.token = ""

    def handle(self, packet, stopped=lambda: False):
        note = ""
        state = snapshot()
        if packet != b"refresh":
            try:
                token, *fields = packet.decode("ascii").split("\t")
                if not self.token or token != self.token or state != self.current:
                    note = "Settings changed. Review the refreshed rules and try again."
                else:
                    args = arguments(state, fields)
                    self.token = ""
                    if stopped():
                        return ""
                    note = authorize(args)
                    state = snapshot()
            except ValueError:
                note = "Invalid or unsupported firewall change."
        self.current = state
        self.token = secrets.token_hex(12)
        sockets = output("/usr/bin/ss", "-tulnpH")
        return "".join("\t".join(map(clean, row)) + "\n"
                       for row in rows(state, self.token, note, sockets))
