import os
from pathlib import Path
import plistlib
import sys
import tempfile
import unittest
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.system import system_service as system
from host.system import hardware_service as hardware
from host.system import report_facts


class Displays(unittest.TestCase):
    def setUp(self):
        self.screen=system.Screen("DP-1","Panel",27,((1920,1080,60,True),(1280,720,60,False)),0,1,"normal",0,0)
        self.output=(self.screen,)
        mock=patch("host.core.safety.audit");mock.start();self.addCleanup(mock.stop)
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

    def test_lan_default_and_live_revocation(self):
        from host.network.lan_sharing import sharing_fd
        with tempfile.TemporaryDirectory() as temp,patch.dict(os.environ,HOME=temp):
            self.assertEqual(self.service.handle(b"lan"),"lan\t0\n")
            fd=sharing_fd(Path(temp))
            try:
                self.assertEqual(os.fstat(fd).st_mode&0o777,0o600)
                self.assertEqual(self.service.handle(b"lan-on"),"lan\t1\n")
                self.assertEqual(os.pread(fd,2,0),b"1")
                self.assertEqual(system.Controller().handle(b"lan"),"lan\t1\n")
                self.assertEqual(self.service.handle(b"lan-off"),"lan\t0\n")
                self.assertEqual(os.pread(fd,2,0),b"0")
                os.pwrite(fd,b"10",0)
                self.assertEqual(self.service.handle(b"lan"),"lan\terror\n")
            finally:os.close(fd)
            f=Path(temp)/".local/state/pacific-native/lan-sharing"
            f.unlink()
            f.symlink_to("/dev/null")
            self.assertEqual(self.service.handle(b"lan-on"),"lan\terror\n")

    def test_safe_output_keeps_resolution_and_blocks_reenable(self):
        modes=((1920,1080,300,True),(1280,720,60,False),(1920,1080,59.94,False))
        on=system.replace(self.screen,modes=modes,adaptive=True)
        off=system.replace(on,adaptive=False)
        self.screens.side_effect=[(on,),(off,)]
        system.safe_outputs()
        self.assertEqual([c.args[1] for c in self.configure.call_args_list],[(off,),(system.replace(off,current=2),)])
        self.screens.side_effect=None
        self.screens.return_value=(off,)
        self.service.handle(b"refresh")
        with patch.dict(os.environ,PACIFIC_SAFE_MODE="gpu"):
            answer=self.service.handle((self.service.token+"\tpreview\t0\tadaptive\t1").encode())
            self.assertIn("Safe Mode",answer)
        self.assertEqual(self.configure.call_count,2)

    def test_safe_output_no_compatible_mode(self):
        self.screens.return_value=(system.replace(self.screen,modes=((1024,768,75,True),)),)
        system.safe_outputs()
        self.configure.assert_not_called()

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

    def test_scale_presets_preview_then_keep_or_revert(self):
        for factor in (2.0,1.75,1.5,1.25):
            self.service.handle(f"{self.service.token}\tpreview\t0\tscale\t{factor}".encode())
            self.assertEqual(self.configure.call_args.args[1][0].scale,factor)
            self.assertAlmostEqual(self.service.timeout(),15,delta=1)
            self.service.handle(b"timeout")
            self.assertEqual(self.configure.call_args.args[1],self.output)
        self.service.handle(f"{self.service.token}\tpreview\t0\tscale\t1.5".encode())
        self.assertEqual(system.propose(self.service.current,("0","scale","1.0")),self.output)
        self.service.handle(f"{self.service.token}\tkeep".encode())
        self.service.close()
        self.assertEqual(self.configure.call_args.args[1][0].scale,1.5)

    def setup_vrr(self):
        self.screens.return_value=(system.replace(self.screen,adaptive=False),)
        def apply(before,target):
            self.assertEqual(before,self.screens.return_value)
            self.screens.return_value=target
            return True
        self.configure.side_effect=apply
        self.service.handle(b"refresh")

    def display(self,action):
        return self.service.handle((self.service.token+"\t"+action).encode())

    def test_vrr_requires_explicit_timely_acceptance(self):
        self.setup_vrr()
        for event in ("timeout","keep","revert","late","exit","stale","report"):
            shown=self.display("preview\t0\tadaptive\t1")
            self.assertIn("vrrPreview\t",shown)
            self.assertIn("adaptive\t1",shown)
            self.assertAlmostEqual(self.service.timeout(),15,delta=1)
            if event=="exit":self.service.close()
            elif event=="timeout":self.service.handle(b"timeout")
            elif event=="stale":self.service.handle(b"wrong\taccept-vrr")
            elif event in ("late","report"):
                self.service.deadline=system.time.monotonic()-1
                if event=="report":self.service.handle(b"report\tgraphics")
                else:self.display("accept-vrr")
            else:self.display(event)
            self.assertIs(self.screens.return_value[0].adaptive,False)
            self.assertIsNone(self.service.timeout())
            self.service.handle(b"refresh")
        self.display("preview\t0\tadaptive\t1")
        self.assertIn("on for this session",self.display("accept-vrr"))
        self.service.close()
        self.assertIs(self.screens.return_value[0].adaptive,True)
        off=self.display("preview\t0\tadaptive\t0")
        self.assertIn("adaptive\t0",off)
        self.assertIsNone(self.service.timeout())
        self.assertNotIn("vrrPreview",off)

    def test_vrr_checks_readback_and_retries_off(self):
        self.setup_vrr()
        self.display("preview\t0\tadaptive\t1")
        previous=self.service.previous
        self.screens.side_effect=[self.screens.return_value,previous,previous]
        self.configure.side_effect=None
        self.assertIn("turned off",self.service.handle(b"timeout"))
        self.assertEqual(self.configure.call_count,3)
        self.assertEqual(self.configure.call_args.args[1],previous)
        self.screens.side_effect=None
        self.screens.return_value=previous
        self.assertIn("unavailable",self.display("preview\t0\tadaptive\t1"))
        self.assertIsNone(self.service.timeout())

    def test_failed_vrr_enable_still_sends_off(self):
        self.setup_vrr()
        self.configure.side_effect=[False,True]
        self.assertIn("unavailable",self.display("preview\t0\tadaptive\t1"))
        self.assertIs(self.configure.call_args.args[1][0].adaptive,False)
        self.assertIsNone(self.service.timeout())

    def test_invalid_modes_and_arrangements(self):
        for change in (("scale","nan"),("mode","-1"),("rotate","flipped"),("arrange","0,0")):
            with self.assertRaises(ValueError):
                system.propose(self.output,("0",*change))
        new=system.propose((self.screen,self.screen),("0","arrange","1,0"))
        self.assertEqual(new[0].x,1920)


