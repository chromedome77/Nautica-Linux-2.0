"""Requests of AI assistants for the desktop. The home and the runtime folder are invented."""
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.ai import pilot_service as service

A, B = "a"*16, "b"*16


class Requests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home, self.folder = Path(temp.name)/"home", Path(temp.name)/"pilot"
        self.settings = self.home/".config/pacific-shell/settings.json"
        self.settings.parent.mkdir(parents=True)
        self.settings.write_text('{"automation": true, "dock_size": 64, "from_a_newer_version": [1]}')
        mock = patch.object(service,"audit"); mock.start(); self.addCleanup(mock.stop)
        self.c = service.Controller(self.home,self.folder)
        self.c.open(None)

    def request(self, name=A, **values):
        told = {"who":"Claude","task":"Copy a text","explanation":"To see whether it works.","process":os.getpid(),**values}
        (self.folder/(name+".request")).write_text(json.dumps(told))

    def ask(self, packet):
        rows = [r.split("\t") for r in self.c.handle(packet.encode(),lambda:False).splitlines()]
        return rows[0][1],{r[1]:r[2] for r in rows[1:]}

    def answer(self, name=A):
        path = self.folder/(name+".answer")
        return path.read_text() if path.exists() else None

    def test_allow_and_take_back(self):
        self.request()
        self.assertEqual(self.ask("list"),("on",{A:"waiting"}))
        self.assertIsNone(self.answer())
        self.assertEqual(self.ask("allow "+A)[1],{A:"allowed"})
        self.assertEqual(self.answer(),"allow")
        self.assertEqual(self.ask("deny "+A)[1],{A:"denied"})
        self.assertEqual(self.answer(),"deny")
        self.ask("allow "+A)                                    # a request that is over stays over
        self.assertEqual(self.answer(),"deny")

    def test_first_frame_and_coalesced_navigation(self):
        self.c.testing=True
        result=self.c.handle(b"list\x1enavigation desktop none none\x1enavigation settings traffic none\x1e",None)
        self.assertTrue(result.startswith("state"))
        self.assertEqual(json.loads((self.folder/"navigation").read_text())["pane"],"traffic")

    def test_navigation_visibility(self):
        path=self.folder/"navigation"
        self.c.testing=False
        self.c.handle(b"navigation settings traffic none",None)
        self.request()
        self.ask("list")
        self.assertFalse(path.exists())
        self.ask("allow "+A)
        self.assertEqual(json.loads(path.read_text()),dict(app="settings",pane="traffic",overlay="none"))
        self.c.handle(b"navigation files /path/filename private",None)
        self.assertEqual(json.loads(path.read_text())["pane"],"traffic")
        self.ask("deny "+A)
        self.assertFalse(path.exists())
        self.c.testing=True
        self.c.handle(b"navigation files none none",None)
        self.assertTrue(path.exists())
        self.c.finish()
        self.assertFalse(path.exists())

    def test_the_switch(self):
        self.request()
        self.ask("list"); self.ask("allow "+A)
        self.assertEqual(self.ask("mode off"),("off",{A:"denied"}))
        self.assertEqual(self.answer(),"deny")
        self.assertEqual(json.loads(self.settings.read_text()),{"automation":False,"dock_size":64,"from_a_newer_version":[1]})
        self.request(B)
        self.ask("list"); self.ask("allow "+B)
        self.assertIsNone(self.answer(B))
        self.assertEqual(self.ask("mode on")[0],"on")

    def test_a_damaged_settings_file_is_left_alone(self):
        self.settings.write_text("{damaged")
        self.assertEqual(self.ask("mode on")[0],"off")
        self.assertEqual(self.settings.read_text(),"{damaged")

    def test_a_session_that_ended(self):
        self.request(); self.request(B)
        self.ask("list"); self.ask("allow "+A)
        with patch.object(service,"alive",return_value=False):
            self.assertEqual(self.ask("list")[1],{A:"ended",B:"missed"})
        self.assertIsNone(self.answer())
        self.assertEqual(service.Controller(self.home,self.folder).rows[0]["task"],"Copy a text")

    def test_bad_requests(self):
        for bad in ({"task":""},{"explanation":5},{"process":"x"},{"process":1},{"who":"\n\t"}):
            self.request(**bad)
            self.assertEqual(self.ask("list")[1],{},bad)
        (self.folder/(A+".request")).symlink_to("/etc/passwd")
        self.assertEqual(self.ask("list")[1],{})
        self.request(task="One\trow\nstate\toff",explanation="x"*5000)
        rows = self.c.handle(b"list",lambda:False).splitlines()
        self.assertEqual((len(rows),rows[1].count("\t"),len(rows[1].split("\t")[6])),(2,6,1200))
        for bad in ("allow ../x","allow","allow "+B,"mode maybe","\xff"):
            self.c.handle(bad.encode("latin-1"),lambda:False)
        self.assertEqual([p.name for p in self.folder.glob("*.answer")],[])

    def test_quiet_when_nothing_changed(self):
        self.ask("list")
        self.assertIsNone(self.c.handle(b"timeout",lambda:False))
        self.request()
        self.assertIn(A,self.c.handle(b"timeout",lambda:False))
        self.assertIsNone(self.c.handle(b"timeout",lambda:False))

    def test_only_a_few_wait(self):
        for n in range(20):
            self.request(f"{n:016x}")
        self.assertEqual(len(self.ask("list")[1]),service.WAITING)


if __name__ == "__main__":
    unittest.main()
