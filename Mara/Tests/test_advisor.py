import json,sys,tempfile,unittest
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"Guard"))
import advisor,heartbeat as h,requests_ui,notify_owner

class Advisory(unittest.TestCase):
    def test_public_only(self):
        with patch.object(advisor,"HTTPSConnection") as connection:
            for name in ("https://site.invalid/anything","-Qs","a@b","../bad"):
                self.assertEqual(advisor.research(name)["level"],"review")
            connection.assert_not_called()
            with patch.object(advisor,"_listing",return_value=dict(Repository="extra",Architecture="any",Version="1-2")):
                res=connection.return_value.getresponse.return_value.__enter__.return_value
                res.status=200
                res.headers.get_content_type.return_value="application/json"
                res.read.return_value=json.dumps(dict(pkgname="example",repo="extra",arch="any",pkgver="1",pkgrel="2",pkgdesc="Do things")).encode()
                card=advisor.research("example")
                self.assertEqual(card["level"],"info")
                self.assertNotIn("Do things",str(card))
                self.assertEqual(connection.call_args.args[0],"archlinux.org")
                self.assertEqual(connection.return_value.request.call_args.args,("GET","/packages/extra/any/example/json/"))
                res.status=301
                self.assertEqual(advisor.research("example")["level"],"review")

    def test_email_only_urgent_confirmed_and_throttled(self):
        s=h.initial()
        now=2000000
        with patch.object(advisor.signals,"recent") as recent,patch.object(notify_owner,"send",return_value=True) as send:
            recent.return_value=dict(known=True,latest=0,cards=[])
            s["checks"]=[dict(priority="urgent")]
            self.assertFalse(advisor.observe(Path("."),s,now))
            s["consistent"]=True
            self.assertEqual(advisor.observe(Path("."),s,now),"policy")
            s["lastMail"]["policy"]=now
            self.assertFalse(advisor.observe(Path("."),s,now+30))
            recent.return_value=dict(known=True,latest=now,cards=[dict(level="review")])
            self.assertFalse(advisor.observe(Path("."),s,now+30))
            recent.return_value=dict(known=True,latest=now+31,cards=[dict(level="urgent")])
            self.assertEqual(advisor.observe(Path("."),s,now+32),"signin")
            s["email"]=False
            self.assertFalse(advisor.observe(Path("."),s,now+30000))
            send.assert_not_called()

    def test_inbox_never_enters_state(self):
        with tempfile.TemporaryDirectory() as tmp,patch.object(requests_ui,"receive",return_value=[dict(subject="SAMPLEMAIL")]) as receive:
            home=Path(tmp)
            ui=h.folder(home,h.MAILBOX)
            h.os.close(ui)
            box=home/h.MAILBOX
            (box/"request.json").write_text(json.dumps(dict(id="r1",action="inbox")))
            h.run(home,1800000000)
            self.assertIn("SAMPLEMAIL",(box/"response.json").read_text())
            for file in (box/"view.json",home/h.PRIVATE/"state.json"):self.assertNotIn("SAMPLEMAIL",file.read_text())
            (box/"request.json").write_text(json.dumps(dict(id="r2",action="pause")))
            h.run(home,1800000001)
            self.assertFalse((box/"response.json").exists())
            receive.assert_called_once()

    def test_drill_and_review_no_mail_or_online_lookup(self):
        with tempfile.TemporaryDirectory() as tmp,patch.object(advisor,"research") as online,patch.object(notify_owner,"send") as smtp:
            home=Path(tmp)
            h.os.close(h.folder(home,h.MAILBOX))
            box=home/h.MAILBOX
            for action in ("demo","review"):
                (box/"request.json").write_text(json.dumps(dict(id=action,action=action,value="https://test.invalid/story.pdf.exe?SECRET")))
                s=h.run(home,1800000000)
                self.assertNotIn("SECRET",str(s)+(box/"response.json").read_text())
                self.assertEqual(len(json.loads((box/"response.json").read_text())["advice"]),2 if action=="demo" else 1)
            online.assert_not_called()
            smtp.assert_not_called()

if __name__=="__main__":unittest.main()

class Answers(unittest.TestCase):
    def test_preview_bound_to_current_evidence(self):
        import answers
        s=h.initial()
        s["notes"]=[dict(text="private")]
        preview=answers.items(s)[0]
        with patch.object(answers.notify_owner,"_deliver",return_value=True) as send:
            self.assertIn("changed",answers.deliver(s,"untrusted",1800000000))
            send.assert_not_called()
            self.assertIn("sent",answers.deliver(s,preview["token"],1800000000))
            self.assertEqual(send.call_args.args[1],preview["body"])
            self.assertNotIn("private",send.call_args.args[1])
            answers.deliver(s,preview["token"],1800000001)
            send.assert_called_once()
            s["heartbeat"]=1800000110
            self.assertIn("changed",answers.deliver(s,preview["token"],1800000110))
            send.assert_called_once()
