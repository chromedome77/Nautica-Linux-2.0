import json,sys,tempfile,unittest,zipfile
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.network import github_repos as repos,github_service as service

class GitHub(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home=Path(tmp.name)
        self.c=service.Controller(self.home)
        self.ask=self.c.dispatch
        self.row=dict(id=11,full_name="team/.github",description="Sample",visibility="private",admin=True,archived=False,fork=False)
        self.rows=[self.row]
        self.writes=[]
        mock=patch.object(self.c.repos,"api",side_effect=self.api)
        self.apiMock=mock.start()
        self.addCleanup(mock.stop)

    def api(self,path,*args):
        if path==repos.CATALOG:
            self.assertIn("--paginate",args)
            return b"\n".join(json.dumps(row).encode() for row in self.rows)
        self.assertEqual(path,"repos/team/.github")
        if "--method" in args:
            self.writes.append(args)
            if "DELETE" in args:self.rows=[];return b""
            self.row["visibility"]=args[args.index("-f")+1].split("=")[1]
        return json.dumps(self.row).encode()

    def sync(self):return self.ask("cloud","")["rows"][0]["key"]
    def approve(self,r,name="team/.github"):return self.ask("approve",r["ticket"]+":"+name)

    def test_all_pages_and_untrusted_input(self):
        self.rows=[dict(self.row,id=i,full_name="team/r"+str(i),description="🛟"*160) for i in range(1,903)]
        self.rows.append(self.rows[0])
        r=self.ask("cloud","")
        keys=set()
        while True:
            self.assertLess(len(json.dumps(r,ensure_ascii=False).encode()),1024**2)
            keys.update(row["key"] for row in r["rows"])
            if not r["more"]:break
            r=self.ask("more","")
        self.assertEqual(len(keys),902)
        self.assertIn("team/r",self.ask("link",r["rows"][-1]["key"])["link"])
        for name in ["team/..","team/.","team/repo?query","../r","team/a/b","team/a\n"]:
            with self.assertRaises(repos.Problem):repos.validate(dict(self.row,full_name=name))

    def test_sign_in_is_found_from_the_desktop_seat(self):
        # What login() in session.ndesk gives every service. gh would look for its token on a bus that isn't there.
        with patch.dict("os.environ",XDG_RUNTIME_DIR="/run/seat",DBUS_SESSION_BUS_ADDRESS="unix:path=/run/seat/no-session-bus"):
            runtime="/run/user/"+str(repos.os.getuid())
            for env in (repos.Repositories(self.home).env,service.online(self.home)):
                self.assertEqual((env["XDG_RUNTIME_DIR"],env["DBUS_SESSION_BUS_ADDRESS"],env["HOME"]),
                                 (runtime,"unix:path="+runtime+"/bus",str(self.home)))
            self.assertEqual(service.online(self.home)["GIT_CONFIG_GLOBAL"],"/dev/null")

    def test_change_and_delete_are_single_use(self):
        key=self.sync()
        for action in ("public","private"):
            q=self.ask(action,key)
            self.assertEqual(q["typed"],self.row["full_name"])
            r=self.approve(q)
            self.assertEqual(r["rows"][0]["mark"],action.upper())
            key=r["rows"][0]["key"]
            with self.assertRaises(repos.Problem):self.approve(q)
        local=self.home/"repo";local.mkdir()
        self.assertEqual(self.approve(self.ask("delete",key))["rows"],[])
        self.assertTrue(local.is_dir())
        self.assertEqual([a[1] for a in self.writes],["PATCH","PATCH","DELETE"])

    def test_stale_cancelled_and_unauthorized(self):
        for field,val in (("id",13),("full_name","team/new"),("visibility","public"),("admin",False),("archived",True),("fork",True)):
            q=self.ask("delete",self.sync())
            with patch.dict(self.row,{field:val}),self.assertRaises(repos.Problem):self.approve(q)
        for name in ("","team/wrong","Team/.github"):
            with self.assertRaises(repos.Problem):self.approve(self.ask("public",self.sync()),name)
        for action in ("cloud","close"):
            q=self.ask("delete",self.sync());self.ask(action,"")
            with self.assertRaises(repos.Problem):self.approve(q)
        q=self.ask("delete",self.sync())
        with patch.object(service.time,"monotonic",return_value=10**12),self.assertRaises(repos.Problem):self.approve(q)
        for field,value in (("admin",False),("fork",True),("archived",True)):
            with patch.dict(self.row,{field:value}),self.assertRaises(repos.Problem):self.ask("public",self.sync())
        self.assertEqual(self.writes,[])

    def test_download_atomic_and_no_overwrite(self):
        def zipdata(path,file):
            self.assertEqual(path,"repos/team/.github/zipball")
            with zipfile.ZipFile(file,"w") as f:f.writestr("item","ok")
        dest=self.home/"Downloads";dest.mkdir()
        first=dest/"team-.github.zip";first.write_bytes(b"keep")
        key=self.sync()
        with patch.object(self.c.repos,"stream",side_effect=zipdata):
            self.ask("approve",self.ask("download",key)["ticket"])
        self.assertTrue(zipfile.is_zipfile(dest/"team-.github (1).zip"))
        self.assertEqual(first.read_bytes(),b"keep")
        with patch.object(self.c.repos,"stream",return_value=None),self.assertRaises(repos.Problem):
            self.ask("approve",self.ask("download",key)["ticket"])
        self.assertEqual(len(list(dest.iterdir())),2)
        self.assertEqual(self.writes,[])
