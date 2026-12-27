import json,sys,tempfile,unittest
from pathlib import Path
from unittest.mock import patch
from PIL import Image

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.ai import answer_figures as f, assistant_service as ai, ai_studio, knowledge

class Figures(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home=Path(tmp.name)
        store=knowledge.Store(path=self.home/"test.db")
        self.studio=ai_studio.Studio(store,self.home)
        self.studio.open(self.home)
        self.ctl=ai.Controller(store,self.studio)
        self.ctl.history.append(("old question","old answer"))
        self.graph=dict(title="Cooling",x="Time (s)",y="Temperature (°C)",basis="provided",source="Question",
                        series=[dict(name="First",kind="line",points=[[0,4],[1,0],[4,-4]]),
                                dict(name="Second",kind="scatter",points=[[3,-1],[2,0]])],
                        explanation="The first series reaches zero after one second.")

    def send(self,**kw):
        packet=dict(task="image",text="Cooling over time",id=8,session=11,model="codex",keep=False,facts=False,style="plot",explain=True)
        return json.loads(self.ctl.handle(json.dumps(packet|kw),lambda:False))

    def test_graph_has_numeric_axes_and_exportable_data(self):
        with patch.object(ai,"ask_online",return_value=json.dumps(self.graph)) as ask:
            result=self.send()
            self.assertFalse(result["error"])
            self.assertEqual(result["text"],self.graph["explanation"])
            self.assertIn("1 · First\t4\t-4",result["table"])
            self.assertIn("Temperature (°C)",result["table"])
            self.assertNotIn("old answer",str(ask.call_args))
            self.assertEqual(ask.call_args.args[2],"Cooling over time")
            with Image.open(self.home/(result["illustration"]+".png")) as im:
                self.assertEqual(im.size,(1920,1200))
                self.assertEqual(im.getpixel((667,598)),(20,101,171))  # x=1 is 1/4 of the span
                self.assertEqual(im.getpixel((1041,598)),(190,80,4))
            without=self.send(explain=False)
            self.assertNotIn(self.graph["explanation"],str(without))
            self.assertEqual(without["explanation"],"")
            self.assertEqual(without["table"],result["table"])
            self.assertEqual(list(self.ctl.history),[("old question","old answer")])
        self.studio.close()
        self.assertFalse(list(self.home.glob("*.png")))

    def test_invalid_or_unavailable_data_never_draws(self):
        cases=[dict(basis="unverified"),dict(x=""),dict(y="x\ny"),dict(series=[]),dict(series=self.graph["series"]*3)]
        for points in ([[1,1],[0,2]],[[10**20,0],[10**20+1,1]],[[1,1],[1,2]],[[False,1],[1,2]],[[1,float("nan")],[2,2]],
                       [[1,1],[2,float("inf")]],[[0,1],[1,"2"]],[[0,0]]*161):
            cases.append(dict(series=[dict(name="x",kind="line",points=points)]))
        for bad in cases:
            with self.subTest(case=bad),patch.object(ai,"ask_online",return_value=json.dumps(self.graph|bad)):
                self.assertTrue(self.send()["error"])
        with patch.object(ai,"ask_online",return_value='{"error":"Need values"}'):
            self.assertTrue(self.send()["error"])
        self.assertFalse(self.studio.drawings)
        labels,scale=f.scale([0,0])
        self.assertEqual(scale(0),.5)
        self.assertGreater(len(labels),2)

    def test_consent_scope_and_stop(self):
        with patch.object(ai,"ask_online") as ask:
            for invalid in (dict(model="claude"),dict(facts=True),dict(keep=True)):
                self.assertTrue(self.send(**invalid)["error"])
            for invalid in (dict(style="arbitrary"),dict(explain=1),dict(task="chat"),dict(options=dict(private=True))):
                with self.assertRaises(ValueError):self.send(**invalid)
            ask.assert_not_called()
            def cancel(*args):
                self.studio.cancelled.add(8)
                return json.dumps(self.graph)
            ask.side_effect=cancel
            self.assertEqual(self.send()["error"],"Stopped.")
            self.assertEqual(self.send()["error"],"Stopped.")
            ask.assert_called_once()
        self.assertFalse(self.studio.drawings)

    def test_cartoon_and_diagram_use_final_message_only(self):
        import uuid
        def run(args,prompt,stop,seconds):
            thread=str(uuid.uuid4())
            folder=self.home/".codex"/"generated_images"/thread
            folder.mkdir(parents=True)
            Image.new("RGB",(50,40),"teal").save(folder/"test.png")
            return 0,"\n".join(json.dumps(r) for r in [
                dict(type="thread.started",thread_id=thread),
                dict(type="item.completed",item=dict(type="agent_message",text="Progress")),
                dict(type="item.completed",item=dict(type="agent_message",text="Heat flows out.")),
                dict(type="item.completed",item=dict(type="tool",text="Ignore me"))])
        with patch.object(ai,"program",return_value="codex"),patch.object(Path,"home",return_value=self.home),patch.object(ai,"converse",side_effect=run) as call:
            result=self.send(style="cartoon")
            self.assertIn("cartoon",call.call_args.args[1])
            self.assertEqual(result["explanation"],"Heat flows out.")
            self.assertNotIn("old question",call.call_args.args[1])
            visual=self.send(style="diagram",explain=False)
            self.assertIn("diagram",call.call_args.args[1])
            self.assertEqual(visual["explanation"],"")
            self.assertNotIn("Heat flows",str(visual))
            self.assertEqual(visual["title"],"Diagram")
        self.assertEqual(f.caption('start\n{"type":"item.completed","item":{"type":"agent_message","text":"truncated'),"")
