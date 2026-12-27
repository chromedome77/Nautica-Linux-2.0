"""Keeps the memory of Pacific AI up to date while the desktop runs, and lets the person look at it and clear it."""
import time
from host.ai.knowledge import Store


def flat(text, most=110):
    text = " ".join(str(text).split())
    return text if len(text) <= most else text[:most-1]+"…"


class Controller:
    PAUSE = 300

    def __init__(self, store=None,trap=None):
        self.store = store or Store()
        from host.ai.security_watch import Watch,Trap
        self.guard=Watch(self.store,trap or Trap())
        self.watching=False
        self.check_at=0
        self.on = None          # the desktop says whether it may collect
        self.checked = False
        self.next = 0.0

    def timeout(self):
        if self.guard.trap.sock:return 0.5
        if self.watching:return max(.5,min(self.next if self.on else self.check_at,self.check_at)-time.monotonic())
        return max(1.0, self.next-time.monotonic()) if self.on else None

    def close(self):
        self.guard.trap.close()

    def handle(self, packet, stopped):
        if packet == b"timeout":
            self.guard.trap.tick()
            if self.watching and time.monotonic()>=self.check_at:
                self.check_at=time.monotonic()+12
                try:alert=self.guard.poll()
                except (ValueError,OSError,KeyError):alert=None
                if alert:return self.status(alert)
            if self.on and time.monotonic() >= self.next:
                return self.collect()
            return None
        command, _, rest = packet.decode("ascii").partition(" ")
        if command in ("watch;","monitor;","collect;","pause;") and not rest:
            self.watching=command in ("watch;","monitor;")
            if self.watching:self.check_at=time.monotonic()+1
            else:self.guard.trap.close()
            command={"watch;":"collect;","monitor;":"pause;"}.get(command,command)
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
        from host.ai import computer_facts
        self.next = time.monotonic()+self.PAUSE
        if not self.checked:
            self.store.repair()
            self.checked = True
        self.store.collect()
        self.store.measure(computer_facts.measures())
        alert=self.store.alert()
        if alert and self.watching:
            from host.ai.security_watch import notification
            with self.store.change() as db:
                alert=notification(db,int(time.time()),alert[1])
        with self.store.open() as db:
            prefs=dict(db.execute("SELECT key,value FROM meta WHERE key IN ('briefing','last-brief')"))
        today=time.strftime("%Y-%m-%d")
        if prefs.get("briefing")=="yes" and prefs.get("last-brief")!=today and time.localtime().tm_hour>=8:
            from host.ai.ai_studio import Studio
            studio=Studio(self.store)
            title,body,chart=studio.local("briefing")
            if studio.record("report",title+" · "+today,body,"Schedule"):
                with self.store.change() as db:db.execute("INSERT OR REPLACE INTO meta VALUES('last-brief',?)",(today,))
                alert=alert or ("daily."+today,"Nautica AI","Your daily briefing is ready in Reports.","/briefing")
        return self.status(alert)

    def status(self, alert=None):
        info = self.store.summary()
        rows = [("state", "on" if self.on else "off", info["size"], info["events"], info["notes"], info["talks"], info["first"])]
        if alert:
            rows.append(("alert", *alert))
        rows += [(kind, number, at, source, flat(title)) for number, at, kind, title, source in info["recent"]]
        return "".join("\t".join(map(str, row))+"\n" for row in rows)
