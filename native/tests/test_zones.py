"""Only synthetic firewall state and simulated administrator replies."""
import os,sys,unittest
from pathlib import Path
from dataclasses import replace
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.network import firewall_service as f, firewalld_model as z

class Zones(unittest.TestCase):
    def setUp(self):
        self.zone=z.Zone("home","runtime",("home","public"),("mdns",),("8000-8001/tcp",),("https",),True)

    def test_rules(self):
        self.assertEqual(self.zone.command(["port","443/tcp"]),[z.TOOL,"--zone=home","--add-port=443/tcp"])
        self.assertEqual(self.zone.command(["remove","1"])[-1],"--remove-port=8000-8001/tcp")
        self.assertEqual(self.zone.command(["remove","0"])[-1],"--remove-service=mdns")
        self.assertEqual(replace(self.zone,mode="permanent").command(["service","https"]),
                         [z.TOOL,"--permanent","--zone=home","--add-service=https"])
        for args in (["port","0/tcp"],["port","2-1/tcp"],["port","65536/tcp"],["port","22/tcp --reload"],
                     ["service","--reload"],["service","ssh"],["remove","-1"],["remove","11"],["off"],["allow","any"]):
            with self.assertRaises(ValueError):self.zone.command(args)
        for opts in (dict(mode="new"),dict(name="--bad"),dict(helper=False)):
            with self.assertRaises(ValueError):replace(self.zone,**opts).command(["port","80/tcp"])

    def test_read(self):
        data={"--get-default-zone":"home","--get-zones":"home public","--get-services":"mdns https",
              "--list-services":"mdns","--list-ports":"8000-8001/tcp"}
        def reply(*words):
            self.assertEqual(words[0],z.TOOL)
            return data[words[-1]]
        self.assertEqual(z.read(reply,True),self.zone)
        self.assertIsNone(z.read(reply,True,"other"))
        data["--list-ports"]="invalid/tcp"
        self.assertIsNone(z.read(reply,True))

    def test_review(self):
        c=f.Controller()
        with patch.object(f,"snapshot",return_value=self.zone) as read,patch.object(f,"authorize",return_value="Firewall settings updated.") as ask:
            c.handle(b"refresh")
            prev=c.token
            c.handle((prev+"\tzone\tbad").encode())
            self.assertFalse(ask.called)
            c.handle(("zone\t"+c.token+"\tpublic\tpermanent").encode())
            read.assert_called_with("public","permanent")
            old=c.token
            read.return_value=replace(self.zone,services=())
            self.assertIn("Settings changed",c.handle((old+"\tremove\t0").encode()))
            self.assertFalse(ask.called)
            read.side_effect=[self.zone,self.zone,replace(self.zone,services=("mdns","https"))]
            c.handle(b"refresh")
            command=(c.token+"\tservice\thttps").encode()
            self.assertIn("settings updated",c.handle(command))
            ask.assert_called_once_with([z.TOOL,"--zone=home","--add-service=https"])
            read.side_effect=None
            c.handle(command)
            self.assertEqual(ask.call_count,1)

    def test_approval_and_denial(self):
        with patch("host.core.access.admin",return_value=True) as admin,patch.object(f,"installed_helper",return_value=True), \
             patch.object(f,"has_admin",return_value=True),patch.object(f,"trusted",return_value=True), \
             patch.dict(os.environ,PACIFIC_TEST="0"),patch.object(f.subprocess,"run") as run:
            run.return_value.returncode=126
            for cmd in (["close"],self.zone.command(["service","https"])):
                self.assertIn("cancelled",f.authorize(cmd))
                sent=run.call_args.args[0]
                self.assertEqual(sent[:2],[f.ADMIN,"--why"])
                self.assertEqual(sent[3:],cmd if cmd[0]==z.TOOL else [f.ufw.TOOL,"close"])
            with patch.dict(os.environ,PACIFIC_TEST="1"):
                self.assertIn("unavailable",f.authorize(["close"]))
            admin.return_value=False
            self.assertIn("Admin account",f.authorize(["close"]))
            self.assertEqual(run.call_count,2)
