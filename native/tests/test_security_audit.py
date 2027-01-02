import sys,unittest,tempfile,json
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.ai import security_audit as audit, ai_studio, knowledge

class Audit(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.db=knowledge.Store(path=Path(tmp.name)/"audit.db")
        self.studio=ai_studio.Studio(self.db)
        self.check=self.enterContext(patch.object(audit,"checks",return_value=[("Test",audit.REVIEW,"Check again.")]))

    def test_schedule_catchup_and_deltas(self):
        def send(packet):return self.studio.handle(packet,lambda:False)
        self.assertIsNone(self.studio.timeout())
        send(b'{"action":"weekly","enabled":true}')
        self.assertGreater(self.studio.timeout(),0)
        self.assertEqual(json.loads(send(b"timeout")),dict(id=-1))
        self.assertIsNone(send(b"timeout"))
        self.assertIsNone(audit.Auditor(self.db).scheduled())
        self.check.assert_called_once()
        self.check.return_value=[("Test",audit.OK,"Fine.")]
        with patch.object(audit.time,"time",return_value=audit.time.time()+audit.WEEK):
            self.assertEqual(json.loads(send(b"timeout")),dict(id=-1))
        rows=self.studio.dispatch(dict(action="library"))["items"]
        self.assertEqual(len(rows),2)
        report=self.studio.dispatch(dict(action="entry",number=rows[0]["number"]))
        self.assertIn("Review → OK",report["text"])
        self.assertEqual(report["points"][0],("OK",1))
        send(b'{"action":"weekly","enabled":false}')
        self.assertIsNone(self.studio.timeout())

    def test_on_demand_without_memory(self):
        self.assertIn("Check again.",self.studio.dispatch(dict(action="audit"))["text"])
        self.assertEqual(self.studio.dispatch(dict(action="library"))["items"],[])
        self.studio.dispatch(dict(action="audit",remember=True))
        self.assertEqual(len(self.studio.dispatch(dict(action="library"))["items"]),1)

    def test_unreadable_files_are_not_confirmed_changes(self):
        def local(*args,**kwargs):
            if args[1]=="-Qq":return 0,"filesystem\nsystemd"
            if args[0]=="ionice":
                return 1,"filesystem: 50 total files, 1 altered file\nsystemd: 20 total files, 1 altered file\nwarning: filesystem: /etc/shadow (failed to calculate SHA256 checksum)\nwarning: systemd: /var/log/journal (GID mismatch)"
            return None,""
        with patch.object(audit,"run",side_effect=local):
            rows={k:(s,d) for k,s,d in real_checks(self.db,None,0)}
        self.assertEqual(rows["Restricted files"][0],audit.UNKNOWN)
        self.assertNotIn("filesystem",rows["System files"][1])
        self.assertIn("systemd",rows["System files"][1])

    def test_application_review_receives_only_totals(self):
        from host.apps import app_sandbox, app_permissions
        grants=app_sandbox.Grants()
        grants.change("first","a","a","account")
        grants.change("second","b","b","network")
        grants.spaces=("sensitive",)
        with patch.object(audit,"run",return_value=(None,"")), patch.object(app_permissions,"snapshot") as snapshot:
            snapshot.return_value=({"apps":{"private":{"build":"value"}}},{})
            self.assertEqual(grants.audit_counts(),(1,1,1,1))
            snapshot.return_value=(None,{})
            rows=real_checks(self.db,grants.audit_counts,0)
            state,detail=next((s,d) for k,s,d in rows if k=="Application exceptions")
            self.assertEqual(state,audit.REVIEW)
            self.assertIn("Saved approvals unavailable",detail)
            self.assertNotIn("sensitive",detail)

    def test_diagnostics_never_echo_raw_output(self):
        with patch.object(audit,"run",return_value=(None,"private value")):
            rows=real_checks(self.db,None,0)
        self.assertNotIn("private value",str(rows))
        self.assertEqual(dict((k,v) for k,v,_ in rows)["System files"],audit.UNKNOWN)

real_checks=audit.checks
