from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

HERE=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(HERE))
import naut
from host.ai import assistant_service as assistant
from host.ai import pending_work as p


class Work(unittest.TestCase):
    def setUp(self):
        self.home=Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(patch.dict(os.environ,HOME=str(self.home)))
        self.store=assistant.Controller(object())

    def request(self,action="list",**fields):
        body=dict(action=action,kind="",text="",number=0,revision=0,completed=False)
        body.update(fields)
        return dict(task="work",text=json.dumps(body),id=4,session=0,model="none",keep=False,facts=False)

    def send(self,packet,controller=None):
        return json.loads((controller or self.store).handle(json.dumps(packet),lambda:False))

    def cli(self,*args):
        return json.loads(subprocess.check_output([sys.executable,"-IB",HERE/"start.py","work","--json",*args]))

    def test_shared_history(self):
        n=self.cli("--by","Codex","add","audit","Check order","--note","Mixed apps")
        row=self.send(self.request())["work"][0]
        self.assertEqual((row["origin"],row["note"],row["revision"]),("Codex","Mixed apps",1))
        self.cli("--by","Claude","block",str(n),"Need a second monitor","--revision","1")
        stale=self.send(self.request("done",number=n,revision=1,text="passed"))
        self.assertIn("changed",stale["error"])
        self.assertEqual(self.cli()[0]["status"],"blocked")
        done=self.send(self.request("done",number=n,revision=2,text="Passed on both outputs"))
        self.assertEqual(done["work"][0]["author"],"Nautica AI")
        self.assertEqual(self.cli(),[])
        self.assertEqual(len(self.cli("list","--completed")),1)
        self.assertRaises(p.Problem,p.work,"update",number=n,revision=3,note="test")
        self.cli("--by","Claude","reopen",str(n),"New evidence","--revision","3")
        self.assertEqual([e["status"] for e in self.cli("history",str(n))],["pending","blocked","done","pending"])
        self.assertEqual(self.cli()[0]["id"],n)

    def test_bounds_and_privacy(self):
        for kind,title in [("bad","item"),("audit",""),("patch","x"*241),("fix","two\nlines"),("fix","token: example")]:
            self.assertTrue(self.send(self.request("add",kind=kind,text=title))["error"])
        self.assertEqual(p.work()["total"],0)
        self.assertRaises(p.Problem,p.work,"done",number=9,revision=1,note="missing")
        self.send(self.request("add",kind="patch",text="Review package"))
        self.assertTrue(self.send(self.request("add",kind="fix",text="review   package"))["error"])
        for version,note in [(1,""),(0,"evidence"),(1,3)]:
            self.assertTrue(self.send(self.request("done",number=1,revision=version,text=note))["error"])
        self.assertEqual(p.work()["work"][0]["revision"],1)
        db=self.home/".local/state/pacific-native/work.sqlite3"
        self.assertEqual(db.stat().st_mode & 0o777,0o600)
        db.rename(self.home/"original")
        db.symlink_to(self.home/"original")
        self.assertRaises(OSError,p.work)

    def test_concurrent_and_paging(self):
        def add(i):
            return p.work("add",kind="handoff",text=f"Test {i}")["changed"]
        with ThreadPoolExecutor(max_workers=5) as pool:
            ids=set(pool.map(add,range(28)))
        self.assertEqual(len(ids),28)
        first=p.work()
        self.assertTrue(first["more"])
        self.assertEqual({r["id"] for r in first["work"]+p.work(page=1)["work"]},ids)
        self.assertEqual(len(self.cli()),28)

    def test_no_work_on_public_bridge_or_chat_channel(self):
        request=self.request("add",kind="handoff",text="review branch")
        with patch.object(assistant,"api") as model,patch.object(assistant,"ask_online") as online:
            self.assertRaises(ValueError,self.send,request,assistant.Controller())
            for changes in [{"model":"claude"},{"facts":True},{"keep":True}]:
                self.assertRaises(ValueError,self.send,request|changes)
            self.assertTrue(self.send(self.request("list",author="Claude"))["error"])
            self.assertTrue(self.send(self.request("install"))["error"])
            self.assertEqual(self.send(request)["total"],1)
            self.assertFalse(self.store.history)
            model.assert_not_called()
            online.assert_not_called()

    def test_all_chats_know_how_to_use_work_without_private_records(self):
        p.work("add",text="PRIVATE WORK ITEM",kind="fix")
        for name in ("claude","codex",*assistant.MODELS,"lmstudio","workflow"):
            for facts in (True,False):
                ctrl=assistant.Controller(object())
                ctrl.facts=lambda:"test"
                ctrl.memories=lambda _: []
                response=dict(model=name,done=True,message=dict(role="assistant",content="OK"))
                with patch.object(assistant,"api",return_value=response) as local,patch.object(assistant,"local_weights",return_value=True), \
                        patch.object(assistant,"program",return_value="mock"),patch.object(assistant,"reachable",return_value={name}), \
                        patch.object(assistant,"ask_online",return_value="OK") as online,patch.object(assistant.ai_bridge,"complete",return_value="OK") as bridge:
                    result=self.send(self.request()|dict(model=name,task="chat",facts=facts,text="What is pending?"),ctrl)
                    self.assertEqual(result["text"],"OK")
                    packet=str([call.call_args for call in (local,online,bridge)])
                    self.assertIn("Pending Work",packet)
                    self.assertNotIn("PRIVATE WORK ITEM",packet)
