from pathlib import Path
import os
import plistlib
import signal
import sys
import tempfile
import unittest
from unittest.mock import patch, Mock
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.apps import app_service
from host.system import arch_updates as arch
from host.system import report_facts as facts
from host.core import safety
from host.system import system_service


class Report(unittest.TestCase):
    def setUp(self):
        folder=tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root=Path(folder.name)
        self.file=self.root/"Report.plist"
        self.report=facts.Inventory(self.root)
        for obj,name,value in ((facts,"SYS",self.root),(facts.processes,"memory_sample",lambda:(8<<30,5<<30,*[0]*14))):
            m=patch.object(obj,name,value);m.start();self.addCleanup(m.stop)

    def test_hotplug_cache_and_expiry(self):
        controller=system_service.Controller()
        controller.open(self.root)
        controller.inventory=[]
        with patch.object(system_service,"screens",side_effect=AssertionError),patch.object(facts,"Names",wraps=facts.Names) as names:
            request=b"report\tusb"
            ack=controller.handle(request)
            before=self.file.stat()
            self.assertEqual(controller.handle(request),ack)
            self.assertEqual(self.file.stat().st_ino,before.st_ino)
            p=self.root/"bus/usb/devices/1-4"
            p.mkdir(parents=True)
            (p/"product").write_text("Headset")
            (p/"manufacturer").write_text("Vendor")
            (p/"serial").write_text("NOTFORREPORT")
            self.assertNotEqual(controller.handle(request),ack)
            self.assertIn("Headset",str(plistlib.loads(self.file.read_bytes())))
            self.assertNotIn(b"NOTFORREPORT",self.file.read_bytes())
            p.rename(self.root/"unplugged")
            controller.handle(request)
            self.assertNotIn(b"Headset",self.file.read_bytes())
            self.assertEqual(names.call_count,1)
            self.assertGreater(controller.timeout(),0)
            controller.handle(b"timeout")
            self.assertIsNone(controller.timeout())
            self.assertFalse(self.file.exists())
            self.assertIsNone(controller.report.names)
            controller.previous=(1,)
            self.assertIsNone(controller.handle(request))
            self.assertEqual(controller.previous,(1,))

    def test_memory_pressure_drops_database(self):
        self.report.publish("pci")
        self.assertIsNotNone(self.report.names)
        sample=list(facts.processes.memory_sample())
        sample[9]=2
        with patch.object(facts.processes,"memory_sample",return_value=sample):
            self.report.publish("memory")
            self.assertIn("Critical",str(self.report.last))
            self.assertIsNone(self.report.names)

    def test_private_wireless(self):
        node=self.root/"class/net/radio"
        (node/"phy80211").mkdir(parents=True)
        (node/"device").mkdir()
        (node/"mtu").write_text("1500")
        with patch.dict(os.environ,PACIFIC_TEST="0"),patch.object(facts.nm,"Manager") as manager,patch.object(facts.nm,"dbus") as bus:
            bus.DBusException=RuntimeError
            m=manager.return_value
            m.properties.side_effect=[{"Devices":["/d"]},{"DeviceType":2,"Interface":"radio","FirmwareVersion":"v9"},
                {"ActiveAccessPoint":"/ap","Bitrate":390000},{"Ssid":"SECRET","HwAddress":"SECRET","Frequency":5765,"RsnFlags":1024,"Strength":85}]
            self.report.publish("wifi")
            rows=plistlib.loads(self.file.read_bytes())["Categories"]["wifi"]
            self.assertNotIn("SECRET",str(rows))
            vals={r["Key"]:r["Value"] for r in rows[0]["Facts"]}
            self.assertEqual([vals[k] for k in ("Band","Link speed","Channel","Signal","AP security","Firmware")],
                             ["5 GHz","390 Mb/s","153","85 %","WPA3","v9"])
            m.scan.assert_not_called()
            m.bus.close.assert_called_once()
            m.properties.side_effect=RuntimeError
            self.report.publish("wifi")
            self.assertNotIn("WPA3",str(self.report.last))
            self.assertIn("1500 bytes",str(self.report.last))
            self.assertEqual(m.bus.close.call_count,2)

    def test_log_only_known_failures_without_side_effects(self):
        log=safety.EventLog(self.root)
        for _ in range(4):
            log.record("application_crashed")
        log.record("session_started")
        log.record("secret")
        log.flush()
        db=self.root/".local/state/pacific-native/events.sqlite3"
        stamp=db.stat().st_mtime_ns
        self.assertEqual([x[1:] for x in safety.recent_failures(self.root)],[("application_crashed",4)])
        self.assertEqual(stamp,db.stat().st_mtime_ns)
        db.write_bytes(b"corrupt")
        self.assertIsNone(safety.recent_failures(self.root))

    @patch.object(app_service,"audit")
    def test_signal_exit_is_not_an_ordinary_close(self,audit):
        for reason in (0,1,-signal.SIGTERM,-signal.SIGSEGV):
            child=Mock(returncode=reason)
            child.poll.return_value=reason
            with tempfile.TemporaryDirectory() as folder:
                service=Mock(files={},children={"app":(child,Mock())},started={})
                service.children["app"][1].name=folder
                app_service.Controller.reap(service)
                self.assertFalse(service.children)
        audit.assert_called_once_with("application_crashed")


class Arch(unittest.TestCase):
    def test_only_stable_repos_from_arch_https_and_strict_output(self):
        with tempfile.TemporaryDirectory() as tmp,patch.object(arch,"LOCAL",Path(tmp)/"installed"), \
                patch.object(arch.safety,"output") as fetch,patch.object(arch.subprocess,"run") as run:
            root=Path(tmp)
            def load(args,**kwargs):
                if args[0]=="/usr/bin/pacman-conf":
                    if args[-1]=="IgnorePkg":return b"demo\nexample-*\n"
                    return b"core\nother\nextra\n"
                self.assertEqual(args[:4],["/usr/bin/curl","-q","--proto","=https"])
                self.assertNotIn("-L",args)
                self.assertTrue(args[-1].startswith("https://fastly.mirror.pkgbuild.com/"))
                if "--time-cond" in args:
                    return b"304"
                (root/"sync/download").write_bytes(b"data")
                return b"200"
            fetch.side_effect=load
            run.return_value=Mock(returncode=0,stdout=b"linux 1 -> 2\ndemo 1 -> 3\nexample-app 4 -> 5\n",stderr=b"")
            self.assertEqual(arch.compare(root,lambda:False),[("linux","1","2")])
            self.assertEqual(sorted(p.name for p in (root/"sync").iterdir()),["core.db","extra.db"])
            self.assertIn("Required TrustedOnly",(root/"pacman.conf").read_text())
            self.assertIn("-Qu",run.call_args.args[0])
            run.return_value=Mock(returncode=1,stdout=b"",stderr=b"")
            self.assertEqual(arch.compare(root,lambda:False),[])
            run.return_value.stderr=b"failed"
            self.assertRaises(ValueError,arch.compare,root,lambda:False)
            fetch.side_effect=[b"core\n",b"302"]
            self.assertRaises(ValueError,arch.compare,root,lambda:False)
            fetch.side_effect=[b"core\ncore-testing\n"]
            self.assertRaises(ValueError,arch.compare,root,lambda:False)
