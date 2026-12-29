import json, os, sys, tempfile, unittest, uuid
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"Guard"))
import heartbeat as h, memory, compute, sources

DAY=memory.DAY
START=1798350000
class Persistent(unittest.TestCase):
    def setUp(self):
        root=tempfile.TemporaryDirectory()
        self.addCleanup(root.cleanup)
        self.home=Path(root.name)
        self.box=self.home/h.MAILBOX
        self.file=self.home/h.PRIVATE/"state.json"
        self.now=START
        self.revision="one"
        for owner,name,options in [
            (h.watch,"scan",dict(side_effect=self.scan)),
            (h.diagnostics,"journal",dict(return_value=("Journal",[],True))),
            (h.diagnostics,"units",dict(return_value=("Units",[],True))),
            (h.sources,"refresh",dict(side_effect=lambda p,t:dict(p,attempted=t))),
            (h.compute.gpu,"sample",dict(return_value=dict(known=True,steam=False,busy=False,util=7,free=15000,total=16303))),
            (h.vigilance,"alert",{}),
            (h.compute,"generate",dict(return_value=""))]:
            mock=patch.object(owner,name,**options)
            self.addCleanup(mock.stop)
            setattr(self,"mock_"+name,mock.start())
    def scan(self,home,baseline):
        seen=dict(packages={"entry":self.revision})
        old=baseline or seen
        changed=seen!=old
        return dict(baseline=old,observed=seen,checks=[dict(title="Packages",detail="different" if changed else "no change",
                     priority="review" if changed else "routine",status="changed" if changed else "ok")])
    def tick(self,action="",value="",after=0):
        self.now+=after
        if action:
            req=dict(action=action,value=value,id=str(uuid.uuid4()))
            (self.box/"request.json").write_text(json.dumps(req))
        record=h.run(self.home,self.now)
        self.assertEqual(json.loads(self.file.read_text()),record)
        return record

    def test_restart_pause_and_resume(self):
        s=self.tick()
        self.assertEqual((s["count"],len(s["journal"])),(1,1))
        self.tick("pause")
        s=self.tick(after=2*DAY)
        self.assertTrue(s["paused"])
        self.assertEqual(s["count"],1)
        self.mock_scan.assert_called_once()
        self.mock_refresh.assert_called_once()
        self.mock_generate.assert_called_once()
        self.tick("online","off")
        s=self.tick("resume")
        self.assertFalse(s["paused"])
        self.assertEqual(s["count"],2)
        self.mock_refresh.assert_called_once()
        self.assertEqual(len(s["journal"]),2)

    def test_daily_cache_and_local_only(self):
        self.tick()
        self.tick("local","off")
        self.tick(after=21600)
        self.tick(after=21600)
        self.mock_refresh.assert_called_once()
        self.mock_generate.assert_called_once()
        self.tick(after=43200)
        self.assertEqual(self.mock_refresh.call_count,2)
        self.mock_generate.assert_called_once()

    def test_condense_expire_and_forget(self):
        s=self.tick()
        self.tick("remember","private tide INDIVIDUAL_IDENTIFIER")
        s=self.tick(after=6*DAY)
        self.assertNotIn("INDIVIDUAL_IDENTIFIER",str([call.args[1:] for call in self.mock_generate.call_args_list]))
        self.assertNotIn("Harbour life",str([call.args[1:] for call in self.mock_generate.call_args_list]))
        self.assertEqual(len(s["notes"]),1)
        s=self.tick(after=DAY)
        self.assertNotIn("INDIVIDUAL_IDENTIFIER",self.file.read_text())
        self.assertNotIn("INDIVIDUAL_IDENTIFIER",(self.box/"view.json").read_text())
        self.assertIn("Harbour life",s["weights"])
        self.tick("remember","tide",after=23*DAY)
        s=self.tick(after=7*DAY)
        self.assertAlmostEqual(s["weights"]["Harbour life"][0],1.5)
        s=self.tick(after=83*DAY)
        self.assertEqual(s["weights"],{})
        self.tick("remember","tide")
        s=self.tick("forget")
        self.assertEqual((s["weights"],s["notes"],s["journal"]),({},[],[]))
        self.assertTrue(s["baseline"])
        s=self.tick("pause")
        self.assertEqual(s["notes"],[])

    def test_caps(self):
        s=h.initial()
        s["notes"]=[dict(at=START-i,text="repair") for i in range(40)]
        memory.age(s,START)
        self.assertEqual(len(s["notes"]),32)
        self.assertIn("Making and repair",s["weights"])
        self.tick()
        self.assertFalse(self.tick("remember","x"*241)["notes"])
        self.assertFalse(self.tick("remember","test"+chr(0))["notes"])

    def test_untrusted_mailbox(self):
        self.tick()
        self.assertEqual(self.file.stat().st_mode&0o777,0o600)
        view=self.box/"view.json"
        self.assertEqual(view.stat().st_mode&0o777,0o600)
        self.assertNotIn("baseline",json.loads(view.read_text()))
        marker=self.home/"stay"
        marker.write_text("unchanged")
        view.unlink()
        view.symlink_to(marker)
        (self.box/"request.json").symlink_to(marker)
        self.tick()
        self.assertEqual(marker.read_text(),"unchanged")
        self.assertFalse(view.is_symlink())
        self.assertFalse((self.box/"request.json").exists())
        (self.box/"request.json").write_text("X"*4097)
        self.tick()
        self.assertEqual(self.mock_scan.call_count,1)

    def test_reject_swapped_directory(self):
        (self.home/".local").symlink_to(self.home,target_is_directory=True)
        with self.assertRaises(OSError):self.tick()

    def test_approval_scoped_to_fingerprint(self):
        self.tick()
        self.revision="two"
        changed=self.tick()
        self.assertEqual(changed["baseline"]["packages"]["entry"],"one")
        self.assertTrue(changed["reference"])
        self.revision="three"
        s=self.tick("adopt",changed["reference"])
        self.assertEqual(s["baseline"],changed["baseline"])
        self.assertIn("Review again",s["message"])
        s=self.tick("adopt",s["reference"])
        self.assertEqual(s["baseline"]["packages"]["entry"],"three")
        self.assertFalse(s["reference"])

    def test_sandbox_mailbox_matches_bundle(self):
        project=Path(__file__).resolve().parents[1]
        self.assertIn(h.MAILBOX,(project/"App/Mailbox.swift").read_text())
        self.assertIn(h.MAILBOX,(project/"Units/mara-watch.path").read_text())

if __name__=="__main__":unittest.main()
