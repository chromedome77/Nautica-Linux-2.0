"""Validate a saved review and its private SQLite history. Never invoke an installer."""
import json,sqlite3,sys,os
from pathlib import Path
db=Path.home()/".local/state/nautica-package-monitor/history.sqlite3"
assert db.stat().st_mode & 0o077==0
with sqlite3.connect(db.as_uri()+"?mode=ro",uri=True) as conn:
    assert conn.execute("pragma integrity_check").fetchone()==("ok",)
    report=json.loads(conn.execute("select report from reports").fetchone()[0])
    keys=set(conn.execute("select distinct scope,name from history"))
assert report["full"] and all((r["scope"],r["name"]) in keys for r in report["rows"])
assert len({(p["scope"],p["name"]) for p in report["rows"]})==len(report["rows"])
pending=[r for r in report["rows"] if r["scope"]=="Pending"]
if "--verified" in sys.argv:
    assert report["feeds"]["arch"] and report["feeds"]["kev"] and report["feeds"]["news"]
    assert report["source"]=="Arch mirror" and report["files"]
    assert all(r["archive"].startswith("SHA-256,") and r["verifiedAt"] for r in pending)
print("SQLite, history and findings checked.",len(pending),"pending")