class Report(unittest.TestCase):
    def test_every_page_says_something(self):
        with patch.dict(os.environ,PACIFIC_TEST="1",PACIFIC_SAMPLES="1"),tempfile.TemporaryDirectory() as folder:
            inventory=report_facts.Inventory(Path(folder))
            for key in [*report_facts.SECTIONS,"bluetooth"]:
                inventory.publish(key)
                data=plistlib.loads((Path(folder)/"Report.plist").read_bytes(),fmt=plistlib.FMT_BINARY)
                self.assertEqual(list(data["Categories"]),[key])
                self.assertTrue(data["Categories"][key],key)
        radio,keyboard,mouse=data["Categories"]["bluetooth"]
        self.assertEqual({f["Key"]:f["Value"] for f in keyboard["Facts"]},{"Kind":"Keyboard","Connected":"Yes","Paired":"Yes","Battery":"82 %"})
        self.assertIn({"Key":"Shown to others as","Value":"Test Desktop"},radio["Facts"])

    def test_nothing_connected(self):
        with tempfile.TemporaryDirectory() as folder,patch.object(report_facts,"SYS",Path(folder)):
            inventory=report_facts.Inventory(Path(folder))
            found={}
            for key in ("usb","camera"):
                inventory.publish(key)
                found.update(plistlib.loads((Path(folder)/"Report.plist").read_bytes())["Categories"])
        self.assertEqual(found["camera"],[{"Name":"No cameras connected","Facts":[]}])
        self.assertEqual(found["usb"][0]["Name"],"No USB devices connected")

    def test_names_and_privacy(self):
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder)
            (root/"pci.ids").write_text("# list\n10de  NVIDIA\n\t2c02  GeForce\n\t\t1 2  Board\nC 03  Display\n\t00  VGA\n\t\t01  mode\n")
            (root/"usb.ids").write_text("8087  Intel\n\t0033  Radio\n")
            names=report_facts.Names(root/"pci.ids")
            card=root/"bus/pci/devices/0000:01:00.0"
            stick=root/"bus/usb/devices/3-14"
            for place,values in ((card,dict(vendor="0x10de",device="0x2c02")),(stick,dict(idVendor="8087",idProduct="0033",serial="SECRET",speed="5000"))):
                place.mkdir(parents=True)
                for name,value in {"class":"0x030000",**values}.items():(place/name).write_text(value+"\n")
            with patch.object(report_facts,"SYS",root):
                self.assertEqual(names.pci(card),("GeForce","NVIDIA","VGA"))
                found,=report_facts.usb(names)
            self.assertEqual(found["Name"],"Radio")
            self.assertIn({"Key":"Speed","Value":"5 Gb/s"},found["Facts"])
            self.assertNotIn("SECRET",str(found))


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
        ids={page["Identifier"] for group in plistlib.loads((root/"native/panes.plist").read_bytes()) for page in group}
        swift=root/"native/Swift"
        handlers=(swift/"Settings/Settings.swift").read_text().split("func preferences(")[1]+(swift/"Settings/ExtraSettings.swift").read_text().split("private func extraSections")[1].split("func extraPane(")[0]
        self.assertIn("defaults",ids)
        self.assertIn("logo",ids)
        self.assertIn("screenshots",ids)
        self.assertIn("shortcuts",ids)
        self.assertIn("appaccess",ids)
        self.assertIn("controlcenter",ids)
        self.assertEqual(len(ids),40)
        for key in ids:
            self.assertIn('"'+key+'"',handlers,key)
        self.assertNotIn("Managed outside Pacific-Native",handlers)
