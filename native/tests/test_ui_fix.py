"""Image review uses only the exact previews the person chose. No online calls."""
import json
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.ai import assistant_service as service, ai_studio


class Selection(unittest.TestCase):
    def setUp(self):
        self.studio=ai_studio.Studio(None)
        self.client=service.Controller(studio=self.studio)
        self.refs=["a"*24,"b"*24]
        self.studio.pictures={self.refs[0]:[b"before"],self.refs[1]:[b"after"]}

    def send(self,**changes):
        request=dict(task="uiFix",text="Move the action",uiRefs=self.refs,model="codex",facts=False,keep=False,id=14,session=9)
        request.update(changes)
        return json.loads(self.client.handle(json.dumps(request).encode(),lambda:False))

    @patch.object(service,"ask_online",return_value='{"answer":"Review"}')
    def test_pair_and_followup(self,online):
        for refs in (self.refs[:1],self.refs,self.refs):
            self.assertEqual(self.send(uiRefs=refs)["error"],"")
            self.assertEqual(online.call_args.args[0],"codex")
            self.assertEqual(online.call_args.kwargs["pictures"],(b"before",b"after")[:len(refs)])
        self.assertFalse(self.client.history)
        self.assertEqual(self.studio.take_images(self.refs[0]),[b"before"])
        self.assertTrue(self.send()["error"])
        self.assertEqual(online.call_count,3)

    @patch.object(service,"ask_online")
    def test_rejects_unreviewed_or_cancelled(self,online):
        for change in (dict(model="claude"),dict(facts=True),dict(keep=True),dict(uiRefs=[]),dict(uiRefs=["/tmp/other"]),dict(uiRefs=["c"*24])):
            self.assertTrue(self.send(**change)["error"])
        self.studio.cancelled.add(14)
        self.assertTrue(self.send()["error"])
        online.assert_not_called()
