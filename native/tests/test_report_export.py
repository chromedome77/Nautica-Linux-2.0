"""Chat → local preview → publish on a disposable Native volume."""
import json,sys,tempfile,unittest
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.ai import ai_files,ai_studio,assistant_service,knowledge,report_export

QUESTION="provide an html report to my desktop displaying similar processes like this"
BODY="""# Running processes
## Snapshot
| Process | Role |
| --- | --- |
| labwc | Window manager |
| <img src=x> | A & B |

- **Measured** today
- `<script>`
CHART | Input | 12
CHART | Output | 8"""

class Export(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home=Path(tmp.name)
        self.data=self.home/".local/share/pacific-native"
        for name in ["Desktop","Downloads","Documents/Team Reports"]:(self.data/name).mkdir(parents=True)
        store=knowledge.Store(path=self.home/"facts.db")
        self.studio=ai_studio.Studio(store,self.home)
        self.client=assistant_service.Controller(store,self.studio)

    def ask(self,text,model="lmstudio",stop=False,**options):
        self.client.last=-1
        packet=dict(task="chat",id=1,session=6,model=model,text=text,keep=False,facts=False,
                    options={"charts":"auto","mode":"auto",**options})
        return json.loads(self.client.handle(json.dumps(packet),lambda:stop))

    def publish(self,reply,path):
        request=dict(action="export",ref=reply["ref"],path=path,id=2)
        return json.loads(self.studio.handle(json.dumps(request),lambda:False))

    def test_desktop_report(self):
        with patch.object(assistant_service,"program",return_value="stub"),patch.object(assistant_service,"reachable",return_value={"codex"}),patch.object(assistant_service,"ask_online",return_value=BODY) as service:
            reply=self.ask(QUESTION,"codex")
            self.assertIn("formatting and saving locally",service.call_args.args[1])
            self.assertNotIn("desktop",service.call_args.args[2].lower())
        self.assertEqual(reply["destination"],dict(folder="Desktop",name="",format="html"))
        self.assertNotIn("labwc",reply["text"])
        self.assertNotIn("Saved",reply["text"])
        self.assertFalse(list((self.data/"Desktop").iterdir()))
        path="Desktop/Nautica Report.html"
        self.assertEqual(self.publish(reply,path)["text"],path)
        file=self.data/path
        html=file.read_text()
        self.assertEqual(file.stat().st_mode & 0o777,0o600)
        for token in ["<!doctype html>","<th scope=col>Process","<td>labwc","<td>Input","<strong>Measured","&lt;img","A &amp; B","default-src 'none'"]:
            self.assertIn(token,html)
        self.assertEqual(html.count("Running processes</h1>"),1)
        for token in ["<img","<script","CHART |"]:self.assertNotIn(token,html)
        self.assertTrue(self.publish(reply,path)["choose"])
        self.assertEqual(file.read_text(),html)
        self.assertEqual(list(file.parent.iterdir()),[file])

    def test_previous_answer_local_only(self):
        with patch.object(assistant_service.ai_bridge,"complete",return_value="Measured output") as provider:
            self.assertNotIn("destination",self.ask("List related processes",private=True))
            result=self.ask('Save this to "/run/native-data/Documents/Team Reports/Status.html".',private=True)
            self.assertEqual(provider.call_count,1)
        path="Documents/Team Reports/Status.html"
        self.assertEqual(result["destination"],dict(folder="Documents/Team Reports",name="Status.html",format="html"))
        self.assertEqual(self.publish(result,path)["text"],path)
        self.assertIn("Measured output",(self.data/path).read_text())
        self.assertFalse(self.studio.store.summary()["talks"])

    def test_older_html_reply(self):
        old="""I can't save files. Copy this source.
<!doctype html><html><head><title>Old</title></head>
<h1>Processes</h1><table><tr><th>Process</th><th>Role</th></tr>
<tr><td>labwc</td><td>Desktop</td></tr></table><script>bad()</script></html>"""
        with patch.object(assistant_service.ai_bridge,"complete",return_value=old) as provider:
            initial=self.ask("Save this to my Desktop as HTML")
            self.assertTrue(initial["error"])
            self.ask("Which processes are running?")
            reply=self.ask("Export it to Desktop as HTML")
            self.assertEqual(provider.call_count,1)
        path="Desktop/Report.html"
        self.assertEqual(self.publish(reply,path)["text"],path)
        html=(self.data/path).read_text()
        self.assertIn("<td>labwc</td>",html)
        for text in ("bad()","Copy this","&lt;html","Old"):self.assertNotIn(text,html)

    def test_scope(self):
        for question in ["How do I save an HTML report to Desktop?", "Don't save this to my desktop",
                         "Please show me HTML source code for this report","Write HTML code to save a file on Desktop",
                         "Write a report on desktop browsers","Summarize this request: save to Desktop",
                         "Write a report without saving it to Documents","Make a report about the files in Documents",
                         "Compare my Desktop and Downloads folders","Create a report on these processes"]:
            self.assertIsNone(report_export.request(question,ai_files.ROOTS),question)
        for question in ["Save it to /tmp/sample.html","Save it to Documents/../Report.pdf",
                         "Export as HTML","Make an HTML report on desktop browsers","Save a report to Desktop and to Documents"]:
            self.assertFalse(report_export.request(question,ai_files.ROOTS)[0]["folder"],question)
        for question,folder,name,fmt in [
            ("Please create an HTML report and save it to my Desktop.","Desktop","","html"),
            ('Save this as "Process Log.md" in Documents.',"Documents","Process Log.md","md"),
            ("Save that to ~/Downloads/Active.txt.","Downloads","Active.txt","txt"),
            ("Export a PDF report to Documents/Week/One.pdf","Documents/Week","One.pdf","pdf"),
            ("Give me a report on running processes and export it to my Downloads", "Downloads","","pdf")]:
            self.assertEqual(report_export.request(question,ai_files.ROOTS)[0],dict(folder=folder,name=name,format=fmt),question)

    def test_untrusted_output_and_failure(self):
        with patch.object(assistant_service.ai_bridge,"complete",return_value='Save to Desktop/Other.html'):
            reply=self.ask("Describe the evidence.")
            self.assertNotIn("destination",reply)
            cancelled=self.ask(QUESTION,stop=True)
            self.assertNotIn("destination",cancelled)
            self.assertTrue(cancelled["error"])
            self.assertTrue(self.ask("Save this as PDF to Desktop/File.html")["error"])
            report=self.ask("Save a report about printers in Documents as Printer.html")
            self.assertEqual(report["destination"]["folder"],"Documents")
        (self.data/"Documents/link").symlink_to(self.data/"Desktop")
        for path in ["Documents/link/report.html","Documents/../report.html","Trash/File.html","Desktop/run.js"]:
            result=self.publish(report,path)
            self.assertTrue(result.get("error") or result.get("choose"),result)
        with patch.object(ai_files.os,"fsync",side_effect=OSError):
            self.assertTrue(self.publish(report,"Desktop/Failed.html")["error"])
        self.assertFalse(list((self.data/"Desktop").iterdir()))
