import json,sys,time,unittest
from pathlib import Path
from unittest.mock import Mock,patch
from PIL import Image
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.ai import app_test as t,assistant_service as service

class Window(unittest.TestCase):
    def test_only_a_single_bounded_step(self):
        d=dict(action="click",label="Check display",observation="Ready",x=7,y=61)
        def plan(remaining=1,**extra):return t.plan(json.dumps(d|extra),(120,90),remaining)
        self.assertEqual(plan(),d)
        for bad in (dict(x=-1),dict(x=True),dict(y=90),dict(y=3.5),dict(action="run"),dict(label=""),dict(action="key"),dict(text="extra"),dict(remaining=0)):
            with self.assertRaises(ValueError):plan(**bad)
        for n in (0,4,-4,True):
            with self.assertRaises(ValueError):t.plan(json.dumps(dict(action="scroll",x=8,y=8,observation="Visible",clicks=n)),(90,90),1)

    def test_same_window_at_scale_and_origin(self):
        frame=(900,600,100,50,300,200)
        layout="native -1800 10 1800 1200\npane 7\nwindow 100 60 500 400\tweb\tTitle\n"
        self.assertEqual(t.region(7,frame,layout,"")[0],(-1580,170,560,320))
        outside=layout.replace("pane 7\n","")
        windows="3\tapp\tBrowser\tTitle\t1\t0\t..."
        self.assertEqual(t.region(-3,frame,outside,windows)[0],(-1680,130,460,320))
        for target,view in ((8,layout),(-4,outside),(-3,outside.replace("Title","Another")),(-3,layout),(7,outside)):
            with self.assertRaises((t.Stopped,ValueError)):t.region(target,frame,view,windows)

    def test_revoke_cancel_and_lost_contact(self):
        run=t.Test(Mock(),Mock(),7,Mock(),lambda:False)
        run.consent=Mock(id="abcd")
        run.consent.answer.return_value="allow"
        with patch.object(run.front,"locked",return_value=False):
            run.command("stale ready 900 600 0 0 200 200")
            self.assertRaises(t.Stopped,run.check)
            run.command("abcd ready 900 600 0 0 200 200")
            run.check()
            run.consent.answer.return_value="deny"
            self.assertRaises(t.Stopped,run.check)
            run.consent.answer.return_value="allow"
            run.command("abcd ready 900 600 1 0 200 200")
            self.assertRaises(t.Stopped,run.check)
            run.command("abcd stop")
            self.assertTrue(run.cancel)

    def test_click_needs_exact_review_then_new_picture(self):
        for changed in (True,False):
            run=t.Test(Mock(),Mock(),7,Mock(),lambda:False)
            run.expected=((10,25,400,200),(0,0,600,400,600,400))
            run.hand=Mock()
            run.consent=Mock(id="abc")
            run.position=Mock()
            seen=[]
            def notify(**kw):
                if "click" in kw:
                    self.assertEqual((kw["x"],kw["y"]),(90,105))
                    run.command("abc click 2")
                    self.assertIsNone(run.approved)
                    run.command("abc click 1")
            run.notify=notify
            before=Image.new("RGB",(200,100),"red")
            after=Image.new("RGB",(200,100),"blue")
            run.capture=Mock(side_effect=[before,after if changed else before,after])
            def ask(system,prompt,check,pictures):
                seen.append(pictures[0])
                if len(seen)==1:return json.dumps(dict(action="click",label="Select",observation="Red",x=40,y=40))
                self.assertEqual(json.loads(prompt)["completed"][0]["action"],"click")
                return json.dumps(dict(action="finish",observation="Blue",answer="Changed"))
            with patch.object(time,"sleep"):
                if changed:
                    self.assertRaises(t.Stopped,run.investigate,"Check color",ask)
                    run.hand.assert_not_called()
                else:
                    self.assertIn("Blue",run.investigate("Check color",ask))
                    run.hand.assert_called_once_with("click",x=90,y=105)
                    self.assertNotEqual(seen[0],seen[1])

    def test_chat_and_private_data_never_authorize_an_action(self):
        ctrl=service.Controller(object(),Mock(),Mock(),Mock())
        ctrl.open(Path("/tmp"))
        base=dict(task="appTest",model="codex",text="Check",id=8,session=8,keep=False,facts=False,window=1)
        with patch.object(t.Test,"run",return_value="ok") as run:
            for change in (dict(keep=True),dict(facts=True),dict(model="claude"),dict(window=True),dict(window=0)):
                self.assertTrue(json.loads(ctrl.handle(json.dumps(base|change),lambda:False))["error"])
            run.assert_not_called()
            self.assertEqual(json.loads(ctrl.handle(json.dumps(base),lambda:False))["text"],"ok")
            self.assertFalse(ctrl.history)
            self.assertIsNone(ctrl.pilot.test)
