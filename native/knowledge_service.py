"""Keeps the memory of Pacific AI up to date while the desktop runs, and lets the person look at it and clear it."""
import time
from knowledge import Store


def flat(text, most=110):
    text = " ".join(str(text).split())
    return text if len(text) <= most else text[:most-1]+"…"


class Controller:
    PAUSE = 300

    def __init__(self, store=None):
        self.store = store or Store()
        self.on = None          # the desktop says whether it may collect
        self.checked = False
        self.next = 0.0

    def timeout(self):
        return max(1.0, self.next-time.monotonic()) if self.on else None

    def handle(self, packet, stopped):
        if packet == b"timeout":
            if self.on and time.monotonic() >= self.next:
                return self.collect()
            return None
        command, _, rest = packet.decode("ascii").partition(" ")
        if command == "collect;" and not rest:
            self.on = True
            return self.collect()
        if command == "pause;" and not rest:
            self.on = False
        elif command == "forget" and rest in ("all;", "talks;") or command == "forget" and rest[:-1].isdigit() and rest.endswith(";") and len(rest) < 20:
            self.store.forget(rest[:-1])
        elif command != "show;" or rest:
            raise ValueError
        return self.status()

    def collect(self):
        import computer_facts
        self.next = time.monotonic()+self.PAUSE
        if not self.checked:
            self.store.repair()
            self.checked = True
        self.store.collect()
        self.store.measure(computer_facts.measures())
        return self.status(self.store.alert())

    def status(self, alert=None):
        info = self.store.summary()
        rows = [("state", "on" if self.on else "off", info["size"], info["events"], info["notes"], info["talks"], info["first"])]
        if alert:
            rows.append(("alert", *alert))
        rows += [(kind, number, at, source, flat(title)) for number, at, kind, title, source in info["recent"]]
        return "".join("\t".join(map(str, row))+"\n" for row in rows)
