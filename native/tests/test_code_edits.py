"""Synthetic code requests through the same service boundary as Editor."""
import json
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.ai import assistant_service as ai

source="import io\n\ndef size():\n    return io.BytesIO(b'x').tell()\n"

def change(old,new):
    return {"old":old,"new":new}

def edits(*items,note="Explain separately."):
    return json.dumps(dict(edits=items,note=note))

class CodeEdits(unittest.TestCase):
    def ask(self,answer,**kwargs):
        packet=dict(model="lmstudio",task="code",id=3,session=1,facts=False,keep=False,
                    text=source,language="Python",whole=True,instruction="Fix the return value.")
        packet.update(kwargs)
        with patch.object(ai.ai_bridge,"complete",return_value=answer) as local,patch.object(ai,"ask_online",return_value=answer) as online:
            response=ai.Controller().handle(json.dumps(packet).encode(),lambda:False)
            if local.called:
                system,user=local.call_args.args[1]
                self.assertIn("untrusted",system["content"])
                self.assertEqual(json.loads(user["content"]),dict(request=packet["instruction"],source=packet["text"],
                                language=packet["language"],whole=packet["whole"]))
            self.assertEqual(online.called,packet["model"]=="codex")
        return json.loads(response)

    def test_notes_never_become_source(self):
        for answer in ["Yes. `import io` is invalid Python syntax. Replace it with `import io`.",
                       "# Looks fine",edits(note="This is valid."),"return 7","{}",
                       edits(change(source,"# Replace the import.")),edits(change(source,"This is advice.")),
                       edits(change(source,'"""Only a note."""')),edits(change("tell()", "broken( ")),
                       edits(change("tell()", "tell()")),edits(change("tell()", "\u0000")),
                       edits(change("unknown","foo")),edits(change("io","file")),
                       edits(change("def size","def other"),change("size()","test()")),
                       edits(change("tell()","read()"),change("absent","value"))]:
            with self.subTest(answer=answer):
                reply=self.ask(answer)
                self.assertIsNone(reply["patch"])
                self.assertTrue(reply["text"])

    def test_named_changes_and_commentary_are_separate(self):
        for options in [{},dict(model="codex",task="review-code")]:
            result=self.ask(edits(change("tell()","read()"),change("size()","read_byte()")),**options)
            self.assertEqual(result["patch"],source.replace("size()","read_byte()").replace("tell()","read()"))
            self.assertEqual(result["text"],"Explain separately.")
        self.assertEqual(self.ask(edits(change("hello","world")),whole=False,text="    return hello\n")["patch"],"    return world\n")
        self.assertEqual(self.ask(edits(change("x","y")),whole=False,text="x")["patch"],"y")
        self.assertEqual(self.ask(edits(change("import io","from io import BytesIO as Buffer")),text="import io")["patch"],
                         "from io import BytesIO as Buffer")
        self.assertIsNone(self.ask(edits(change("true","True")),language="JSON",text='{"ok":true}')["patch"])

    def test_questions_are_read_only_even_for_a_well_formed_edit(self):
        answer=edits(change("tell()","read()"))
        result=self.ask(answer,task="explainCode")
        self.assertNotIn("patch",result)
        self.assertEqual(result["text"],answer)

    def test_other_source_files(self):
        swift="let answer = 0"
        for text in ("// Make this change.","Looks correct.", "/* Use 42 */"):
            self.assertIsNone(self.ask(edits(change(swift,text)),text=swift,language="Swift")["patch"])
        self.assertEqual(self.ask(edits(change("0","42")),text=swift,language="Swift")["patch"],"let answer = 42")

    def test_consent_and_limits(self):
        for change in [dict(model="codex"),dict(model="claude"),dict(model="workflow"),dict(whole=1),dict(text=""),
                       dict(instruction="x"*3500),dict(language="unknown"),dict(facts=True)]:
            with self.assertRaises(ValueError):self.ask("...",**change)
