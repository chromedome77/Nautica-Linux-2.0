from pathlib import Path
import json
import sqlite3
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Guard import signals


class Signals(unittest.TestCase):
    now = 3000

    def setUp(self):
        self.home = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.path = self.home / ".local/state/pacific-native/knowledge.sqlite3"
        self.path.parent.mkdir(parents=True)
        self.db = sqlite3.connect(self.path, isolation_level=None)
        self.addCleanup(self.db.close)
        self.db.execute("PRAGMA journal_mode=WAL")
        self.db.execute("""CREATE TABLE entries(id INTEGER PRIMARY KEY, time INTEGER, kind TEXT,
                           title TEXT, body TEXT, source TEXT)""")
        self.db.execute("CREATE INDEX entries_kind ON entries(kind, time)")

    def insert(self, title, age=10, count=1, *, kind="critical", source="Security watch", body=None):
        if body is None:
            body = f"{count} observed event(s). SSH · 192.0.2.4\nprivate-user"
        self.db.execute("INSERT INTO entries VALUES(NULL,?,?,?,?,?)",
                        (self.now-age, kind, title, body, source))

    def read(self):
        report = signals.recent(self.home, self.now)
        self.assertEqual(set(report), {"known", "latest", "cards"})
        self.assertLessEqual(len(report["cards"]), 4)
        for card in report["cards"]:
            self.assertEqual(set(card), {"title", "detail", "step", "level"})
            self.assertIn(card["level"], {"urgent", "review", "info"})
        for text in ("192.0.2.4", "private-user", str(self.home), "observed event(s)"):
            self.assertNotIn(text, json.dumps(report))
        return report

    def unavailable(self):
        self.assertEqual(self.read(), dict(known=False, latest=0, cards=[]))

    def test_window_and_exact_scope(self):
        self.insert(signals.ACCEPTED, 1801)
        self.insert(signals.ACCEPTED, -1)
        self.insert(signals.ACCEPTED, kind="talk")
        self.insert(signals.ACCEPTED, source="Firewall")
        self.insert(signals.FAILED + " private-user")
        self.assertEqual(self.read(), dict(known=True, latest=0, cards=[]))
        self.insert(signals.FAILED, 1800)
        report = self.read()
        self.assertEqual(report["latest"], self.now-1800)
        self.assertEqual(report["cards"][0]["level"], "info")
        self.assertIn("1 failed sign-in ", report["cards"][0]["detail"])

    def test_live_wal_aggregates_reports_and_distinguishes_success(self):
        self.insert(signals.FAILED, 60, 5)
        self.insert(signals.FAILED, 0, 3)
        self.insert(signals.ACCEPTED, 2, 1)
        self.insert(signals.TRIP, 12, 2)
        self.insert(signals.REPEAT, 11, 1)
        self.insert(signals.PRESSURE, 12, 56)
        report = self.read()
        self.assertTrue(report["known"])
        self.assertEqual(report["latest"], self.now)
        accepted, failed, decoy, pressure = report["cards"]
        self.assertEqual(accepted["level"], "urgent")
        self.assertIn("1 accepted SSH sign-in", accepted["detail"])
        self.assertIn("8 failed sign-ins", failed["detail"])
        self.assertEqual(failed["level"], "review")
        self.assertIn("3 decoy contacts", decoy["detail"])
        self.assertEqual(decoy["level"], "review")
        self.assertIn("1 watch report", pressure["detail"])
        self.assertNotIn("56", pressure["detail"])

    def test_malformed_event_counts_fall_back_to_report_counts(self):
        for body in ("192.0.2.4 private-user", "-8 observed event(s).", "9100000000 observed event(s)."):
            self.insert(signals.FAILED, body=body)
        self.insert(signals.FAILED, count=8)
        failed, = self.read()["cards"]
        self.assertIn("4 watch reports", failed["detail"])
        self.assertNotIn("succeeded", str(failed))

    def test_closed_wal_snapshot_has_no_side_effects(self):
        self.insert(signals.TRIP)
        self.db.close()
        before = self.path.read_bytes()
        self.assertEqual(self.read()["cards"][0]["level"], "info")
        self.assertEqual(list(self.path.parent.iterdir()), [self.path])
        self.assertEqual(self.path.read_bytes(), before)

    def test_missing_invalid_link_or_incomplete_wal(self):
        self.db.close()
        backup = self.path.rename(self.path.with_name("original"))
        self.unavailable()
        self.assertFalse(self.path.exists())
        self.path.symlink_to(backup)
        self.unavailable()
        self.path.unlink()
        self.path.write_bytes(b"invalid")
        self.unavailable()
        backup.replace(self.path)
        self.path.with_name(self.path.name+"-wal").touch()
        self.unavailable()

    def test_view_cannot_redirect_to_unrelated_rows(self):
        self.db.execute("ALTER TABLE entries RENAME TO notes")
        self.db.execute("CREATE VIEW entries AS SELECT * FROM notes")
        self.unavailable()

    def test_over_limit_fails_without_partial_advice(self):
        self.db.execute("BEGIN")
        for i in range(5001):
            self.insert(signals.TRIP)
        self.db.commit()
        self.unavailable()
