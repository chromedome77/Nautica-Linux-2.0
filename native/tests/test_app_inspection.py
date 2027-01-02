import json,plistlib,shutil,sys,tempfile,unittest
from pathlib import Path
from unittest.mock import patch,Mock
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.ai import app_inspection as a,assistant_service as service,assistant_skills

class Inspection(unittest.TestCase):
    def setUp(self):
        self.home=Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.app=self.home/"Applications/Example.app/Contents"
        (self.app/"Linux").mkdir(parents=True)
        (self.app/"Info.plist").write_bytes(plistlib.dumps(dict(CFBundleExecutable="Demo",CFBundleVersion="2",CFBundleShortVersionString="1.2.3")))
        self.file=self.app/"Linux/Demo"
        shutil.copyfile("/usr/bin/true",self.file)

    def test_safe_name_and_no_launcher_or_links(self):
        self.assertIn("1.2.3",a.lookup("What framework is Example built with?",home=self.home))
        self.assertIn("1.2.3",a.lookup("Which framework does it use?",previous="Example is open",home=self.home))
        self.assertFalse(a.lookup("Tell me a joke about Example",home=self.home))
        self.assertFalse(a.lookup("../Example",home=self.home,explicit=True))
        self.file.unlink()
        self.file.symlink_to("/usr/bin/true")
        self.assertFalse(a.lookup("Example",home=self.home,explicit=True))
        self.file.unlink()
        self.file.write_text("#!/bin/sh\nexit 1")
        with patch.object(a,"output") as command:
            self.assertFalse(a.lookup("Example",home=self.home,explicit=True))
            command.assert_not_called()

    def test_matched_source_and_imports_not_just_compatibility_libraries(self):
        project=self.home/"Projects/Example"
        stage=project/"Stage/Example.app/Contents/Linux/Demo"
        stage.parent.mkdir(parents=True)
        (project/"App").mkdir()
        (project/"App/Demo.swift").write_text("import SwiftUI\nNSWindow() // PRIVATE DATA")
        stage.write_bytes(b"wrong")
        libs={"libWebKit.so","libSwiftUI.so","libcef.so"}
        with patch.object(a,"imports",return_value=(libs,"")):
            report=a.inspect("Example",self.home)
            self.assertNotIn("Chromium",report)
            self.assertNotIn("NSWindow",report)
            self.assertNotIn("SwiftUI interface",report)
        shutil.copyfile(self.file,stage)
        with patch.object(a,"imports",return_value=(libs,"6AppKit8NSWindow 7SwiftUI13NSHostingView 10PacificWeb")):
            report=a.inspect("Example",self.home)
            for word in ("Chromium","SwiftUI interface","AppKit window","NSWindow L2"):self.assertIn(word,report)
            for word in ("PRIVATE DATA",str(self.home),"WKWebView"):self.assertNotIn(word,report)

    def test_live_chat_routes_and_isolation(self):
        ctrl=service.Controller(Mock(),Mock())
        ctrl.studio.cancelled=set()
        ctrl.studio.hold.return_value="mock"
        ctrl.facts=lambda:"test facts"
        ctrl.memories=lambda text:[]
        ctrl.studio.get.return_value=("reply","body",[])
        base=dict(task="chat",model="lmstudio",text="Why is Example using this framework?",id=2,session=4,keep=False,facts=True,options=dict(mode="normal",charts="off"))
        def send(**changes):
            ctrl.last=-1
            return json.loads(ctrl.handle(json.dumps(base|changes),lambda:False))
        with patch.object(a,"lookup",return_value="Inspected locally") as inspect,patch.object(service.ai_bridge,"complete",return_value="OK") as model:
            send()
            prompt=model.call_args.args[1][0]["content"]
            for name in ("soul","app-inspection","troubleshooting"):self.assertIn(assistant_skills.load(name),prompt)
            self.assertIn("Inspected locally",prompt)
            inspect.reset_mock()
            send(facts=False)
            send(options=dict(mode="normal",charts="off",private=True))
            inspect.assert_not_called()
            model.reset_mock()
            result=send(task="inspect",options={},text="Example",model="none",facts=False)
            self.assertEqual(result["text"],"Inspected locally")
            model.assert_not_called()

    def test_storage_names_and_scope(self):
        from host.ai.computer_facts import storage_breakdown
        (self.home/"Downloads").mkdir()
        (self.home/"Downloads/private-name").write_text("private contents")
        (self.home/"Videos").symlink_to(self.home/"Downloads")
        report=storage_breakdown("What is taking up so much space?",self.home)
        self.assertIn("Downloads",report)
        self.assertNotIn("Videos",report)
        self.assertNotIn("private",report)
        self.assertEqual(storage_breakdown("What is Tern?",self.home),"")

    def test_partial_folder_sizes_survive_timeouts(self):
        from host.ai import computer_facts as facts
        for folder in ("Projects","Pictures"):(self.home/folder).mkdir()
        def slow(*args,**kw):
            self.assertFalse(kw["check"])
            self.assertLessEqual(kw["timeout"],12)
            if args[-1].endswith("Projects"):raise facts.subprocess.TimeoutExpired("du",12)
            return "2000000000\tprivate location\n"
        with patch.object(facts,"run",side_effect=slow):
            result=facts.storage_breakdown("Disk usage?",self.home)
            self.assertIn("Pictures 2.00 GB",result)
            self.assertNotIn("Projects",result)
            self.assertNotIn("private",result)
