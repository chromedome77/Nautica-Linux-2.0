"""What Pacific AI knows about this computer over time, in one private SQLite file.

Numbers that a machine writes (blocked packets, sign-ins, crashes, updates, hourly measures) are kept as numbers.
Notes and answers are kept as text that can be searched by its words. Nothing in here is ever sent anywhere by itself.
The system log is read, never changed. Whatever comes out of it is parsed to numbers, known accounts and
addresses first, so that a text which somebody else put into the log can't reach a model."""
from contextlib import contextmanager
from datetime import datetime
import ipaddress
import json
import os
from pathlib import Path
import pwd
import re
import selectors
import sqlite3
import subprocess
import time
from host.core import safety

DAY = 86400
LIMIT = 192*1024*1024
KEEP = dict(blocked=400*DAY, measures=400*DAY, event=800*DAY, talk=400*DAY)
FIELDS = "MESSAGE,_TRANSPORT,_COMM,_UID,_EXE,COREDUMP_EXE,COREDUMP_SIGNAL_NAME"
SCHEMA = """
CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value TEXT NOT NULL) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS blocked(hour INTEGER, source TEXT, reach TEXT, protocol TEXT, port INTEGER, count INTEGER NOT NULL,
    PRIMARY KEY(hour,source,reach,protocol,port)) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS measures(hour INTEGER, name TEXT, least REAL, most REAL, total REAL, samples INTEGER,
    PRIMARY KEY(hour,name)) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS entries(id INTEGER PRIMARY KEY, time INTEGER NOT NULL, kind TEXT NOT NULL, title TEXT NOT NULL,
    body TEXT NOT NULL, source TEXT NOT NULL, UNIQUE(time,kind,title,body));
CREATE INDEX IF NOT EXISTS entries_kind ON entries(kind,time);
CREATE VIRTUAL TABLE IF NOT EXISTS words USING fts5(title, body, content='entries', content_rowid='id', tokenize='porter unicode61 remove_diacritics 2');
CREATE TRIGGER IF NOT EXISTS entry_added AFTER INSERT ON entries BEGIN
    INSERT INTO words(rowid,title,body) VALUES(new.id,new.title,new.body); END;
CREATE TRIGGER IF NOT EXISTS entry_gone AFTER DELETE ON entries BEGIN
    INSERT INTO words(words,rowid,title,body) VALUES('delete',old.id,old.title,old.body); END;
"""
COMMON = frozenset("the and for are was were has have had this that with what when where which who whom why how does did can could "
                   "would should there their them they from into about any anyone anything some you your our out not all been being "
                   "computer pacific please tell show give know much many ein eine der die das und ist sind war hat habe wie was wer "
                   "warum wann wo mein meine nicht auf mit von für den dem des".split())
SECRET = re.compile(r"(?i)(pass(word|wort|phrase|code)|kennwort|\bpin\b|token|secret|api.?key|private.?key)\s*(is|ist|lautet|:|=)|-----BEGIN|\b(ghp|gho|sk|xox[bp])[-_][A-Za-z0-9_-]{12,}")
NAME = re.compile(r"[A-Za-z0-9._+-]{1,40}")
PACKET = re.compile(r"\[UFW BLOCK\] IN=(\S+) .*?SRC=([0-9a-fA-F.:]{2,45}) DST=([0-9a-fA-F.:]{2,45}) .*?PROTO=([A-Za-z0-9-]{1,10})(?:.*? DPT=(\d{1,5}))?(.*)")
FAILED = re.compile(r"pam_unix\(([a-z0-9-]{1,24}):auth\): authentication failure;.*? tty=(\S*) ruser=\S* rhost=(\S*)(?:\s+user=(\S+))?")
LOCKED = re.compile(r"pam_faillock\(([a-z0-9-]{1,24}):auth\): Consecutive login failures for user (\S+) account temporarily locked")
OPENED = re.compile(r"pam_unix\(([a-z0-9-]{1,24}):session\): session opened for user ([^\s(]+)")
SCREEN = re.compile(r"password check failed for user \((\S+)\)")
SSH = re.compile(r"Failed (?:password|publickey) for (?:invalid user )?(\S+) from ([0-9a-fA-F.:]{2,45}) port \d+")
SIGN_IN = ("greetd", "login", "sshd", "gdm-password", "gdm-autologin", "sddm", "lightdm")
HELPER = "Asked by the screen lock or another program"
ADMIN = ("sudo", "su", "su-l", "polkit-1", "pkexec")


