"""No inference or network required. Exercise the boundary with synthetic responses."""
import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import assistant_service as a


class TestAssistant(unittest.TestCase):
    model="gpt-oss:20b"

    def request(self,**changes):
        fields=dict(model=self.model,task="proof",text="an exampel",id=17,session=3,facts=False,keep=False)
        fields.update(changes)
        return json.dumps(fields).encode()

    def reply(self,text):
        return dict(model=self.model,message=dict(role="assistant",content=text,thinking="private"),done=True)

    def test_local_only(self):
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder)
            path=root/"manifests/registry.ollama.ai/library/gpt-oss/20b"
            path.parent.mkdir(parents=True)
            blob=root/"blobs"/("sha256-"+"a"*64)
            blob.parent.mkdir()
            blob.write_bytes(b"weights")
            path.write_text(json.dumps(dict(layers=[dict(mediaType="application/vnd.ollama.image.model",
                digest="sha256:"+"a"*64,size=7)])))
            entry=dict(name=self.model,digest=hashlib.sha256(path.read_bytes()).hexdigest())
            tags=dict(models=[entry])
            self.assertTrue(a.local_weights(self.model,tags,root))
            entry["remote_host"]="cloud"
            self.assertFalse(a.local_weights(self.model,tags,root))
            del entry["remote_host"]
            blob.unlink()
            self.assertFalse(a.local_weights(self.model,tags,root))
            self.assertFalse(a.local_weights("gpt-oss:20b-cloud",tags,root))

    def test_reject_bad_requests(self):
        with patch.object(a,"api") as api:
            for fields in [dict(url="example"),dict(model="other"),dict(model="../../a"),
                           dict(task="run"),dict(text="a"*3501),dict(text="\0"),dict(id=True)]:
                with self.assertRaises(ValueError):
                    a.Controller().handle(self.request(**fields),lambda:False)
            api.assert_not_called()

    def test_no_text_until_verified(self):
        with patch.object(a,"api",return_value={"models":[]}) as api:
            result=json.loads(a.Controller().handle(self.request(),lambda:False))
            self.assertTrue(result["error"])
            api.assert_called_once_with()

    def test_separate_editor_and_chat(self):
        ctrl=a.Controller()
        with patch.object(a,"local_weights",return_value=True),patch.object(a,"api",side_effect=[
                {},self.reply("answer"),{},self.reply("an example"),{},self.reply("another answer")]) as api:
            for i,task in enumerate(["chat","proof","chat"]):
                ctrl.last=-1
                result=json.loads(ctrl.handle(self.request(task=task,text="sample"+str(i)),lambda:False))
                self.assertEqual(result["id"],17)
                self.assertFalse(result["error"])
                self.assertNotIn("private",result["text"])
            proof=api.call_args_list[3].args[0]
            chat=api.call_args_list[5].args[0]
            self.assertNotIn("sample0",str(proof))
            self.assertNotIn("sample1",str(chat))
            self.assertIn("sample0",str(chat))
            self.assertNotIn("tools",proof)
            self.assertEqual(proof["options"]["num_ctx"],8192)

    def test_malformed_tool_and_error(self):
        for response in (dict(self.reply("partial"),done_reason="length"),self.reply(""),self.reply("a"*16385),
                         dict(self.reply("answer"),message=dict(content="ok",role="assistant",tool_calls=["op"]))):
            with patch.object(a,"local_weights",return_value=True),patch.object(a,"api",side_effect=[{},response]):
                result=json.loads(a.Controller().handle(self.request(),lambda:False))
                self.assertTrue(result["error"])
                self.assertFalse(result["text"])

    def test_fixed_priority_only(self):
        for output,expected in [({"priority":"security"},"security"),({"priority":"run"},"unavailable"),
                                ({"priority":"native","extra":"secret"},"unavailable")]:
            with patch.object(a,"local_weights",return_value=True),patch.object(a,"api",side_effect=[{},self.reply(json.dumps(output))]):
                self.assertEqual(a.patch_priority(dict(total=3),self.model),expected)
        with patch.object(a,"api",side_effect=OSError):
            self.assertEqual(a.patch_priority(dict(total=3),self.model),"unavailable")

    def test_v2_inventory_and_runner_manifest(self):
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder)
            path=root/"manifests-v2/ollama.com/library/qwen3.5/2b"
            path.parent.mkdir(parents=True)
            blobs=root/"blobs"
            blobs.mkdir()
            def add(data):
                key=hashlib.sha256(data).hexdigest()
                (blobs/("sha256-"+key)).write_bytes(data)
                return key
            weights=add(b"weights")
            runner=add(json.dumps(dict(layers=[dict(mediaType="application/vnd.ollama.image.model",
                digest="sha256:"+weights,size=7)])).encode())
            index=add(json.dumps(dict(manifests=[dict(digest="sha256:"+runner)])).encode())
            path.symlink_to("../../../../blobs/sha256-"+index)
            self.assertEqual(list(a.installed_models(root)),["qwen3.5:2b"])
            tags=dict(models=[dict(name="qwen3.5:2b",digest=runner)])
            self.assertTrue(a.local_weights("qwen3.5:2b",tags,root))
            (blobs/("sha256-"+runner)).write_bytes(b"invalid")
            self.assertEqual(list(a.installed_models(root)),[])
            path.unlink()
            path.symlink_to("/unrelated/blobs/sha256-"+index)
            self.assertFalse(a.local_weights("qwen3.5:2b",tags,root))
