import os,sys,unittest
from pathlib import Path
from unittest.mock import Mock,patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.system import bluetooth_service as bt

def action(reply,title):
    return next(row.split("\t")[1].encode() for row in reply.splitlines() if title in row)

class Discovery(unittest.TestCase):
    def setUp(self):
        env=patch.dict(os.environ,PACIFIC_TEST="1",PACIFIC_SAMPLES="1")
        env.start();self.addCleanup(env.stop)
        self.service=bt.Controller()
        self.addCleanup(self.service.close)
        self.send=lambda packet:self.service.handle(packet,lambda:False)

    def test_scan_new_result_then_pair_without_trusting(self):
        shown=self.send(b"scan")
        self.assertIn("state\t1",shown)
        self.assertIn("Wireless Keyboard\t1\tkeyboard\t82",shown)
        self.assertNotIn("Headphones",shown)
        self.service.bus.start-=2
        update=self.send(b"timeout")
        self.assertIn("nearby",update)
        self.assertIsNone(self.send(b"timeout"))
        key=action(update,"Headphones")
        self.assertIn("state\t0",self.send(b"stop"))
        self.assertIsNone(self.service.timeout())
        paired=self.send(key)
        self.assertNotIn("nearby",paired)
        self.assertIn("Headphones\t1",paired)
        device=self.service.bus.objects["audio"][bt.DEVICE]
        self.assertNotIn("Trusted",device)
        self.assertIn("Device changed",self.send(key))
        self.assertTrue(device["Connected"])

    def test_menu_does_not_scan_and_off_does_not_enable(self):
        shown=self.send(b"status")
        self.assertIsNone(self.service.timeout())
        self.assertIn("state\t0",self.send(action(shown,"Test Desktop")))
        self.assertIn("Test Desktop\t0",self.send(b"scan"))
        self.assertFalse(self.service.bus.radio["Powered"])

    def test_revalidate_on_click_and_release_on_exit(self):
        shown=self.send(b"scan")
        bus=self.service.bus
        mouse=bus.objects["mouse"][bt.DEVICE]
        mouse["Connected"]=True
        self.assertIn("Device changed",self.send(action(shown,"Travel Mouse")))
        self.assertIn("Device changed",self.send(b"/org/bluez/hci0"))
        self.assertTrue(mouse["Connected"])
        self.send(b"scan\x1eleave\x1e")
        self.assertFalse(bus.radio["Discovering"])
        self.assertIsNone(self.service.bus)

    def test_only_release_our_discovery(self):
        self.send(b"scan")
        bus=self.service.bus
        bus.call=Mock(wraps=bus.call)
        self.service.deadline=0
        self.assertIn("state\t0",self.send(b"timeout"))
        self.send(b"status")
        self.service.close()
        bus.call.assert_called_once_with("radio","stop")

    def test_failure_stale_scan_and_no_adapter(self):
        self.send(b"status")
        self.service.bus.objects={}
        self.assertNotIn("adapter",self.send(b"scan"))
        self.service.bus.snapshot=Mock(side_effect=OSError)
        self.assertIn("Couldn’t scan",self.send(b"scan"))
        self.send(b"scan")
        self.service.bus.radio["Discovering"]=False
        self.assertIn("Discovery stopped",self.send(b"timeout"))
        self.assertIsNone(self.service.timeout())

    def test_private_sessions_never_use_host_bluez(self):
        with patch.object(bt,"BlueZ") as host,patch.dict(os.environ,PACIFIC_SAMPLES="0"):
            self.assertIn("unavailable",self.send(b"scan"))
            host.assert_not_called()

    def test_dbus_api_uses_the_same_private_connection(self):
        bus=Mock()
        module=Mock()
        module.SystemBus.return_value=bus
        module.Interface.side_effect=lambda obj,api:obj
        with patch.dict(sys.modules,dbus=module):
            session=bt.BlueZ()
            session.snapshot()
            session.call("adapter","start")
            session.call("adapter","stop")
            session.close()
        module.SystemBus.assert_called_once_with(private=True)
        bus.get_object.return_value.StartDiscovery.assert_called_once()
        bus.get_object.return_value.StopDiscovery.assert_called_once()
        bus.close.assert_called_once()
