import sys,tempfile,unittest
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.network.dashboard import Dashboard,Throughput,counters
from host.network.traffic_service import Controller
from host.network.traffic_sources import Sources,Samples

class NetworkOverview(unittest.TestCase):
    def test_link_rates_median_resets_and_owners(self):
        source=Sources()
        sample='tcp ESTAB 0 0 192.0.2.2:5000 198.51.100.1:443 users:(("Browser",pid=11,fd=9)) sk:b rtt:21.50/0.4\n'
        with patch("host.core.safety.output",return_value=(sample+sample.replace("5000","5001").replace("21.50","30.5")).encode()):
            events=source.sockets(30)
        panel=Dashboard("wlan0")
        panel.update(source,events)
        self.assertEqual((panel.delay,panel.holders,len(panel.destinations)),(26,{"Browser":2},1))

    def test_fast_rates_clock_gaps_counter_reset_and_device_change(self):
        panel=Throughput()
        panel.test=False
        self.assertIsNone(panel.timeout())
        with patch("host.network.dashboard.counters",side_effect=[(400,500),(800,1300),(0,0),(5,10),None,(60,70),(0,0)]) as read, \
                patch("host.network.dashboard.time.monotonic") as clock:
            def tick(t,packet=b"timeout"):
                clock.return_value=t
                return panel.handle(packet)
            self.assertIn("warming",tick(1,b"watch\t1\twlan0"))
            self.assertAlmostEqual(panel.timeout(),.2)
            self.assertIsNone(tick(1.1))
            self.assertEqual(tick(1.25),"rates\t1\twlan0\tlive\n1250\t1600\t3200\n")
            for t,state in ((1.5,"warming"),(5,"warming"),(5.25,"unavailable"),(5.5,"warming")):
                self.assertIn(state,tick(t))
                self.assertFalse(panel.points)
            self.assertIn("2\teth0\twarming",tick(6,b"watch\t2\teth0"))
            self.assertEqual(read.call_args.args,("eth0",))
            self.assertEqual(tick(6.01,b"leave"),"hidden\n")
            self.assertIsNone(panel.timeout())
            self.assertIsNone(tick(7))
            self.assertEqual(read.call_count,7)
        for name in ("","lo","..","../device"):
            self.assertIsNone(counters(name))
            self.assertEqual(panel.handle(b"watch\t1\t"+name.encode()),"error\n")
            self.assertIsNone(panel.timeout())

    def test_bounded_tail_and_coalesced_leave(self):
        panel=Throughput()
        panel.test=True
        with patch("host.network.dashboard.time.monotonic") as clock:
            clock.return_value=1
            panel.handle(b"watch\t5\twlan0")
            for i in range(1,65):
                clock.return_value=1+i*.25
                reply=panel.handle(b"timeout")
            self.assertEqual(len(reply.splitlines()),17)
            self.assertTrue(reply.splitlines()[-1].startswith("17000\t"))
            self.assertIn("hidden",panel.handle(b"watch\t6\teth0\x1eleave"))
            self.assertIsNone(panel.timeout())
            self.assertFalse(panel.points)

    def test_view_transitions_and_no_history_without_consent(self):
        with tempfile.TemporaryDirectory() as temp:
            folder=Path(temp)/"traffic"
            c=Controller(folder,Samples())
            self.addCleanup(c.close)
            c.test=True
            self.assertTrue(c.handle(b"dashboard\t../x",None).startswith("error"))
            lines=c.handle(b"dashboard\twlan0",None).splitlines()
            self.assertEqual(lines[0].split("\t")[3:],["24","3","2","1","3"])
            self.assertIn("app\tBrowser\t2",lines)
            self.assertTrue(c.handle(b"summary\t0\t0\t\t0\t10",None).startswith("state"))
            self.assertIsNone(c.dashboard)
            c.handle(b"dashboard\twlan0",None)
            c.handle(b"leave",None)
            self.assertIsNone(c.dashboard)
            self.assertIsNone(c.history)
            self.assertFalse(folder.exists())