def account(name):
    """The name of an account that exists. A wrong name may be a password that was typed into the wrong field."""
    try:
        return pwd.getpwnam(name).pw_name if NAME.fullmatch(name or "") else "an unknown account"
    except KeyError:
        return "an unknown account"


def person(name):
    try:
        return 1000 <= pwd.getpwnam(name).pw_uid < 60000
    except KeyError:
        return False


def reach(source, target):
    """Where a packet came from, seen from this computer."""
    source, target = ipaddress.ip_address(source), ipaddress.ip_address(target)
    if target.is_multicast or source.is_unspecified or str(target) == "255.255.255.255" or (target.version == 4 and str(target).endswith(".255")):
        return "announcement"
    return "internet" if source.is_global else "network"


def packet(message):
    match = PACKET.match(message)
    if not match:
        return None
    try:
        source, port = str(ipaddress.ip_address(match[2])), int(match[5] or 0)
        kind = reach(match[2], match[3])
    except ValueError:
        return None
    if port > 65535:
        return None
    # Late answers go to a random high port. Kept as one number, they don't fill the store or look like a scan.
    # A new TCP connection starts with SYN alone. Everything else belongs to one that this computer had opened itself.
    flags = match[6].split()
    if match[4] == "UDP" and port >= 32768 or match[4] == "TCP" and ("SYN" not in flags or "ACK" in flags):
        port = -1
    return source, kind, match[4].upper(), port


def unusual(kind, protocol, port):
    """Ordinary chatter: announcements to everybody, and late answers to something that this computer asked."""
    return kind != "announcement" and port > 0


def sign_in(message):
    """(kind, title, body) of a line about signing in, or None."""
    if match := FAILED.search(message):
        service, tty, host, name = match.groups()
        kind = "admin-failed" if service in ADMIN else "sign-in-failed"
        place = " from "+host if re.fullmatch("[0-9a-fA-F.:]{2,45}", host) else " at this computer's keyboard ("+tty.removeprefix("/dev/")+")" if re.fullmatch(r"/dev/tty\d{1,2}", tty) else ""
        return kind, "Wrong password for "+account(name), "Service "+service+place
    if match := SSH.search(message):
        try:
            return "sign-in-failed", "Wrong password for "+account(match[1]), "Service sshd from "+str(ipaddress.ip_address(match[2]))
        except ValueError:
            return None
    if match := SCREEN.search(message):
        return "sign-in-failed", "Wrong password for "+account(match[1]), HELPER
    if match := LOCKED.search(message):
        return "account-locked", "Account locked for a while: "+account(match[2]), "Too many wrong passwords, service "+match[1]
    if match := OPENED.search(message):
        service, name = match.groups()
        if service in SIGN_IN and person(name):
            return "sign-in", account(name)+" signed in", "Service "+service
        if service in ADMIN:
            return "admin", "Administrator rights used", "Service "+service
    return None


def journal(matches, since, cursor="", most=200_000, seconds=25):
    """New lines of the system log, oldest first. A flood of lines is read up to a limit and goes on the next time."""
    where = ["--after-cursor="+cursor] if cursor else ["--since=@"+str(int(since))]
    args = ["/usr/bin/journalctl", "--quiet", "--no-pager", "--output=json", "--all", "--output-fields="+FIELDS, *where, *matches]
    end, count, rest = time.monotonic()+seconds, 0, b""
    with subprocess.Popen(args, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL,
                          env={"PATH": "/usr/bin", "LANG": "C.UTF-8"}) as process:
        try:
            with selectors.DefaultSelector() as reader:
                reader.register(process.stdout, selectors.EVENT_READ)
                while count < most and (left := end-time.monotonic()) > 0 and reader.select(left):
                    chunk = os.read(process.stdout.fileno(), 262144)
                    if not chunk:
                        break
                    *lines, rest = (rest+chunk).split(b"\n")
                    if len(rest) > 1024*1024:
                        rest = b""
                    for line in lines:
                        count += 1
                        try:
                            row = json.loads(line)
                            if isinstance(row.get("MESSAGE", ""), str):
                                yield row, int(row["__REALTIME_TIMESTAMP"])//1_000_000
                        except (ValueError, KeyError, TypeError, RecursionError):
                            continue
        finally:
            process.kill()


