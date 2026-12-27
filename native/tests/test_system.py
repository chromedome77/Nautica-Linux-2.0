import os
from pathlib import Path
import sys
import unittest
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import system_service as system
import hardware_service as hardware


class Displays(unittest.TestCase):
    def setUp(self):
        self.screen=system.Screen("DP-1","Panel",27,((1920,1080,60,True),(1280,720,60,False)),0,1,"normal",0,0)
        self.output=(self.screen,)
        mock=patch("safety.audit");mock.start();self.addCleanup(mock.stop)
        self.service=system.Controller()
        for name in ("screens","configure","machine","volume"):
            mock=patch.object(system,name)
            setattr(self,name,mock.start())
            self.addCleanup(mock.stop)
        self.screens.return_value=self.output
        self.machine.return_value=[]
        self.volume.return_value=(100,25,70)
        self.configure.return_value=True
        self.service.handle(b"refresh")
        self.packet=(self.service.token+"\tpreview\t0\tmode\t1").encode()

    def test_timeout_revert_exit(self):
        for event in ("timeout","revert","exit"):
            self.service.handle((self.service.token+"\tpreview\t0\tmode\t1").encode())
            self.assertAlmostEqual(self.service.timeout(),15,delta=1)
            self.assertTrue(self.service.previous)
            if event=="exit":
                self.service.close()
            else:
                self.service.handle(b"timeout" if event=="timeout" else (self.service.token+"\trevert").encode())
            self.assertIsNone(self.service.timeout())
            self.assertEqual(self.configure.call_args.args[1],self.output)
            self.service.handle(b"refresh")
        self.assertEqual(self.configure.call_count,6)

    def test_reject_stale_and_keep(self):
        for bad in (b"wrong\tpreview\t0\tmode\t1",self.packet+b"0",self.packet):
            self.service.handle(bad)
        self.configure.assert_not_called()
        self.service.handle((self.service.token+"\tpreview\t0\tmode\t1").encode())
        self.service.handle((self.service.token+"\tkeep").encode())
        self.service.close()
        self.assertEqual(self.configure.call_count,1)

    def test_invalid_modes_and_arrangements(self):
        for change in (("scale","nan"),("mode","-1"),("rotate","flipped"),("arrange","0,0")):
            with self.assertRaises(ValueError):
                system.propose(self.output,("0",*change))
        new=system.propose((self.screen,self.screen),("0","arrange","1,0"))
        self.assertEqual(new[0].x,1920)


class Devices(unittest.TestCase):
    def setUp(self):
        self.device=hardware.Device("sink","speaker","Name\twith\nlines",True,75)
        self.service=hardware.Controller()

    @patch.object(hardware,"apply")
    @patch.object(hardware,"devices")
    def test_one_use(self,devices,apply):
        devices.return_value=[self.device]
        result=self.service.handle(b"refresh\tsound")
        self.assertIn("Name with lines",result)
        packet=(self.service.token+"\tsound\t0\tmute").encode()
        self.service.handle(packet)
        self.service.handle(packet)
        apply.assert_called_once_with(self.device,"mute")
        devices.return_value=[]
        self.service.handle((self.service.token+"\tsound\t0\tmute").encode())
        self.assertEqual(apply.call_count,1)

    @patch.object(hardware,"run")
    def test_writes(self,run):
        with patch.dict(os.environ,PACIFIC_TEST="1"):
            with self.assertRaises(PermissionError):
                hardware.apply(self.device,"mute")
        with patch.dict(os.environ,PACIFIC_TEST="1",PACIFIC_SOUNDS="1"):
            with self.assertRaises(PermissionError):
                hardware.apply(hardware.Device("power","balanced","A",False),"select")
            run.assert_not_called()
            hardware.apply(self.device,"mute")
            run.assert_called_once_with("pactl","set-sink-mute","speaker","1")
            run.reset_mock()
        with patch.dict(os.environ,PACIFIC_TEST="0"):
            for value in ("-10","101","toggle","1;echo 2","select /tmp"):
                with self.assertRaises(ValueError):
                    hardware.apply(self.device,value)
            run.assert_not_called()
            hardware.apply(self.device,"44")
            run.assert_called_once_with("pactl","set-sink-volume","speaker","44%")
            # Turning the volume up ends Mute, as on a Mac. Turning it down to nothing doesn't.
            run.reset_mock()
            hardware.apply(hardware.Device("sink","speaker","A",True,0,True),"0")
            self.assertEqual(run.call_count,1)
            hardware.apply(hardware.Device("sink","speaker","A",True,0,True),"30")
            run.assert_called_with("pactl","set-sink-mute","speaker","0")

    def test_catalogue(self):
        root=Path(__file__).resolve().parents[2]
        rows=(root/"native/panes.tsv").read_text().splitlines()
        ids={row.split("\t")[0] for row in rows if row!="-"}
        swift=root/"native/Swift"
        handlers=(swift/"Settings.swift").read_text().split("func preferences(")[1]+(swift/"ExtraSettings.swift").read_text().split("private func extraSections")[1].split("private let descriptions")[0]
        self.assertIn("defaults",ids)
        self.assertIn("logo",ids)
        self.assertEqual(len(ids),36)
        for key in ids:
            self.assertIn('"'+key+'"',handlers,key)
        self.assertNotIn("Managed outside Pacific-Native",handlers)
