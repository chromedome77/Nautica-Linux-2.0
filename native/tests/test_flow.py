import json,sys,unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.desktop.flow import Runner,parse

class Flow(unittest.TestCase):
    def setUp(self):
        self.calls=[];self.reports=[]
        self.runner=Runner(self,"test",self.reports.append)
    def call(self,op,options):
        self.calls.append((op,options))
        self.assertEqual(options["target"],"test")
        if op=="windows":return [{"text":json.dumps({"windows":[{"title":"Finder","active":True}]})}]
        self.assertFalse(options["look"])
        return [{"text":"ok"}]
    def test_decision(self):
        self.runner.run(parse('''if active Finder { if not window Missing {repeat 3 { key Right }}
            else {key Escape} } else { windows }
            infer "Is the viewer open?" window Preview
            expect active finder
            type "braces { ; }"'''))
        self.assertEqual([c[0] for c in self.calls],["windows"]*2+["key"]*3+["windows"]*2+["type"])
        self.assertFalse(self.reports[0]["supported"])
        self.assertEqual(self.calls[-1][1]["text"],"braces { ; }")
    def test_fail_stop(self):
        for script in ('click 2 2; if window test { nope }','go "missing','repeat 51 { windows }','wait; else {wait}',"run command","if window a { wait","key }"):
            with self.assertRaises(ValueError):self.runner.run(parse(script))
        self.assertFalse(self.calls)
        with self.assertRaises(ValueError):self.runner.run(parse("expect window missing; key Escape"))
        self.assertEqual(len(self.calls),1)
    def test_timeout(self):
        with self.assertRaisesRegex(ValueError,"await failed"):self.runner.run(parse("await 1 not active Finder; key Down"))
        self.assertTrue(all(op=="windows" for op,_ in self.calls))
    def test_denial(self):
        class Locked:
            def call(_,op,args):
                self.assertEqual(args["target"],"live")
                raise PermissionError
        with self.assertRaises(PermissionError):Runner(Locked(),"live",print).run(parse("key a"))
