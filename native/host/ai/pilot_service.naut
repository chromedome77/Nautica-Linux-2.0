"""Whether AI assistants may use this desktop, and their requests, for Software Update in System Settings.

The switch is Hybrid's own setting “automation”, so both desktops agree. An assistant's desktop tool (pacificpilot/consent.py)
writes a request with a task and an explanation; the person answers here. An answer counts until that session ends, the person
takes it back, or the switch is turned off.

This is a rule for assistants that keep to it. Another program of the account could write the same files.

Requests:  mode on|off    allow ID    deny ID    list
/run/pilot/status:  “state”, on or off; then for each request, newest first: “request”, ID, state, time, who, task, explanation"""
import fcntl
import json
import os
from pathlib import Path
import re
import tempfile
import time

from host.core.safety import audit, bounded_file
from host.core.settings_channel import framed

NAME = re.compile(r"([0-9a-f]{16})\.request")
KEPT, WAITING = 12, 6       # rows in the list, and requests that can wait at once


def words(value, most):
    if not isinstance(value,str):
        raise ValueError
    return " ".join("".join(c if c.isprintable() else " " for c in value).split())[:most]


def alive(process):
    try:
        os.kill(process,0)
        return True
    except OSError:
        return False


class Controller:
    realtime=True
    def __init__(self, home=None, folder=None):
        home = home or Path.home()
        self.navigation=self.published=None
        self.testing=os.getenv("PACIFIC_TEST")=="1"
        self.settings = home/".config/pacific-shell/settings.json"
        self.past = home/".local/state/pacific-pilot/requests.json"
        # A test desktop has requests of its own.
        runtime = Path(os.environ["XDG_RUNTIME_DIR"]) if os.getenv("PACIFIC_TEST") == "1" and "XDG_RUNTIME_DIR" in os.environ else Path(f"/run/user/{os.getuid()}")
        self.folder = folder or runtime/"pacific-pilot"
        self.rows, self.last = self.remembered(), None

    def open(self, _):
        try:
            self.folder.mkdir(mode=0o700,exist_ok=True)
            info = self.folder.lstat()
            if self.folder.is_symlink() or info.st_uid != os.getuid() or info.st_mode & 0o077:
                raise PermissionError
            (self.folder/"navigation").unlink(missing_ok=True)
            for old in self.folder.glob("*.answer"):        # of a desktop that has ended
                old.unlink()
            (self.folder/"answering").write_text(str(os.getpid()))
        except OSError:
            audit("service_failed")

    def close(self):
        """Also called after a request that makes no sense, so nothing ends here."""

    def publish(self):
        path=self.folder/"navigation"
        if self.navigation and (self.testing or (any(r["state"]=="allowed" for r in self.rows) and self.allowed())):
            if self.published!=self.navigation:
                self.write(path,self.navigation)
                self.published=self.navigation
        elif self.published:
            path.unlink(missing_ok=True)
            self.published=None

    def finish(self):
        (self.folder/"navigation").unlink(missing_ok=True)
        for path in (*self.folder.glob("*.answer"),self.folder/"answering"):
            path.unlink(missing_ok=True)

    def timeout(self):
        return 1

    # ---- the switch
    def allowed(self):
        try:
            return json.loads(self.settings.read_text())["automation"] is True
        except (OSError,ValueError,KeyError,TypeError):
            return False

    def allow(self, on):
        """Changes this one value, in the way Pacific Shell does it, so that nothing else in the file is lost."""
        self.settings.parent.mkdir(mode=0o700,parents=True,exist_ok=True)
        lock = os.open(self.settings.with_name("."+self.settings.name+".lock"),os.O_RDWR|os.O_CREAT|os.O_CLOEXEC|os.O_NOFOLLOW,0o600)
        try:
            fcntl.flock(lock,fcntl.LOCK_EX)
            try:
                values = json.loads(self.settings.read_text())
            except FileNotFoundError:
                values = {}
            if not isinstance(values,dict):
                raise ValueError
            self.write(self.settings,{**values,"automation":on})
        finally:
            os.close(lock)

    @staticmethod
    def write(path, value):
        path.parent.mkdir(mode=0o700,parents=True,exist_ok=True)
        with tempfile.NamedTemporaryFile("w",dir=path.parent,delete=False) as out:
            out.write(json.dumps(value,indent=2,ensure_ascii=False)+"\n")
        os.replace(out.name,path)

    # ---- the requests
    def remembered(self):
        try:
            rows = json.loads(bounded_file(self.past,256*1024))
            return [{"id":words(r["id"],16),"state":"ended" if r["state"] in ("waiting","allowed") else words(r["state"],10),"time":int(r["time"]),"who":words(r["who"],40),
                     "task":words(r["task"],120),"explanation":words(r["explanation"],1200),"process":0} for r in rows][:KEPT]
        except (OSError,ValueError,KeyError,TypeError):
            return []

    def look(self):
        """Takes in new requests, and notices sessions that have ended. Whether anything is different."""
        before = json.dumps(self.rows)
        known, there = {r["id"] for r in self.rows}, set()
        try:
            entries = sorted(self.folder.glob("*.request"))
        except OSError:
            entries = []
        for path in entries:
            m = NAME.fullmatch(path.name)
            if not m:
                continue
            there.add(m[1])
            if m[1] in known or sum(r["state"] == "waiting" for r in self.rows) >= WAITING:
                continue
            try:
                told = json.loads(bounded_file(path,16*1024))
                row = {"id":m[1],"state":"waiting","time":int(time.time()),"who":words(told["who"],40),"task":words(told["task"],120),
                       "explanation":words(told["explanation"],1200),"process":int(told["process"])}
                if not (row["who"] and row["task"] and row["explanation"] and row["process"] > 1):
                    raise ValueError
                self.rows.insert(0,row)
            except (OSError,ValueError,KeyError,TypeError,OverflowError):
                path.unlink(missing_ok=True)
        for row in self.rows:
            if row["state"] in ("waiting","allowed") and (row["id"] not in there or not alive(row["process"])):
                row["state"] = "missed" if row["state"] == "waiting" else "ended"
                self.forget(row["id"])
        busy = [r for r in self.rows if r["state"] in ("waiting","allowed")]
        rest = [r for r in self.rows if r not in busy]
        self.rows = sorted(busy+rest[:max(0,KEPT-len(busy))],key=lambda r:-r["time"])
        changed = json.dumps(self.rows) != before
        if changed:
            try:
                self.write(self.past,self.rows)
            except OSError:
                audit("service_failed")
        return changed

    def forget(self, name):
        for kind in (".request",".answer"):
            (self.folder/(name+kind)).unlink(missing_ok=True)

    def answer(self, name, word):
        row = next((r for r in self.rows if r["id"] == name and r["state"] in ("waiting","allowed")),None)
        if row is None or (word == "allow" and not self.allowed()):
            raise ValueError
        new = self.folder/("."+name)
        new.write_text(word)
        new.rename(self.folder/(name+".answer"))
        row["state"] = "allowed" if word == "allow" else "denied"
        self.write(self.past,self.rows)

    @framed
    def handle(self, packet, stopped):
        if packet.startswith(b"navigation "):
            if re.fullmatch(rb"navigation [A-Za-z0-9_-]{1,40} [A-Za-z0-9_-]{1,40} [A-Za-z0-9_-]{1,40}",packet):
                self.navigation=dict(zip(("app","pane","overlay"),packet.decode().split()[1:]))
                self.publish()
            return None
        changed = self.look()
        try:
            verb, _, rest = packet.decode("ascii").partition(" ")
            if verb == "mode" and rest in ("on","off"):
                self.allow(rest == "on")
                for row in [r for r in self.rows if r["state"] in ("waiting","allowed")] if rest == "off" else ():
                    self.answer(row["id"],"deny")
            elif verb in ("allow","deny"):
                self.answer(rest,verb)
            elif verb == "timeout":
                now = self.status()
                return now if changed or now != self.last else None
        except (OSError,ValueError):
            audit("request_rejected")
        return self.status()

    def status(self):
        if self.navigation:self.publish()
        rows = [("state","on" if self.allowed() else "off")]
        rows += [("request",r["id"],r["state"],r["time"],r["who"],r["task"],r["explanation"]) for r in self.rows]
        self.last = "".join("\t".join(map(str,row))+"\n" for row in rows)
        return self.last
