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

    def test_name_before_address_and_kind_before_anonymous_device(self):
        address=":".join(["0A"]*4+["1B","CD"])
        d=dict(Address=address,Alias=address.replace(":","-"),Name="Magic Keyboard",Appearance=0x3c1)
        self.assertEqual(bt.identity(d),("Magic Keyboard","Keyboard","keyboard"))
        self.assertEqual(bt.identity(dict(d,Alias="Studio keys"))[0],"Studio keys")
        d.update(Name=address,Modalias="usb:v05ACp0001d0001")
        self.assertEqual(bt.identity(d,distinguish=True)[0],"Apple Keyboard · 1BCD")
        self.assertEqual(bt.identity(d)[0],"Apple Keyboard")
        self.assertEqual(bt.identity({"Class":0x580})[0],"Mouse")
        self.assertEqual(bt.identity({"Icon":"audio-headphones"})[0],"Headphones")
        self.assertEqual(bt.identity({"Alias":address})[0],"Bluetooth device")

    def test_batteries_and_forget_only_the_current_pairing(self):
        shown=self.send(b"scan")
        bus=self.service.bus
        for n,level in enumerate([0,100,None]):
            item={bt.DEVICE:dict(Adapter="radio",Name=f"Accessory {n}",Paired=True,Connected=True)}
            if level is not None:item["org.bluez.Battery1"]={"Percentage":level}
            bus.objects[str(n)]=item
        bus.start-=2
        shown=self.send(b"timeout")
        for i,v in enumerate([0,100,-1]):
            self.assertIn(f"Accessory {i}\t1\tbluetooth\t{v}",shown)
        for name in ("Test Desktop","Headphones"):
            self.assertIn("Device changed",self.send(b"forget:"+action(shown,name)))
        key=b"forget:"+action(shown,"Wireless Keyboard")
        bus.objects["keyboard"][bt.DEVICE]["Connected"]=False
        changed=self.send(key)
        self.assertIn("Device changed",changed)
        self.assertIn("keyboard",bus.objects)
        key=b"forget:"+action(changed,"Wireless Keyboard")
        answer=self.send(key)
        self.assertNotIn("Wireless Keyboard",answer)
        self.assertIn("Travel Mouse",answer)
        self.assertFalse(bus.radio["Discovering"])
        self.assertIn("Device changed",self.send(key))

    def test_forget_when_off_does_not_turn_radio_on(self):
        shown=self.send(b"status")
        bus=self.service.bus
        off=self.send(action(shown,"Test Desktop"))
        self.assertNotIn("Travel Mouse",self.send(b"forget:"+action(off,"Travel Mouse")))
        self.assertFalse(bus.radio["Powered"])
