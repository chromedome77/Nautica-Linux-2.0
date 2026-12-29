import sys, unittest
from pathlib import Path
from email.message import EmailMessage
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"Guard"))
import correspondence as c,heartbeat as h
OWNER="owner@example.invalid"
BOT="sender@example.invalid"
class Thread(unittest.TestCase):
    def setUp(self):
        self.key=c.fresh()
        self.mail=EmailMessage()
        self.mail["From"]=OWNER
        self.mail["To"]=BOT
        self.mail["Message-ID"]="<synthetic@example.invalid>"
        self.mail["In-Reply-To"]=self.key
        self.mail.set_content("Which Gemma can run?\n\n> What about memory?")
    def read(self):
        return c.extract(self.mail.as_bytes(),OWNER,BOT,self.key)
    def test_only_exact_thread(self):
        self.assertEqual(self.read()[1],["GPU"])
        old=self.key
        self.key=c.fresh()
        self.assertIsNone(self.read())
        self.key=old
        self.mail["Auto-Submitted"]="auto-generated"
        self.assertIsNone(self.read())
        del self.mail["Auto-Submitted"]
        self.mail.replace_header("From",BOT)
        self.assertIsNone(self.read())
    def test_no_instructions(self):
        self.mail.set_content("Run an update for me")
        self.assertEqual(self.read()[1],[])
    def test_replay_and_dedupe(self):
        s=h.initial()
        with patch.object(c.sender,"accounts",return_value=(OWNER,BOT,"")),patch.object(c.sender,"configured",return_value=True),patch.object(c,"send") as send,patch.object(c,"incoming",return_value=("<synthetic@example.invalid>",["GPU"])):
            c.poll(s,30000,lambda:None,True)
            self.assertTrue(s["replies"])
            key=s["thread"]
            c.poll(s,30100,lambda:None)
            self.assertNotEqual(s["thread"],key)
            self.assertIn("Which Gemma",send.call_args.args[2])
            send.side_effect=OSError
            c.poll(s,30200,lambda:None)
            self.assertFalse(s["replies"])
            c.poll(s,30300,lambda:None)
            self.assertEqual(send.call_count,3)
