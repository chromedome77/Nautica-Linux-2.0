import sys,unittest,tempfile,subprocess
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.network import github_service as hub

class Repository(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home=Path(tmp.name)
        self.root=self.home/"Projects/sample"
        self.root.mkdir(parents=True)
        self.ask=hub.Controller(self.home).dispatch
        self.git("init","-qb","main")
        self.git("config","user.name","Tester")
        self.git("config","user.email","tester@invalid")
        self.item=self.root/"README"
        self.item.write_text("first")
    def git(self,*args):
        return subprocess.check_output(["/usr/bin/git","-C",str(self.root),*args],env=hub.BASE|dict(HOME=str(self.home)))
    def approve(self,r):return self.ask("approve",r["ticket"])
    def test_permissions_and_state(self):
        request=self.ask("open",str(self.root))
        key=self.approve(request)["rows"][0]["key"]
        with self.assertRaises(hub.Problem):self.ask("stage",key)
        with self.assertRaises(hub.Problem):self.approve(request)
        self.assertFalse(self.git("ls-files"))
        key=self.approve(self.ask("write",""))["rows"][0]["key"]
        self.ask("stage",key)
        first=self.ask("commit","First")
        self.item.write_text("revised")
        self.git("add","README")
        with self.assertRaises(hub.Problem):self.approve(first)
        self.approve(self.ask("commit","Reviewed"))
        self.assertEqual(self.git("show","HEAD:README"),b"revised")
        self.ask("close","")
        with self.assertRaises(hub.Problem):self.ask("changes","")
    def test_signing_and_independent_transport(self):
        self.approve(self.ask("open",str(self.root)))
        self.ask("stage",self.approve(self.ask("write",""))["rows"][0]["key"])
        self.git("config","commit.gpgsign","true")
        with self.assertRaisesRegex(hub.Problem,"Signing"):self.approve(self.ask("commit","test"))
        self.git("config","commit.gpgsign","false")
        self.approve(self.ask("commit","intended"))
        self.git("remote","add","origin","https://github.com/example/sample.git")
        remote=self.home/"remote.git"
        self.git("init","--bare","-q",str(remote))
        original=hub.output
        def local(args,**options):
            if args[0]=="/usr/bin/git" and "https://github.com/example/sample.git" in args:
                args=[str(remote) if x.startswith("https:") else x for x in args]
                args[3:3]=["-c","protocol.file.allow=always"]
            return original(args,**options)
        with patch.object(hub,"output",side_effect=local):
            self.approve(self.ask("push",""))
            self.assertEqual(self.git("--git-dir="+str(remote),"rev-parse","main"),self.git("rev-parse","HEAD"))
            self.item.write_text("second")
            self.git("commit","-qam","next")
            self.approve(self.ask("push",""))
            self.git("switch","-q","-c","saved")
            self.git("branch","-f","main","HEAD~")
            self.git("switch","-q","main")
            self.approve(self.ask("pull",""))
            self.assertEqual(self.item.read_text(),"second")

    def test_paths_and_origins(self):
        self.assertEqual(hub.github("git@github.com:owner/project.git"),"owner/project")
        for url in ("file:///tmp","https://other.invalid/a/b","https://github.com/a/../b"):
            with self.assertRaises(hub.Problem):hub.github(url)
        for folder in (self.home,self.root/".git"):
            with self.assertRaises(hub.Problem):self.ask("open",str(folder))
