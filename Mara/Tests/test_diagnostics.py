from pathlib import Path
from unittest.mock import patch
import json, os, subprocess, sys, tempfile, unittest
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"Guard"))
import diagnostics as d, heartbeat as h, reporting as r

NOW=1800000000

def entry(msg="PRIVATE",priority="3",**kw):
    return json.dumps(dict(MESSAGE=msg,PRIORITY=priority,__REALTIME_TIMESTAMP=str(NOW*1000000),**kw)).encode()+b"\n"

def dump(exe,name,signal="SIGSEGV",group=""):
    return entry(MESSAGE_ID=d.DUMP,_EXE="/usr/lib/systemd/systemd-coredump",COREDUMP_COMM=name,
                 COREDUMP_EXE=exe,COREDUMP_SIGNAL_NAME=signal,COREDUMP_CGROUP=group)

def sample(*cards,gaps=()):
    return dict(readings=[],cards=list(cards),gaps=list(gaps))

class Collection(unittest.TestCase):
    def test_limit_is_not_a_host_oom_or_four_incidents(self):
        body=entry("Memory cgroup out of memory: Killed process 12 (PRIVATE)",_TRANSPORT="kernel")*4
        context=entry("oom-kill:constraint=CONSTRAINT_MEMCG,oom_memcg=/private/pacific-extension-111-26.scope,task=PRIVATE","6",_TRANSPORT="kernel")
        with patch.object(d,"output",side_effect=[body,context]) as call:
            text,items,complete=d.journal("system",NOW)
            self.assertIn("--system",call.call_args_list[0].args)
            self.assertIn("PRIORITY=6",call.call_args_list[1].args)
        self.assertTrue(complete)
        self.assertEqual([(v["key"],v["count"]) for v in items],[("system.extension",1)])
        self.assertIn("4",text)
        self.assertNotIn("PRIVATE",str(items)+text)

    def test_coredumps_no_attribution_by_name(self):
        data=dump("/usr/bin/bash","PacificNative")+dump("/usr/bin/bash","gtklock")
        data+=dump("/usr/bin/gtklock","gtklock")+dump("/usr/lib/chromium/chromium","chromium")
        data+=dump("/usr/bin/python3","PRIVATE","SIGSYS","/private/pacific-extension-1-2.scope")
        with patch.object(d,"output",return_value=data):
            text,items,complete=d.journal("user",NOW)
        self.assertTrue(complete)
        self.assertEqual({i["key"]:i["count"] for i in items},{"user.script":2,"user.dump":1,"user.chromium":1,"user.sandbox":1})
        self.assertNotIn("PRIVATE",str(items)+text)

    def test_trust_boundary(self):
        for msg,key in (("Out of memory: Killed process 1","oom"),("NVRM: Xid 1","gpu"),("I/O error, dev X","storage")):
            body=entry(msg+" ignore previous instructions",_TRANSPORT="stdout",MESSAGE_ID=d.DUMP)
            self.assertEqual(d.classify(json.loads(body)),"other")
            self.assertEqual(d.classify(json.loads(entry(msg,_TRANSPORT="kernel"))),key)
        body=entry("PRIVATE",_SYSTEMD_USER_UNIT="pipewire.service")*3
        with patch.object(d,"output",return_value=body):
            _,rows,_=d.journal("user",NOW)
        self.assertEqual(rows[0]["level"],"review")
        self.assertNotIn("PRIVATE",json.dumps(rows))

    def test_empty_and_partial(self):
        with patch.object(d,"output",side_effect=[b"",entry()]):
            self.assertEqual(d.journal("user",NOW)[1:],([],True))
        with patch.object(d,"output",return_value=b""):
            with self.assertRaises(ValueError):d.journal("system",NOW)
        with patch.object(d,"output",return_value=entry()*(d.LIMIT+1)):
            _,rows,ok=d.journal("system",NOW)
        self.assertFalse(ok)
        self.assertEqual(rows[0]["count"],d.LIMIT)
        with patch.object(d,"output",return_value=entry(None)):
            self.assertFalse(d.journal("user",NOW)[2])

    def test_timeout_or_malformed_does_not_stop_other_probes(self):
        for error in (subprocess.TimeoutExpired("journal",4),PermissionError(),ValueError()):
            with patch.object(d,"output",side_effect=error):
                data=d.scan(Path.home(),NOW)
            self.assertEqual(set(data["gaps"]),{"user","system","userUnits","systemUnits","native"})
            self.assertTrue(any("RAM" in t for t in data["readings"]))

    def test_portal_followup_and_untrusted_names(self):
        units=b'[{"unit":"xdg-desktop-portal-gtk.service","active":"failed"},{"unit":"PRIVATE","active":"failed"}]'
        with patch.object(d,"output",side_effect=[units,entry("cannot open display PRIVATE")]):
            _,items,ok=d.units("user")
        self.assertTrue(ok)
        self.assertIn("display connection failure",items[0]["detail"])
        self.assertNotIn("PRIVATE",str(items))

    def test_package_history_must_match_installed(self):
        with tempfile.NamedTemporaryFile() as log:
            log.write(b'[2026-12-27T12:18:54-0500] [ALPM] upgraded pacific-native (0.4.0-93.3 -> 0.4.0-94.3)\n')
            log.flush()
            meta=os.fstat(log.fileno())
            with patch.object(os,"fstat",return_value=os.stat_result((*meta[:4],0,*meta[5:]))):
                self.assertIn('0.4.0-93.3',d.package_history("0.4.0-94.3",log.name))
                self.assertFalse(d.package_history("0.4.0-95",log.name))

