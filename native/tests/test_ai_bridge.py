import sys,json,tempfile,unittest
from unittest.mock import patch,Mock
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.ai import ai_endpoint as bridge
from host.ai import assistant_service as ai

class Connections(unittest.TestCase):
    def ask(self,model="lmstudio",task="test"):
        packet=dict(model=model,task=task,text="document body",id=1,session=1,facts=True,keep=True)
        return json.loads(ai.Controller().handle(json.dumps(packet),lambda:False))

    def test_test_only_sends_sample(self):
        with patch.object(bridge,"complete",return_value="Ready") as send:
            self.assertEqual(self.ask()["text"],"Ready")
            self.assertNotIn("document body",str(send.call_args))
            self.assertIn("Ready",str(send.call_args))
        for name in ("claude","codex"):
            with patch.object(ai,"ask_online",return_value="Ready") as online:
                self.assertEqual(self.ask(name)["by"],name)
                self.assertEqual(online.call_args.args[0],name)
                self.assertNotIn("document body",str(online.call_args))

    def test_no_relay_or_tool_calls(self):
        for error in (OSError(),ValueError(),KeyError()):
            with patch.object(bridge,"complete",side_effect=error),patch.object(ai,"ask_online") as online:
                self.assertIn("LM Studio",self.ask()["error"])
                online.assert_not_called()
        response=Mock(status=200)
        response.read.side_effect=[b'{"data":[{"id":"embed-3"},{"id":"writer"}]}',b'{"choices":[{"finish_reason":"stop","message":{"role":"assistant","content":"Ready","tool_calls":[{}]}}]}']
        with patch.object(bridge,"HTTPConnection") as http:
            http.return_value.getresponse.return_value=response
            self.assertIn("LM Studio",self.ask()["error"])
            self.assertEqual(json.loads(http.return_value.request.call_args.args[2])["model"],"writer")
            self.assertEqual(http.return_value.request.call_args.args[1],"/v1/chat/completions")
            self.assertEqual(http.call_args.args,("127.0.0.1",1234))

    def test_workflow_server(self):
        folder=self.enterContext(tempfile.TemporaryDirectory())
        config=Path(folder)/"ai.json"
        with patch.object(bridge,"CONFIG",config):
            for url in ["http://example.org/v1","file:///etc","https://person@example.org/","https://example.org?token=x"]:
                config.write_text(json.dumps(dict(base_url=url,model="chat")))
                self.assertRaises(ValueError,bridge.settings,"workflow")
            for url in ["http://127.0.0.1:8080/v1","https://example.org/v1"]:
                config.write_text(json.dumps(dict(base_url=url,model="chat")))
                self.assertEqual(bridge.settings("workflow"),(url,"chat"))

    def test_writing_is_only_the_selection(self):
        with patch.object(ai,"ask_online",return_value="Ready") as online:
            with self.assertRaises(ValueError):
                self.ask("codex","proof")
            online.assert_not_called()
            self.assertEqual(self.ask("codex","review-proof")["text"],"Ready")
            self.assertEqual(online.call_args.args[2],"document body")