def ports():
    """Every open port as (protocol, port, whether other devices can reach it)."""
    found = set()
    for line in safety.output(["/usr/bin/ss", "-tulnH"], timeout=3).decode("ascii", "replace").splitlines():
        part = line.split()
        if len(part) < 5 or part[0] not in ("tcp", "udp"):
            continue
        host, _, port = part[4].rpartition(":")
        host = host.strip("[]").split("%")[0]
        try:
            own = host != "*" and ipaddress.ip_address(host).is_loopback
        except ValueError:
            own = False
        # A program that only asks something gets a high port for a moment.
        if port.isdigit() and not (part[0] == "udp" and int(port) >= 32768):
            found.add((part[0], int(port), not own))
    return found


class Store:
    def __init__(self, home=None, path=None):
        if path is None:
            home = Path(home or Path.home())
            os.close(safety.state_directory(home))
            path = home/".local/state/pacific-native/knowledge.sqlite3"
        self.path = Path(path)

    @contextmanager
    def open(self):
        os.close(os.open(self.path, os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW | os.O_CLOEXEC, 0o600))
        db = sqlite3.connect(self.path, timeout=8, isolation_level=None)
        try:
            db.execute("PRAGMA journal_mode=WAL")
            db.execute("PRAGMA synchronous=NORMAL")
            db.execute("PRAGMA secure_delete=ON")
            db.execute("PRAGMA max_page_count=%d" % (LIMIT//4096))
            if db.execute("PRAGMA user_version").fetchone()[0] < 2:
                # The assistant and the collector may both start against the same v1 file.
                db.executescript("BEGIN IMMEDIATE;"+SCHEMA)
                if db.execute("PRAGMA user_version").fetchone()[0] < 2:
                    db.execute("ALTER TABLE entries ADD COLUMN thread INTEGER")
                    db.execute("CREATE INDEX chat_thread ON entries(coalesce(thread,-id),id) WHERE kind='talk'")
                    db.execute("PRAGMA user_version=2")
                db.execute("COMMIT")
            yield db
        finally:
            db.close()

    @contextmanager
    def change(self):
        with self.open() as db:
            db.execute("BEGIN IMMEDIATE")
            try:
                yield db
            except BaseException:
                db.execute("ROLLBACK")
                raise
            db.execute("COMMIT")

    def repair(self):
        """A damaged file is put aside, never deleted. A new one starts with what the system log still has."""
        try:
            with self.open() as db:
                if db.execute("PRAGMA quick_check(1)").fetchone()[0] == "ok":
                    return True
        except sqlite3.OperationalError:
            return False        # busy or full, not damaged
        except sqlite3.DatabaseError:
            pass
        for end in ("", "-wal", "-shm"):
            old = Path(str(self.path)+end)
            if old.exists():
                old.rename(str(self.path)+".damaged"+end)
        return False

    # -- what the computer writes ----------------------------------------------------------------
    def collect(self, now=None):
        """Everything new since the last time, also from the hours in which no desktop ran."""
        now = int(now or time.time())
        with self.open() as db:
            marks = dict(db.execute("SELECT key,value FROM meta"))
        first = now-60*DAY
        counts, cursors, entries = {}, {}, []
        for row, at in journal(["_TRANSPORT=kernel", "--grep=^\\[UFW BLOCK\\]"], first, marks.get("cursor.firewall", "")):
            cursors["cursor.firewall"] = row["__CURSOR"]
            if found := packet(row["MESSAGE"]):
                key = (at//3600, *found)
                counts[key] = counts.get(key, 0)+1
        words = "--grep=^(pam_unix|pam_faillock|password check failed|Failed (password|publickey))"
        for row, at in journal([words, "--case-sensitive=yes"], first, marks.get("cursor.accounts", "")):
            cursors["cursor.accounts"] = row["__CURSOR"]
            # The kernel adds these two fields. A program of an ordinary account can't pretend to be one of the services.
            if row.get("_UID") != "0" and row.get("_EXE") not in ("/usr/bin/sudo", "/usr/bin/pkexec", "/usr/bin/su", "/usr/bin/unix_chkpwd") \
                    and not (row.get("_COMM") in ("sudo", "pkexec", "su", "unix_chkpwd") and "_EXE" not in row):
                continue
            if found := sign_in(row["MESSAGE"]):
                entries.append((at, *found, "system log"))
        for row, at in journal(["MESSAGE_ID=fc2e22bc6ee647b6b90729ab34a250b1"], first, marks.get("cursor.crashes", "")):
            cursors["cursor.crashes"] = row["__CURSOR"]
            program, signal = str(row.get("COREDUMP_EXE", "")).rpartition("/")[2], str(row.get("COREDUMP_SIGNAL_NAME", ""))
            if NAME.fullmatch(program) and re.fullmatch("SIG[A-Z0-9]{2,10}", signal):
                entries.append((at, "crash", program+" crashed", signal, "system log"))
        # The password helper writes about the same wrong password as the service that asked for it.
        told = {(title, at//10+n) for at, kind, title, body, _ in entries if kind.endswith("-failed") and body != HELPER for n in (-1, 0, 1)}
        entries = [e for e in entries if e[3] != HELPER or (e[2], e[0]//10) not in told]
        entries += self.updates(marks, cursors, first)
        try:
            entries += self.doors(marks, cursors, now)
        except (OSError, subprocess.SubprocessError):
            pass
        with self.change() as db:
            db.executemany("INSERT INTO blocked VALUES(?,?,?,?,?,?) ON CONFLICT DO UPDATE SET count=count+excluded.count",
                           [(*key, count) for key, count in counts.items()])
            db.executemany("INSERT OR IGNORE INTO entries(time,kind,title,body,source) VALUES(?,?,?,?,?)", entries)
            db.executemany("INSERT OR REPLACE INTO meta VALUES(?,?)", cursors.items())
            if int(marks.get("tidied", 0)) < now-DAY:
                self.tidy(db, now)
        return sum(counts.values()), len(entries)

    def updates(self, marks, cursors, first, log=Path("/var/log/pacman.log")):
        """One entry for each update of the software, with the packages by name."""
        try:
            size, place = log.stat().st_size, int(marks.get("place.updates", 0))
            place = place if place <= size else 0
            with log.open("rb") as file:
                file.seek(max(place, size-8*1024*1024))
                data = file.read(8*1024*1024)
        except (OSError, ValueError):
            return []
        data = data[:data.rfind(b"\n")+1]
        cursors["place.updates"] = str(max(place, size-8*1024*1024)+len(data))
        groups = {}
        for line in data.decode("utf-8", "replace").splitlines():
            match = re.fullmatch(r"\[([0-9T:+-]{20,25})\] \[ALPM\] (installed|upgraded|removed|downgraded) ([A-Za-z0-9@._+-]{1,64}) \(([^()]{1,120})\)", line)
            if match:
                at = int(datetime.strptime(match[1], "%Y-%m-%dT%H:%M:%S%z").timestamp())
                if at >= first:
                    groups.setdefault((at//300, match[2]), [at]).append(match[3])
        return [(rows[0], "update", f"{len(rows)-1} package{'s'*(len(rows)>2)} {action}",
                 ", ".join(rows[1:61])+(" and more" if len(rows) > 61 else ""), "package log") for (_, action), rows in groups.items()]

    def doors(self, marks, cursors, now):
        current = ports()
        text = " ".join(sorted(f"{p}/{n}/{int(out)}" for p, n, out in current))
        before = marks.get("ports")
        cursors["ports"] = text
        if before is None:
            return []
        old = set(before.split())
        fresh = sorted((p, n) for p, n, out in current if out and f"{p}/{n}/1" not in old)
        return [(now, "port", f"A program opened port {n} ({p.upper()})", "Other devices can only reach it when the firewall allows it", "network state") for p, n in fresh[:12]]

    def measure(self, values, now=None):
        hour = int(now or time.time())//3600
        with self.change() as db:
            db.executemany("INSERT INTO measures VALUES(?,?,?,?,?,1) ON CONFLICT DO UPDATE SET least=min(least,excluded.least),"
                           "most=max(most,excluded.most),total=total+excluded.total,samples=samples+1",
                           [(hour, name, value, value, value) for name, value in values.items()])

    def tidy(self, db, now):
        db.execute("DELETE FROM blocked WHERE hour<?", ((now-KEEP["blocked"])//3600,))
        db.execute("DELETE FROM measures WHERE hour<?", ((now-KEEP["measures"])//3600,))
        db.execute("DELETE FROM entries WHERE kind IN ('talk','interaction','report','bookmark') AND time<?", (now-KEEP["talk"],))
        db.execute("DELETE FROM entries WHERE kind NOT IN ('talk','note') AND time<?", (now-KEEP["event"],))
        db.execute("INSERT OR REPLACE INTO meta VALUES('tidied',?)", (str(now),))

    # -- what people and models write ------------------------------------------------------------
    def remember(self, kind, title, body, source, now=None, thread=None):
        """A note or an answer. Something that looks like a password isn't written down."""
        if kind not in ("note", "talk") or SECRET.search(title) or SECRET.search(body):
            return False
        with self.change() as db:
            return db.execute("INSERT OR IGNORE INTO entries(time,kind,title,body,source,thread) VALUES(?,?,?,?,?,?)",
                              (int(now or time.time()), kind, title[:3500], body[:16384], source[:40], thread or None)).rowcount==1

    def chats(self, term="", page=0):
        # Entries saved before v2 have no grouping information. Give each its own stable negative ID.
        term=term.casefold().strip()
        with self.open() as db:
            match=""
            if term:
                db.create_function("matches", 2, lambda q,a: term in q.casefold() or term in a.casefold())
                match="HAVING max(matches(title,body))"
            rows=db.execute(f"""WITH chats AS (
                  SELECT coalesce(thread,-id) AS thread_id, min(id) first, max(time) latest, count(*) turns
                  FROM entries WHERE kind='talk' GROUP BY coalesce(thread,-id)
                  {match}
                  ORDER BY latest DESC,first DESC LIMIT 41 OFFSET ?)
                SELECT thread_id,latest,turns,entries.title FROM chats JOIN entries ON entries.id=chats.first
                ORDER BY latest DESC,first DESC""", (page*40,)).fetchall()
        return dict(chats=[dict(thread=key,time=at,count=n,title=" ".join(q.split())[:150]) for key,at,n,q in rows[:40]],
                    more=len(rows)>40)

    def turns(self, thread, before=0, limit=14):
        with self.open() as db:
            rows=db.execute("""SELECT id,title,body,source FROM entries WHERE kind='talk'
                AND coalesce(thread,-id)=? AND id<=? ORDER BY id DESC LIMIT ?""",
                (thread,before-1 if before else 2**63-1,limit+1)).fetchall()
        return dict(turns=[dict(entry=i,question=q,answer=a,source=s) for i,q,a,s in reversed(rows[:limit])],more=len(rows)>limit)

    def forget(self, what, thread=None):
        """One entry by its number, all conversations, or everything. The space is overwritten."""
        with self.change() as db:
            if what == "all":
                for table in ("blocked", "measures", "entries"):
                    db.execute("DELETE FROM "+table)
                # The places in the logs stay, so that what was forgotten isn't read in again.
                db.execute("DELETE FROM meta WHERE key NOT LIKE 'router.%' AND key NOT LIKE 'cursor.%' AND key NOT IN ('place.updates','ports')")
            elif what == "thread":
                db.execute("DELETE FROM entries WHERE kind IN ('talk','interaction','report','bookmark') AND coalesce(thread,-id)=?", (thread,))
            elif what == "talks":
                db.execute("DELETE FROM entries WHERE kind IN ('talk','interaction','report','bookmark','network')")
            else:
                db.execute("DELETE FROM entries WHERE id=? AND kind IN ('note','talk')", (int(what),))
            db.execute("INSERT INTO words(words) VALUES('optimize')")
        with self.open() as db:
            if what in ("all", "talks"):
                db.execute("VACUUM")
            db.execute("PRAGMA wal_checkpoint(TRUNCATE)")

    # -- reading ---------------------------------------------------------------------------------
    def search(self, question, most=5, kinds=("note", "talk", "crash", "update", "port", "account-locked"), without=()):
        words = [w for w in dict.fromkeys(re.findall(r"[0-9a-f]+(?:[.:][0-9a-f]+){3,7}|\w{3,32}", question.lower())) if w not in COMMON][:12]
        if not words:
            return []
        query = " OR ".join('"'+w+'"' for w in words)
        with self.open() as db:
            rows = db.execute(f"""SELECT e.id,e.time,e.kind,e.title,e.body,e.source FROM words JOIN entries e ON e.id=words.rowid
                WHERE words MATCH ? AND e.kind IN ({','.join('?'*len(kinds))}) ORDER BY bm25(words,3,1)-(e.kind='note')*2-e.time/3e8 LIMIT ?""",
                              (query, *kinds, most+len(without))).fetchall()
        return [row for row in rows if row[0] not in without][:most]

    def notes(self, most=12):
        with self.open() as db:
            return db.execute("SELECT id,time,kind,title,body,source FROM entries WHERE kind='note' ORDER BY time DESC LIMIT ?", (most,)).fetchall()

    def summary(self):
        with self.open() as db:
            kinds = dict(db.execute("SELECT kind,count(*) FROM entries GROUP BY kind"))
            first = db.execute("SELECT min(t) FROM (SELECT min(time) t FROM entries UNION ALL SELECT min(hour)*3600 FROM blocked)").fetchone()[0]
            recent = db.execute("SELECT id,time,kind,title,source FROM entries WHERE kind IN ('note','talk') ORDER BY time DESC LIMIT 12").fetchall()
        size = sum(p.stat().st_size for end in ("", "-wal") if (p := Path(str(self.path)+end)).exists())
        return dict(size=size, notes=kinds.pop("note", 0), talks=kinds.pop("talk", 0), events=sum(kinds.values()), first=first or 0, recent=recent)

    def attempts(self, since, until=None):
        """Blocked packets that aren't ordinary chatter: {source: (reach, packets, protocols and ports, first, last)}."""
        with self.open() as db:
            rows = db.execute("SELECT hour,source,reach,protocol,port,count FROM blocked WHERE hour>=? AND hour<=?",
                              (since//3600, (until or 1 << 40)//3600)).fetchall()
        found = {}
        for hour, source, kind, protocol, port, count in rows:
            if unusual(kind, protocol, port):
                item = found.setdefault(source, [kind, 0, set(), hour*3600, hour*3600])
                item[1] += count
                item[2].add((protocol, port))
                item[3], item[4] = min(item[3], hour*3600), max(item[4], hour*3600)
        return found

    def alert(self, now=None):
        """(key, title, text, question) when a device tries many doors, otherwise None. Each one is told once a day."""
        now = int(now or time.time())
        worst = max(((len(v[2]), v[1], s, v) for s, v in self.attempts(now-3600).items() if len(v[2]) >= 10 or v[1] >= 40), default=None)
        if not worst:
            return None
        key = f"alert.{worst[2]}.{now//DAY}"
        with self.change() as db:
            if db.execute("SELECT 1 FROM meta WHERE key=?", (key,)).fetchone():
                return None
            db.execute("DELETE FROM meta WHERE key LIKE 'alert.%' AND key NOT LIKE ?", (f"%.{now//DAY}",))
            db.execute("INSERT INTO meta VALUES(?,?)", (key, str(now)))
            db.execute("INSERT OR IGNORE INTO entries(time,kind,title,body,source) VALUES(?,?,?,?,?)",(now,"critical","Repeated connections blocked",f"{worst[1]} packets across {worst[0]} ports. No successful connection established by these events.","Firewall"))
        place = "on your network" if worst[3][0] == "network" else "on the internet"
        return (key, "Connection attempts were blocked", f"A device {place} ({worst[2]}) tried {worst[0]} port{'s'*(worst[0] != 1)}. The firewall let nothing in.",
                f"The device {worst[2]} tried to connect to this computer in the last hour. What did it try, is that a danger, and what should I do?")
