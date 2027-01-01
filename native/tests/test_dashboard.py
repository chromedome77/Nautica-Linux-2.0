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
        self.assertEqual(panel.flows[0][1:5],("Browser","11","TCP",5000))
        self.assertEqual(panel.flows[1][7],30.5)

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

    def test_full_counts_bounded_details_and_no_recorded_owner(self):
        with tempfile.TemporaryDirectory() as temp:
            source=Samples()
            c=Controller(Path(temp)/"traffic",source)
            self.addCleanup(c.close)
            rows=source.sample(0)[0]
            with patch.object(source,"sample",side_effect=lambda now:([rows[0]._replace(at=now)]*4200,"Sockets")):
                report=c.handle(b"analysis\twlan0",None)
                self.assertEqual(report.count("flow\t"),4096)
                self.assertIn("counts\t4200\t0\t1",report)
                self.assertLess(len(report.encode()),1<<20)
                self.assertFalse((Path(temp)/"traffic").exists())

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
            self.assertIn("counts\t2\t1\t1\t1",lines)
            self.assertFalse(any(line.startswith("flow") for line in lines))
            detail=c.handle(b"analysis\twlan0",None)
            self.assertEqual(detail.count("flow\t"),3)
            self.assertIn("flow\tBrowser\t101\tTCP\t51001",detail)
            self.assertNotIn("flow\t",c.handle(b"dashboard\twlan0",None))
            self.assertTrue(c.handle(b"summary\t0\t0\t\t0\t10",None).startswith("state"))
            self.assertIsNone(c.dashboard)
            c.handle(b"dashboard\twlan0",None)
            c.handle(b"leave",None)
            self.assertIsNone(c.dashboard)
            self.assertIsNone(c.history)
            self.assertFalse(folder.exists())

    def test_analysis_events_and_opt_in_link_check(self):
        with tempfile.TemporaryDirectory() as temp,patch("host.network.traffic_service.link_check") as check:
            c=Controller(Path(temp)/"traffic",Samples())
            c.test=False
            self.addCleanup(c.close)
            self.assertTrue(c.handle(b"check\teth0\t1",None).startswith("error"))
            self.assertNotIn("event\t",c.handle(b"dashboard\teth0",None))
            live=c.handle(b"analysis\teth0",None)
            self.assertIn("scan\t",live)
            self.assertEqual(live.count("event\t"),5)
            for request in (b"check\twlan0\t1",b"check\teth0\tinvalid"):
                self.assertTrue(c.handle(request,None).startswith("error"))
            check.assert_not_called()
            check.return_value=("2 ms","1 ms","0%","8 ms")
            self.assertIn("check\t1\t2 ms\t1 ms\t0%\t8 ms",c.handle(b"check\teth0\t1",None))
            check.assert_called_once_with("eth0")
            self.assertNotIn("check\t",c.handle(b"analysis\twlan0",None))
            self.assertFalse((Path(temp)/"traffic").exists())

    def test_link_check_only_uses_the_interface_gateway_and_handles_failure(self):
        from host.network.dashboard import link_check
        route=b'[{"dev":"eth0","gateway":"192.0.2.1"}]'
        reply=b"4 packets transmitted, 3 received, 25% packet loss\nrtt min/avg/max/mdev = 1.01/3.45/6.0/0.61 ms"
        with patch("host.core.safety.output",side_effect=[route,reply,b"resolved"]) as run:
            result=link_check("eth0")
            self.assertEqual(result[:3],("3.5 ms","0.6 ms","25%"))
            self.assertTrue(result[3].endswith(" ms"))
            self.assertEqual(run.call_args_list[0].args[0],["/usr/bin/ip","-j","-4","route","show","default"])
            self.assertEqual(run.call_args_list[1].args[0][-1],"192.0.2.1")
            self.assertEqual(run.call_args_list[2].args[0][-1],"example.org")
        with patch("host.core.safety.output",side_effect=[route,b"[]",OSError()]) as run:
            self.assertEqual(link_check("wlan0"),("","","",""))
            self.assertFalse(any("ping" in c.args[0][0] for c in run.call_args_list))
