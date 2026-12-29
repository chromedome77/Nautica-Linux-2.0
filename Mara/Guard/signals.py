"""Summarize recent Nautica Security watch reports without invoking its collector."""
from contextlib import closing
import os
from pathlib import Path
import sqlite3
import stat
import time

ACCEPTED = "Remote sign-in accepted"
FAILED = "Remote sign-in attempt failed"
TRIP = "Decoy contacted"
REPEAT = "Repeated decoy connections"
PRESSURE = "Possible traffic flood"

# The collector groups many events into one record. Only its canonical count prefix
# is numeric evidence. No body, account name, or address crosses the SQLite boundary.
_QUERY = """
WITH reports AS (
    SELECT title, time, substr(body, 1, 32) AS prefix FROM entries
    WHERE kind = 'critical' AND source = 'Security watch'
      AND time BETWEEN ? AND ? AND title IN (?, ?, ?, ?, ?)
    LIMIT 5001
), events AS (
    SELECT title, time, CASE WHEN CAST(prefix AS INTEGER) BETWEEN 1 AND 999999999
        AND prefix GLOB (CAST(prefix AS INTEGER) || ' observed event(s).*')
        THEN CAST(prefix AS INTEGER) END AS n
    FROM reports
)
SELECT title, max(time), count(*), count(n), sum(n) FROM events GROUP BY title
"""


def _file(path):
    try:
        st = path.lstat()
    except FileNotFoundError:
        return None
    if not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid():
        raise ValueError
    return st.st_ino, st.st_mtime_ns, st.st_size


def _read(path, now):
    before = _file(path)
    wal = _file(path.with_name(path.name + "-wal"))
    shm = _file(path.with_name(path.name + "-shm"))
    if not before or bool(wal) != bool(shm) or _file(path.with_name(path.name + "-journal")):
        raise ValueError
    # mode=ro alone can create missing WAL sidecars. Use immutable only for a
    # closed snapshot, never for a live WAL whose latest commits must be seen.
    uri = path.as_uri() + "?mode=ro" + ("" if wal else "&immutable=1")
    deadline = time.monotonic() + .20
    with closing(sqlite3.connect(uri, uri=True, timeout=.05)) as db:
        db.execute("PRAGMA query_only=ON")
        db.execute("PRAGMA trusted_schema=OFF")
        db.execute("PRAGMA temp_store=MEMORY")
        db.setlimit(sqlite3.SQLITE_LIMIT_LENGTH, 65536)
        db.set_progress_handler(lambda: time.monotonic() >= deadline, 1000)
        db.set_authorizer(lambda action, table, column, schema, origin:
            sqlite3.SQLITE_DENY if action == sqlite3.SQLITE_READ and
            (origin != "reports" or table != "entries" or column not in ("time","kind","source","title","body"))
            else sqlite3.SQLITE_OK)
        rows = db.execute(_QUERY, (now-1800, now, ACCEPTED, FAILED, TRIP, REPEAT, PRESSURE)).fetchall()
    if not wal and (_file(path) != before or _file(path.with_name(path.name + "-wal"))):
        raise ValueError
    if sum(row[2] for row in rows) > 5000:
        raise ValueError
    return rows


def recent(home: Path, now: int) -> dict:
    """known describes query availability only. An empty window cannot establish safety."""
    try:
        rows = _read(home / ".local/state/pacific-native/knowledge.sqlite3", now)
    except (OSError, ValueError, OverflowError, sqlite3.Error):
        return dict(known=False, latest=0, cards=[])

    records = {}
    latest = 0
    for title, at, count, parsed, total in rows:
        if type(at) is not int or not now-1800 <= at <= now:
            return dict(known=False, latest=0, cards=[])
        latest = max(latest, at)
        records[title] = count, total if parsed == count else None

    cards = []

    def add(level, title, keys, noun, detail, step):
        counts = [records[key] for key in keys if key in records]
        if not counts:
            return
        if noun and all(events for _, events in counts):
            n = sum(events for _, events in counts)
        else:
            n, noun = sum(reports for reports, _ in counts), "watch report"
        label = f"{n:,} {noun}{'s' if n != 1 else ''} in 30 minutes."
        cards.append(dict(title=title, detail=f"{label} {detail}", step=step, level=level))

    add("urgent", "A remote sign-in succeeded", (ACCEPTED,), "accepted SSH sign-in",
        "Did you expect this access?",
        "Check Nautica AI → Critical now. If you don’t recognize the sign-in, disconnect the network and review access locally.")
    failures, events = records.get(FAILED, (0, 0))
    repeated = (events or failures) > 1
    add("review" if repeated else "info", "Repeated remote sign-in failures" if repeated else "A remote sign-in failed",
        (FAILED,), "failed sign-in",
        "Someone may be trying to get in, or a device may be retrying." if repeated else "This attempt failed.",
        "Check your devices for saved logins. Look in Nautica AI → Critical for any sign-in you don’t recognize.")
    add("review" if REPEAT in records else "info", "Repeated decoy contacts" if REPEAT in records else "Decoy contacted",
        (TRIP, REPEAT), "decoy contact", "A local network device reached the decoy. That alone doesn’t show a break-in.",
        "Check the device in Nautica AI → Critical before deciding whether to block it.")
    add("review", "Network traffic rose", (PRESSURE,), None,
        "Blocked requests or a busy connection queue can trigger this during normal use.",
        "Check for a busy download or backup. If the slowdown continues, review Nautica AI → Critical.")
    return dict(known=True, latest=latest, cards=cards)