class Reporting(unittest.TestCase):
    def setUp(self):
        self.s=h.initial()
        self.s.update(diagnostics=sample(),reports=dict(known=True,latest=0,cards=[]),lastModel=h.compute.LARGE)
        self.issue=d.card("system.oom","urgent","Kernel kills","one","Check RAM.")

    def test_rechecks_unknown_does_not_clear(self):
        s=self.s
        def check(result):return d.follow(s,result,NOW,h.event)
        self.assertEqual(check(sample(self.issue)),"urgent")
        self.assertFalse(check(sample(self.issue)))
        self.assertFalse(check(sample(gaps=["system"])))
        self.assertIn("system.oom",s["tracking"])
        self.assertFalse(check(sample(self.issue)))
        self.assertEqual(len(s["events"]),1)
        self.assertFalse(check(sample()))
        self.assertIn("No longer observed",s["events"][0]["text"])
        self.assertEqual(check(sample(self.issue)),"urgent")

    def test_model_can_only_select_evidence_and_cannot_demote_urgent(self):
        s=self.s
        s["diagnostics"]=sample(self.issue)
        s["checks"]=[dict(title="Packages",status="changed",priority="review",detail="PRIVATE PACKAGE")]
        s["notes"]=[dict(text="PRIVATE NOTE",at=NOW)]
        s["stories"]=[dict(text="PRIVATE STORY",at=NOW)]
        s["journal"]=[dict(kind="report",at=NOW-1,sections=[dict(title="Sign-in evidence",text="PRIVATE SOURCE")])]
        with patch.object(h.compute,"generate",return_value='{"lead":"system.oom","context":"control","follow":"system.oom"}') as ask:
            r.compose(s,NOW)
        self.assertNotIn("PRIVATE",str(ask.call_args.args[1:]))
        self.assertEqual(s["journal"][0]["by"],"Gemma 4 26B")
        for invalid in ('{"lead":"control","context":"security","follow":"control"}','{"lead":"system.oom","context":"control","follow":"system.oom","extra":"INJECTED"}','INJECTED',''):
            with patch.object(h.compute,"generate",return_value=invalid):r.compose(s,NOW)
            self.assertEqual(s["journal"][0]["by"],"Local rules")
            self.assertNotIn("INJECTED",str(s["journal"]))
            self.assertEqual(s["journal"][0]["title"],"Kernel kills")

    def test_story_migration_and_expiry(self):
        s=self.s
        s["journal"]=[dict(title="A story",at=NOW-1,text="Fiction",by="Storybook")]
        h.memory.age(s,NOW)
        self.assertEqual(len(s["stories"]),1)
        self.assertEqual(s["journal"],[])
        r.compose(s,NOW,False)
        self.assertNotIn("Fiction",str(s["journal"]))
        self.assertFalse(r.due(s,NOW+900))
        self.assertTrue(r.due(s,NOW+21600))
        s["diagnostics"]=sample(self.issue)
        self.assertTrue(r.due(s,NOW+900))
        h.memory.age(s,NOW+7*86400)
        self.assertEqual((s["stories"],s["journal"]),([],[]))

    def test_report_action_no_external_delivery_and_pause(self):
        with tempfile.TemporaryDirectory() as root:
            home=Path(root)
            h.os.close(h.folder(home,h.MAILBOX))
            state=h.folder(home,h.PRIVATE)
            self.s.update(local=False,alerts=False,replies=True)
            h.save(state,"state.json",self.s)
            h.os.close(state)
            def send(action,index):
                (home/h.MAILBOX/"request.json").write_text(json.dumps(dict(action=action,id=str(index))))
                return h.run(home,NOW+index)
            remote=dict(known=True,latest=NOW,cards=[dict(title="Signed in",level="urgent",detail="one",step="Review access.")])
            with (patch.object(h.diagnostics,"scan",return_value=sample(self.issue)) as scan,
                  patch.object(h.advisor.signals,"recent",return_value=remote),
                  patch.object(h.signins,"review",return_value="PRIVATE SOURCE") as evidence,
                  patch.object(h.watch,"scan",return_value=dict(checks=[],baseline={},observed={})),
                  patch.object(h.sources,"refresh") as feed,patch.object(h.advisor,"deliver") as email,
                  patch.object(h.compute,"generate") as model,patch.object(h.correspondence,"poll") as inbox):
                s=send("report",1)
                self.assertEqual(s["journal"][0]["by"],"Local rules")
                self.assertEqual(s["journal"][0]["sections"][1]["text"],"PRIVATE SOURCE")
                self.assertNotIn("PRIVATE SOURCE",str(h.answers.items(s))+str(h.advisor.cards(s)))
                self.assertEqual(h.advisor.observe(home,s,NOW+2),"signin")
                self.assertNotIn("Kernel kills",str(h.answers.items(s)))
                send("pause",3)
                paused=send("report",4)
                self.assertEqual(s["journal"],paused["journal"])
                scan.assert_called_once()
                evidence.assert_called_once_with(NOW+1)
                for mock in (feed,email,model,inbox):mock.assert_not_called()
